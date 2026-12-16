local mock = dofile("Tests/WowMock.lua")
mock.Install()
local GF, count = {}, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if not ok then for _, message in ipairs(mock.messages) do print(message) end; error(name .. ": " .. tostring(err), 0) end
    count = count + 1
    print("PASS " .. name)
end
local function eq(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end
test("manifest loads without optional addons", function()
    for line in io.lines("GoblinFlip.toc") do
        if line:match("%.lua$") then
            local path = line:gsub("\\", "/")
            assert(loadfile(path))("GoblinFlip", GF)
        end
    end
    assert(GF.App.eventFrame.events.ADDON_LOADED)
    eq(GF.App.initialized, false)
end)
test("addon event initializes once", function()
    mock.Event("ADDON_LOADED", "GoblinFlip")
    eq(GF.App.initialized, true)
    assert(SlashCmdList.GOBLINFLIP)
    local purchase = GF.App.purchase
    mock.Event("ADDON_LOADED", "GoblinFlip")
    eq(purchase, GF.App.purchase)
end)
test("first login opens resumable setup", function()
    mock.Event("PLAYER_LOGIN")
    assert(GF.UI.Onboarding.frame:IsShown())
    eq(GF.Settings.db.onboarding.step, 1)
    GF.UI.Onboarding.next:Click()
    eq(GF.Settings.db.onboarding.step, 2)
    GF.UI.Onboarding.frame.CloseButton:Click()
    assert(GF.Settings.db.onboarding.skipped)
    GF.UI.Onboarding.Show()
    eq(GF.Settings.db.onboarding.step, 2)
end)
test("standalone builds the full workspace", function()
    SlashCmdList.GOBLINFLIP("")
    assert(GF.UI.root)
    assert(GF.UI.ResultsTable.scrollFrame)
    assert(GF.UI.BuyPane.frame)
    for _, page in ipairs({"ledger", "history", "options", "health", "trade"}) do GF.UI.SelectPage(page) end
    assert(GF.UI.root:IsVisible())
end)
test("settings before AH and structured search", function()
    SlashCmdList.GOBLINFLIP("settings")
    eq(GF.UI.page, "options")
    SlashCmdList.GOBLINFLIP("settings minProfit 200")
    eq(GF.Settings.Get("minProfit"), 200)
    assert(GF.App:SetSearch("test"))
    eq(GF.Settings.Get("search"), "test")
    assert(GF.Settings.Set("qualityFilter", {[2] = true}))
    assert(not GF.Settings.Set("qualityFilter", 2))
    GF.Settings.ResetFilters()
end)
test("signed and fractional money rendering", function()
    eq(GF.UI.Widgets.FormatMoney(-100), "-1s")
    eq(GF.UI.Widgets.FormatMoney(100.5), "1s 1c")
    eq(GF.Util.ParseMoney("1g 20s 5c"), 12005)
end)
test("vendor stack math and overflow", function()
    local r = GF.Domain.VendorStrategy.Evaluate({quantity = 20, buyoutTotal = 5000, vendorUnit = 375})
    eq(r.profit, 2500); eq(r.roi, 50)
    assert(not GF.Domain.VendorStrategy.Evaluate({quantity = 100, buyoutTotal = 1, vendorUnit = GF.MAX_COPPER}))
end)
test("DE gross fees applied once; illustrative data stale", function()
    local r = GF.Domain.DisenchantStrategy.Evaluate({quantity = 2, buyoutTotal = 100},
        {disenchant = {available = true, expectedGrossPerItem = 100, saleFeeRate = 0.05}, requireSkill = false})
    eq(r.expectedProceeds, 190); eq(r.profit, 90)
    local d = GF.Domain.DisenchantData.GetEstimate(123, 20, 2, GF.Domain.DisenchantData.defaultPrices)
    assert(d.stale and d.illustrative and d.expectedGrossPerItem)
    assert(not d.expectedNetPerItem)
end)
test("DE rejects malformed costs", function()
    local r = GF.Domain.DisenchantStrategy.Evaluate({quantity = 1, buyoutTotal = 1},
        {disenchant = {available = true, expectedNetPerItem = 100, otherCostPerItem = 0/0}, requireSkill = false})
    assert(not r)
end)
test("commodity detection and disabled setting", function()
    assert(GF.LiveMarket:IsCommodity({itemID = 99}))
    assert(not GF.LiveMarket:IsCommodity({itemID = 123}))
    assert(not GF.Settings.Set("allowCommodityPurchase", true))
end)
test("AH tab attaches with its own scan panel; the full UI lives in the standalone window", function()
    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    AuctionHouseFrame.Tabs = {CreateFrame("Button", nil, AuctionHouseFrame)}
    function AuctionHouseFrame:SetDisplayMode() end
    function AuctionHouseFrame:SetTitle() end
    mock.Event("AUCTION_HOUSE_SHOW")
    assert(GF.App.ahOpen)
    assert(GF.UI.MainTab.IsCreated())
    GF.UI.MainTab.Show()
    eq(GF.UI.AHPanel.frame:GetParent(), GF.UI.MainTab.frame)
    assert(GF.UI.AHPanel.scan and GF.UI.AHPanel.latest and GF.UI.AHPanel.cancel, "scan, latest data and cancel belong on the AH tab")
    GF.UI.Standalone.Show()
    eq(GF.UI.root:GetParent(), GF.UI.Standalone.content)
end)
test("late Auctionator registers and health refreshes", function()
    Auctionator = {FullScan = {Events = {ScanComplete = "ScanComplete"}}, EventBus = {Register = function() end}}
    mock.Event("ADDON_LOADED", "Auctionator")
    assert(GF.AuctionatorAdapter.registered)
    eq(GF.App.health[1].state, "ready")
end)
test("minimap invokes launcher and tooltip", function()
    local icon = GF.UI.MinimapIcon.icon
    assert(icon)
    local before = GF.UI.Standalone.IsVisible()
    icon:Click()
    eq(GF.UI.Standalone.IsVisible(), not before)
    icon.scripts.OnEnter(icon)
    assert(GameTooltip.lines and #GameTooltip.lines > 0)
end)
local function manager(cost)
    local submitted = 0
    local p = GF.Domain.PurchaseManager.New({now = function() return mock.now end, getMoney = function() return 10000 end,
        getSessionBudget = function() return 1000 end, getSessionSpent = function() return 0 end,
        getMarketKey = function() return "m" end, query = function() return true end,
        submit = function() submitted = submitted + 1; return true end}, {maxPerPurchase = 500})
    local listing = {strategy = "vendor", itemId = 123, variantKey = "v", auctionId = 1, marketKey = "m", quantity = 1, buyoutTotal = cost or 100, vendorUnit = 500}
    assert(p:RequestQuote(listing, {strategy = "vendor", marketKey = "m", filters = {minProfit = 1}}))
    assert(p:OnQueryResults(p.generation, {{auctionId = 1, variantKey = "v", buyoutTotal = cost or 100, quantity = 1}}, {}))
    return p, function() return submitted end
end
test("purchase requires confirmation and submits once", function()
    local p, submitted = manager()
    eq(select(2, p:Submit()), "confirmation_required")
    assert(p:BeginConfirm()); assert(p:Submit())
    assert(not p:Submit()); eq(submitted(), 1)
end)
test("expired quotes cannot submit", function()
    local p = manager(); assert(p:BeginConfirm())
    mock.now = mock.now + 11
    eq(select(2, p:Submit()), "expired")
end)
test("current purchase limit revalidated", function()
    local p = manager(); assert(p:BeginConfirm()); p.options.maxPerPurchase = 50
    eq(select(2, p:Submit()), "per_purchase_limit")
end)
test("material purchase quote and submit without flip profit", function()
    local submitted = 0
    local p = GF.Domain.PurchaseManager.New({now = function() return mock.now end,
        getMoney = function() return 10000 end, getSessionBudget = function() return 1000 end,
        getSessionSpent = function() return 0 end, getMarketKey = function() return "m" end,
        query = function() return true end,
        submit = function() submitted = submitted + 1; return true end}, {maxPerPurchase = 500})
    local listing = {strategy = "material", itemId = 20, quantity = 5, buyoutTotal = 500, marketKey = "m", itemName = "Iron ore"}
    assert(p:RequestQuote(listing, {strategy = "material", marketKey = "m", filters = {}}))
    assert(p:OnQueryResults(p.generation, {{auctionId = 9, itemId = 20, variantKey = "v", buyoutTotal = 500, quantity = 5}}, {}))
    local quote = p:GetQuote()
    eq(quote.strategy, "material")
    eq(quote.profit, nil)
    assert(p:BeginConfirm())
    assert(p:Submit())
    eq(submitted, 1)
end)

test("cancel uses the cancelled query generation", function()
    local generation
    local p = GF.Domain.PurchaseManager.New({query = function() return true end, cancelQuery = function(g) generation = g end})
    assert(p:RequestQuote({buyoutTotal = 100, quantity = 1}, {}))
    local before = p.generation
    p:Cancel(); eq(generation, before)
end)
test("ledger partial quantities, losses and reversal", function()
    local ledger = GF.Domain.Ledger.New()
    local tx = assert(ledger:Create({strategy = "vendor", itemId = 123, marketKey = "m", purchasedQuantity = 3, purchasedCost = 100, status = "awaiting_mail"}))
    eq(ledger:MarkReceived(tx.id, 2, "mail1"), 2)
    eq(ledger:MarkReceived(tx.id, 2, "mail1"), 0)
    assert(ledger:AddProceeds(tx.id, 20, 1, "sale1"))
    eq(tx.allocatedCost, 33); eq(ledger:Metrics().realizedProfit, -13)
    assert(not ledger:AddProceeds(tx.id, 20, 1, "sale1"))
    assert(not ledger:ReverseLastDisposal(tx.id, -1)); eq(tx.disposedQuantity, 1)
    assert(ledger:ReverseLastDisposal(tx.id)); eq(tx.disposedQuantity, 0); eq(tx.realizedProceeds, 0)
end)
test("recovery blocks buying until unresolved purchase verified", function()
    local tx = assert(GF.App.ledger:Create({id = "recover", strategy = "vendor", itemId = 123, marketKey = GF.App:GetMarketKey(), purchasedQuantity = 1, purchasedCost = 100}))
    GF.App:RecoverPendingPurchases(); eq(tx.status, "uncertain"); assert(GF.App.recoveryBlocked)
    assert(not GF.App:ResetSessionBudget())
    local spent = GF.Settings.GetSessionSpent()
    assert(GF.App:ResolveTransaction(tx.id, true)); eq(GF.Settings.GetSessionSpent(), spent + 100)
    assert(not GF.App:ResolveTransaction(tx.id, true)); eq(GF.Settings.GetSessionSpent(), spent + 100)
    eq(GF.App.recoveryBlocked, false)
end)
test("scan resolves metadata and publishes results", function()
    GF.Settings.ResetFilters()
    GF.UI.SelectPage("trade")
    assert(GF.App:OnScanPayload({{itemId = 123, quantity = 20, buyoutTotal = 5000, itemLink = "item:123"}}, "fixture", mock.now))
    mock.Advance(0.1)
    eq(GF.App.scanState, "READY")
    eq(#GF.App:GetRows(), 1)
    eq(GF.App:GetRows()[1].itemLevel, 20)
    eq(GF.App:GetRows()[1].profit, 2500)
    assert(#GF.App:GetHistory() > 0)
end)
test("empty scan publishes an empty snapshot", function()
    assert(GF.App:OnScanPayload({}, "fixture", mock.now))
    mock.Advance(0.1)
    eq(GF.App.scanState, "READY"); eq(#GF.App:GetRows(), 0)
end)
test("native scan ignores unsolicited events and times out", function()
    GF.NativeScan:Cancel()
    mock.Event("REPLICATE_ITEM_LIST_UPDATE")
    assert(not GF.NativeScan.collecting)
    assert(GF.App:SetSetting("scanProvider", "native"))
    assert(GF.App:RequestScan())
    assert(not GF.App:RequestScan())
    mock.Advance(31)
    eq(GF.App.scanState, "ERROR")
    eq(GF.NativeScan.requestedAt, nil)
end)
test("native tuple and table payload contracts", function()
    local oldCount, oldInfo = C_AuctionHouse.GetNumReplicateItems, C_AuctionHouse.GetReplicateItemInfo
    C_AuctionHouse.GetNumReplicateItems = function() return 1 end
    C_AuctionHouse.GetReplicateItemLink = function(index) eq(index, 0); return "item:123" end
    for _, mode in ipairs({"tuple", "table"}) do
        C_AuctionHouse.GetReplicateItemInfo = function(index)
            eq(index, 0)
            local data = {[1] = "Test item", [3] = 20, [10] = 5000, [17] = 123}
            if mode == "table" then return data end
            return unpack(data, 1, 17)
        end
        assert(GF.App:RequestScan())
        mock.Event("REPLICATE_ITEM_LIST_UPDATE")
        GF.NativeScan:Step(); mock.Advance(0.1)
        eq(#GF.App:GetRows(), 1)
    end
    C_AuctionHouse.GetNumReplicateItems, C_AuctionHouse.GetReplicateItemInfo = oldCount, oldInfo
end)
test("quote review UI submits once and preserves uncertainty", function()
    GF.UI.Open("trade")
    local p = GF.App.purchase
    local beforeQuery, beforeSubmit = p.env.query, p.env.submit
    local submissions = 0
    p.env.query = function(listing, generation)
        p:OnQueryResults(generation, {{itemId = 123, auctionId = 42, quantity = 20, buyoutTotal = 4000}}, {})
        return true
    end
    p.env.submit = function() submissions = submissions + 1; return true end
    GF.UI.SelectPage("trade")
    GF.UI.ResultsTable.SelectRow(1)
    eq(p:GetState(), "QUOTED")
    GF.UI.BuyPane.review:Click(); eq(p:GetState(), "CONFIRM_REQUIRED")
    GF.UI.BuyPane.buy:Click(); eq(submissions, 1)
    GF.UI.BuyPane.buy:Click(); eq(submissions, 1)
    mock.money = mock.money - 4000
    GF.App:CheckPendingConfirmation()
    eq(p:GetState(), "SUBMITTED") -- unrelated money movement is not proof
    mock.Advance(9)
    eq(p:GetState(), "UNKNOWN")
    assert(GF.App.recoveryBlocked)
    local id = p:GetPending().localTransactionId
    assert(GF.App:ResolveTransaction(id, false))
    eq(GF.App.ledger:Get(id).status, "failed")
    assert(not GF.App.recoveryBlocked)
    p.env.query, p.env.submit = beforeQuery, beforeSubmit
end)
test("history cannot execute purchases", function()
    local snapshot = GF.App:GetHistory()[1]
    assert(GF.App:ViewSnapshot(GF.App:GetMarketKey(), snapshot.id))
    eq(select(2, GF.App:RequestPurchase({})), "snapshot_read_only")
    GF.App:ClearSnapshotView()
end)
test("virtualized results show rows after the first viewport", function()
    local original = GF.App.visible
    GF.App.visible = {}
    for i = 1, 100 do GF.App.visible[i] = {itemId = i, itemName = "Row " .. i, quantity = 1, buyoutTotal = 100, profit = i, roi = i} end
    GF.UI.ResultsTable.scrollFrame:SetVerticalScroll(1000)
    GF.UI.ResultsTable.Refresh()
    eq(GF.UI.ResultsTable.rows[1].dataIndex, math.floor(1000 / GF.UI.ResultsTable.ROW_H) + 1)
    eq(GF.App.visible[1].profit, 1) -- display sorting must not mutate app rows
    GF.App.visible = original
    GF.UI.ResultsTable.scrollFrame:SetVerticalScroll(0)
end)
test("corrupt ledger records cannot crash metrics", function()
    local ledger = GF.Domain.Ledger.New()
    eq(ledger:Load({{id = "bad", status = "received", purchasedCost = "x"},
        {id = "bad2", strategy = "vendor", status = "received", purchasedCost = 10, purchasedQuantity = 1, marketKey = "m", disposals = {"invalid"}}}), 0)
    eq(ledger:Metrics().transactions, 0)
end)
test("unlimited budget and live profit filters", function()
    local p = GF.Domain.PurchaseManager.New({getSessionBudget = function() return 0 end})
    eq(p:GetRemainingBudget(), math.huge)
    local p2 = manager()
    p2.quote.profit = 0
    eq(select(2, p2:BeginConfirm()), "not_profitable")
end)
test("future schema untouched and saving disabled", function()
    local original = GoblinFlipDB
    local saved = {schemaVersion = 99, settings = {custom = "keep"}}
    GoblinFlipDB = saved
    local db, supported = GF.Settings.Initialize(saved)
    assert(not supported and GF.Settings.readOnly); assert(db ~= saved)
    GF.App:Save(); eq(saved.history, nil); eq(saved.settings.custom, "keep")
    assert(not GF.Settings.Set("minProfit", 1))
    GoblinFlipDB = original; GF.Settings.Initialize(original)
end)
test("migration keeps a backup and saved pending spend recovers", function()
    local original = GF.Settings.db
    local old = {schemaVersion = 1, settings = {minProfit = 321}, session = {spent = 123}}
    local upgraded = GF.Settings.Initialize(old)
    eq(upgraded.schemaVersion, 2); eq(upgraded.settings.minProfit, 321)
    eq(upgraded.migrationBackup.schemaVersion, 1); eq(upgraded.migrationBackup.session.spent, 123)
    local ledger = GF.Domain.Ledger.New()
    local tx = assert(ledger:Create({strategy = "vendor", marketKey = "m", itemId = 123, purchasedQuantity = 1, purchasedCost = 100}))
    tx.budgetCounted = true
    local restored = GF.Domain.Ledger.New()
    eq(restored:Load(ledger:Export()), 1)
    assert(restored:Get(tx.id).budgetCounted)
    local active = GF.App.ledger
    GF.App.ledger = restored; GF.App:RecoverPendingPurchases()
    assert(GF.App.recoveryBlocked); eq(restored:Get(tx.id).status, "uncertain")
    GF.App.ledger = active; GF.App:RecoverPendingPurchases()
    GF.Settings.Initialize(original)
end)
test("corrupt snapshots and alert signatures are skipped", function()
    local index = GF.Domain.OpportunityIndex.New()
    eq(index:LoadSerialized({m = {{id = "bad", observedAt = "yesterday"},
        {id = "valid", observedAt = time(), opportunities = {"broken"}, disenchant = false}}}), 1)
    eq(#index:History("m")[1].opportunities, 0)
    GF.App.notifications:Load({signatures = {m = {"good", false, 0/0}}})
end)
test("copper allocation stays exact at the integer limit", function()
    eq(GF.Util.AllocateCopper(GF.MAX_COPPER, 2, 3), 6004799503160660)
    for amount = 0, 100 do
        for part = 0, 13 do eq(GF.Util.AllocateCopper(amount, part, 13), math.floor(amount * part / 13)) end
    end
end)
test("all setup pages render and finish without buying", function()
    GF.UI.Onboarding.Show()
    for i = 1, 7 do GF.UI.Onboarding.SaveStep(i); GF.UI.Onboarding.Render() end
    GF.UI.Onboarding.next:Click()
    assert(GF.Settings.db.onboarding.completed)
end)
test("probe reports APIs and price addons without errors", function()
    local names = {}
    for _, entry in ipairs(GF.SlashCommands.ListCommands()) do names[entry.cmd] = true end
    assert(names.probe, "probe command missing")
    local report = GF.Probe.Run(2589)
    assert(type(report.apis) == "table")
    assert(type(report.priceAddons) == "table")
end)
test("price source: own-scan snapshot, age, market, AH cut and fallback", function()
    local PS = GF.Domain.PriceSource
    local snap = PS.BuildSnapshot({
        {itemId = 2589, buyoutUnit = 1000.5},
        {itemId = 2589, buyoutUnit = 333.33},
    }, "m", 100)
    eq(snap.items[2589], 333)
    eq(PS.BuildSnapshot({}, "m", 100), nil)
    eq(PS.GetScanPrice(snap, "other", 2589, 160), nil)
    local price, age = PS.GetScanPrice(snap, "m", 2589, 160)
    eq(price, 333); eq(age, 60)
    eq(PS.SellToAH(1000, 5), 950)
    eq(PS.SellToAH(1000, 0), 1000)
    eq(PS.SellToAH(1000, 100), 0)
    eq(PS.NormalizeOrder({"bogus", "scan", "scan"})[1], "scan")
    eq(#PS.NormalizeOrder({"bogus"}), 1)
    local p, _, name = PS.GetPrice(2589, {"scan"}, {scan = function() return 333, 60 end}, 0)
    eq(p, 333); eq(name, "scan")
    eq(PS.GetPrice(2589, {"scan"}, {}, 0), nil)
end)
test("price settings: AH cut is a whole percent, price sources are normalized", function()
    assert(GF.Settings.Set("ahCutPercent", 5))
    assert(not GF.Settings.Set("ahCutPercent", 2.5), "fractional percent rejected")
    assert(not GF.Settings.Set("ahCutPercent", 101), "over 100 rejected")
    assert(GF.Settings.Set("priceSources", {"bogus"}))
    eq(GF.Settings.Get("priceSources")[1], "scan")
end)
test("scan saves a price snapshot, empty scans keep it, and lookups respect the market", function()
    local app = GF.App
    local savedResolve, savedComplete, savedIdentity = GF.ItemInfo.ResolveScan, app.CompleteScan, app.identity
    GF.ItemInfo.ResolveScan = function() end
    app.CompleteScan = function() end
    local ok, err = pcall(function()
        app.identity = {key = "m"}
        app:FinishNormalize({context = {marketKey = "m", observedAt = 100},
            GetListings = function() return {{itemId = 2589, buyoutUnit = 333.33}} end})
        eq(GF.Settings.db.priceSnapshot.items[2589], 333)
        app:FinishNormalize({context = {marketKey = "m", observedAt = 200},
            GetListings = function() return {} end, GetResult = function() return {} end})
        eq(GF.Settings.db.priceSnapshot.items[2589], 333)
        eq(app:GetItemPrice(2589), 333)
        app.identity = {key = "other"}
        eq(app:GetItemPrice(2589), nil)
    end)
    GF.ItemInfo.ResolveScan, app.CompleteScan, app.identity = savedResolve, savedComplete, savedIdentity
    GF.Settings.db.priceSnapshot = nil
    assert(ok, err)
end)
test("price slash command is registered", function()
    local hasPrice = {}
    for _, entry in ipairs(GF.SlashCommands.ListCommands()) do hasPrice[entry.cmd] = true end
    assert(hasPrice.price, "price command missing")
end)
test("options AH cut field saves a valid percent and rejects out of range", function()
    local box = GF.UI.Options.ahCutBox
    assert(box, "AH cut field missing")
    box:SetText("7")
    box.scripts.OnEnterPressed(box)
    eq(GF.Settings.Get("ahCutPercent"), 7)
    box:SetText("200")
    box.scripts.OnEnterPressed(box)
    eq(GF.Settings.Get("ahCutPercent"), 7)
    eq(box:GetText(), "7")
    GF.Settings.Set("ahCutPercent", 5)
end)
test("craft engine: profit, owned, craft-vs-buy, cycle, missing price, NPC route", function()
    local CE = GF.Domain.CraftEngine
    local function ctxFor(recipes, prices, opts)
        opts = opts or {}
        return {
            recipes = recipes, index = CE.BuildIndex(recipes),
            ahUnit = function(id) return prices[id] end,
            npcBuy = function() return nil end,
            npcSell = opts.npcSell or function() return nil end,
            owned = function(id) return (opts.owned or {})[id] or 0 end,
            ahCutPercent = 5,
        }
    end
    local r1 = {[1] = {outputItemId = 10, outputQty = 2, reagents = {{itemId = 20, count = 3}}}}
    local row = CE.EvaluateRecipe(1, ctxFor(r1, {[20] = 100, [10] = 1000}))
    eq(row.cost, 300); eq(row.value, 1900); eq(row.profit, 1600); eq(row.route, "AH")
    eq(CE.EvaluateRecipe(1, ctxFor(r1, {[20] = 100, [10] = 1000}, {owned = {[20] = 3}})).cost, 0)
    local r2 = {[1] = {outputItemId = 10, outputQty = 1, reagents = {{itemId = 20, count = 1}}},
                [2] = {outputItemId = 20, outputQty = 1, reagents = {{itemId = 30, count = 1}}}}
    eq(CE.Breakdown(20, 1, ctxFor(r2, {[20] = 500, [30] = 100}), {}).cost, 100)
    local r3 = {[1] = {outputItemId = 40, outputQty = 1, reagents = {{itemId = 41, count = 1}}},
                [2] = {outputItemId = 41, outputQty = 1, reagents = {{itemId = 40, count = 1}}}}
    local cyc = CE.EvaluateRecipe(1, ctxFor(r3, {}))
    eq(cyc.complete, false); eq(cyc.cost, nil)
    local r4 = {[1] = {outputItemId = 10, outputQty = 1, reagents = {{itemId = 50, count = 1}}}}
    local miss = CE.EvaluateRecipe(1, ctxFor(r4, {[10] = 1000}))
    eq(miss.complete, false); eq(miss.cost, nil)
    local npc = CE.EvaluateRecipe(1, ctxFor(r4, {[50] = 10}, {npcSell = function() return 900 end}))
    eq(npc.route, "NPC")
end)
test("recipe store keeps valid recipes per character and counts skipped ones", function()
    local RS = GF.Domain.RecipeStore
    local db = {}
    local saved, skipped = RS.Save(db, "A-R", {
        [1] = {outputItemId = 10, outputQty = 2, reagents = {{itemId = 20, count = 3}}},
        [2] = {outputItemId = nil, outputQty = 1, reagents = {{itemId = 20, count = 1}}},
    }, 100)
    eq(saved, 1); eq(skipped, 1)
    eq(RS.Recipes(db, "A-R")[1].outputQty, 2)
    eq(RS.Recipes(db, "B-R")[1], nil)
end)
test("profession reader reports no_api when the client lacks the recipe API", function()
    local _, _, status = GF.Professions.Read()
    eq(status, "no_api")
end)
test("merchant prices: zero and fractional copper are rejected, lookups report age", function()
    local PS = GF.Domain.PriceSource
    local store = {}
    eq(PS.RecordMerchant(store, 2589, 0, 100), false)
    eq(PS.RecordMerchant(store, 2589, 12.5, 100), false)
    eq(PS.RecordMerchant(store, 2589, 45, 100), true)
    local price, seenAt = PS.MerchantPrice(store, 2589)
    eq(price, 45); eq(seenAt, 100)
    eq(PS.MerchantPrice(store, 999), nil)
end)
test("merchant hook records buy prices and skips zero", function()
    local saved = {GetMerchantNumItems = _G.GetMerchantNumItems, GetMerchantItemInfo = _G.GetMerchantItemInfo, GetMerchantItemID = _G.GetMerchantItemID}
    _G.GetMerchantNumItems = function() return 2 end
    _G.GetMerchantItemInfo = function(i) return "x", nil, (i == 1) and 45 or 0 end
    _G.GetMerchantItemID = function(i) return 100 + i end
    local ok, recorded = pcall(GF.Merchant.RecordPrices, 100)
    _G.GetMerchantNumItems, _G.GetMerchantItemInfo, _G.GetMerchantItemID = saved.GetMerchantNumItems, saved.GetMerchantItemInfo, saved.GetMerchantItemID
    assert(ok, recorded)
    eq(recorded, 1)
    eq(GF.Settings.db.merchantPrices[101][1], 45)
    eq(GF.Settings.db.merchantPrices[102], nil)
    GF.Settings.db.merchantPrices = nil
end)
test("per-character recipe file migrates into the account database once", function()
    local db = GF.Settings.db
    local savedOld, savedChars, savedCharDB = _G.GoblinFlipCharDB, db.characters, GF.CharDB
    _G.GoblinFlipCharDB = {characters = {Old = {recipes = {}}, Kept = {recipes = {x = 1}}}}
    db.characters = {Kept = {}}
    GF.App:MigrateCharacters(db)
    assert(GF.CharDB == db, "CharDB must be the account DB")
    assert(db.characters.Old, "old character not copied")
    eq(db.characters.Kept.recipes, nil)
    eq(_G.GoblinFlipCharDB.characters, nil)
    db.characters, _G.GoblinFlipCharDB, GF.CharDB = savedChars, savedOld, savedCharDB
end)
test("inventory totals, allocation order and sell list", function()
    local I = GF.Domain.Inventory
    local db = {}
    I.Set(db, "R/A", "bags", {[5] = 3, [6] = 0}, 1)
    I.Set(db, "R/A", "mail", {[5] = 2}, 1)
    I.Set(db, "R/B", "bank", {[5] = 4}, 1)
    local totals = I.Totals(db)
    eq(totals[5].total, 9); eq(totals[6], nil)
    local a = I.Allocate(totals, 5, 6, "R/A")
    eq(#a, 3); eq(a[1].charKey, "R/A"); eq(a[1].source, "bags"); eq(a[2].source, "mail")
    eq(a[3].charKey, "R/B"); eq(a[3].qty, 1)
    local rows = I.SellList(totals, {ahUnit = function() return 100 end, npcSell = function() return 90 end, ahCutPercent = 5})
    eq(rows[1].unit, 95); eq(rows[1].value, 855); eq(rows[1].route, "AH")
end)
test("craft engine spends owned stock once across branches and reports opportunity cost", function()
    local CE = GF.Domain.CraftEngine
    local ctx = {
        recipes = {
            [1] = {outputItemId = 10, outputQty = 1, reagents = {{itemId = 20, count = 2}, {itemId = 21, count = 1}}},
            [2] = {outputItemId = 21, outputQty = 1, reagents = {{itemId = 20, count = 2}}},
        },
        ahUnit = function(id) return ({[10] = 1000, [20] = 100})[id] end,
        npcBuy = function() return nil end, npcSell = function() return nil end,
        owned = function(id) return id == 20 and 3 or 0 end, ahCutPercent = 0,
    }
    ctx.index = CE.BuildIndex(ctx.recipes)
    local row = CE.EvaluateRecipe(1, ctx)
    -- 3 owned of item 20: 2 go to the recipe itself, only 1 is left for the intermediate (needs 2).
    eq(row.used[20], 3); eq(row.buys[20], 1); eq(row.cost, 100)
    eq(row.matValue, 300); eq(row.profitAfterMats, 1000 - 100 - 300)
end)
test("inventory adapter reads bags and mail through guarded APIs", function()
    local saved = {_G.C_Container, _G.GetInboxNumItems, _G.GetInboxItemLink, _G.GetInboxItem, GF.CharDB}
    GF.CharDB = {}
    _G.C_Container = {GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemInfo = function(_, slot) return slot == 1 and {itemID = 7, stackCount = 5} or nil end}
    _G.GetInboxNumItems = function() return 1 end
    _G.GetInboxItemLink = function(_, a) return a == 1 and "|Hitem:9:0|h[x]|h" or nil end
    _G.GetInboxItem = function() return "x", 9, 1, 3 end
    GF.Inventory.Scan("bags"); GF.Inventory.Scan("mail")
    local inv = GF.CharDB.characters[GF.Settings.GetCharacterKey()].inventory
    eq(inv.bags.counts[7], 5); eq(inv.mail.counts[9], 3); eq(inv.bank, nil)
    _G.C_Container, _G.GetInboxNumItems, _G.GetInboxItemLink, _G.GetInboxItem, GF.CharDB = (table.unpack or unpack)(saved, 1, 5)
end)
test("wealth series carries values forward, ignores transfers and summarises", function()
    local W = GF.Domain.Wealth
    local db, D = {}, 86400
    W.Record(db, "R/A", {gold = 1000}, 10 * D)
    W.Record(db, "R/A", {gold = 1500, items = 100}, 10 * D + 5)   -- same day replaces
    W.Record(db, "R/B", {gold = 500}, 11 * D)
    W.Record(db, "R/A", {gold = 1000, items = 100}, 12 * D)        -- 500 moved to B, not income
    W.Record(db, "R/B", {gold = 1000}, 12 * D)
    assert(not W.Record(db, "R/A", {gold = -1}, 12 * D))
    local series = W.Series(db, 4, 12 * D)
    eq(#series, 3)                                    -- day 9 has no data yet
    eq(series[1].total, 1600); eq(series[2].total, 2100); eq(series[3].total, 2100)
    local s = W.Summary(series)
    eq(s.days, 2); eq(s.sum, 500); eq(s.best.delta, 500); eq(s.worst.delta, 0); eq(s.streak, 1)
    eq(W.PerCharacter(db)[1].key, "R/A")
    local d2 = {}
    for i = 1, 400 do W.Record(d2, "R/A", {gold = i}, i * D) end
    eq(#d2.characters["R/A"].wealth, 365)
end)
test("chart layout puts bars on the baseline and negatives below zero", function()
    local C = GF.UI.Charts
    local r = C.Layout({0, 50, 100}, 30, 100)
    eq(r[3].h, 100); eq(r[3].y, 0); eq(r[1].h, 1)
    local n = C.Layout({-50, 50}, 20, 100)
    eq(n[2].y, 50); eq(n[2].h, 50); eq(n[1].y, 0); eq(n[1].positive, false)
    eq(#C.Layout({}, 10, 10), 0)
end)
test("overview data, text and the AddOns settings entry", function()
    local app = GF.App
    local savedDB = GF.CharDB
    GF.CharDB = {}
    local ok, err = pcall(function()
        GF.Domain.Wealth.Record(GF.CharDB, GF.Settings.GetCharacterKey(), {gold = 12345}, app:GetOverview().now)
        local o = app:GetOverview(7)
        eq(#o.series, 1)
        local t = GF.UI.Overview.Format(o)
        assert(t.wealth:find("1", 1, true))
        assert(app:RecordWealth())
        GF.UI.SelectPage("overview")
        eq(GF.UI.page, "overview")
    end)
    GF.CharDB = savedDB
    assert(ok, err)
    assert(GF.UI.SettingsCategory.panel, "settings panel missing")
end)
test("craft rows filter by crafter and completeness and sort with missing values last", function()
    local CE = GF.Domain.CraftEngine
    local rows = {
        {name = "b", profit = 10, complete = true, crafter = "R/A"},
        {name = "a", profit = 10, complete = true, crafter = "R/B"},
        {name = "c", profit = 50, complete = true, crafter = "R/A"},
        {name = "d", complete = false, crafter = "R/A"},
    }
    local out = CE.Arrange(rows, {})
    eq(out[1].name, "c"); eq(out[2].name, "a"); eq(out[4].name, "d")
    eq(CE.Arrange(rows, {hideIncomplete = true})[4], nil)
    eq(#CE.Arrange(rows, {crafter = "R/A"}), 3)
    local asc = CE.Arrange(rows, {desc = false})
    eq(asc[1].name, "a"); eq(asc[4].name, "d")
end)
test("farm session counts only gains, values best use, ranks per hour", function()
    local F = GF.Domain.Farm
    local s = F.Start("Mine", 1000, {[1] = 5, [2] = 10}, 500)
    F.Update(s, {[1] = 8, [2] = 4, [3] = 20}, 800)          -- item 2 spent: not negative loot
    eq(s.items[1], 3); eq(s.items[2], nil); eq(s.items[3], 20); eq(s.gold, 300)
    local ctx = {
        ahUnit = function(id) return id == 1 and 100 or nil end, npcSell = function(id) return id == 3 and 7 or nil end,
        ahCutPercent = 0,
        craftUnit = function(id) if id == 1 then return 250, 9, "Bar" end end,
    }
    local v = F.Value(s, ctx)
    eq(v.rows[1].itemId, 1); eq(v.rows[1].use, "craft"); eq(v.rows[1].bestValue, 750); eq(v.rows[1].rawValue, 300)
    eq(v.rows[2].use, "sell"); eq(v.bestTotal, 750 + 140); eq(v.total, 300 + 890)
    eq(F.PerHour(v.total, 3600), 1190); eq(F.PerHour(5, 0), 0)
    local db = {}
    assert(F.Stop(db, s, v, 1000 + 3600)); assert(not F.Stop(db, s, v, 9999))
    eq(db.sessions[1].result.perHour, 1190); eq(db.sessions[1].baseline, nil)
    local s2 = F.Start("Mine", 0, {}, 0); s2.items = {}; s2.gold = 100
    F.Stop(db, s2, {gold = 100, rawTotal = 0, bestTotal = 0, total = 100}, 3600)
    local s3 = F.Start("Other", 0, {}, 0); s3.gold = 5000
    F.Stop(db, s3, {gold = 5000, rawTotal = 0, bestTotal = 0, total = 5000}, 3600)
    local rank = F.Rank(db.sessions)
    eq(rank[1].name, "Other"); eq(rank[2].name, "Mine"); eq(rank[2].runs, 2); eq(rank[2].perHour, 645)
end)
test("farm start, live status, stop through the app, HUD and page text", function()
    local app, saved = GF.App, {_G.C_Container, GF.CharDB, GF.Settings.db.farm}
    GF.CharDB = GF.Settings.db
    GF.Settings.db.farm = nil
    local bag = {[1] = {itemID = 7, stackCount = 2}}
    _G.C_Container = {GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
        GetContainerItemInfo = function(_, slot) return bag[slot] end}
    local ok, err = pcall(function()
        assert(app:FarmStart("Test farm"))
        local again, reason = app:FarmStart("x"); eq(again, false); eq(reason, "farm_running")
        bag[1] = {itemID = 7, stackCount = 6}
        app.farmDirty = true
        local st = app:GetFarmStatus(true)
        eq(st.session.items[7], 4)
        local lines = GF.UI.FarmHUD.Format(st)
        assert(lines[1]:find("Test farm", 1, true), "HUD title")
        local text = GF.UI.FarmView.Format(st, app:GetFarmHistory(), "sessions", {type = "current"})
        assert(text.summary:find("Test farm", 1, true))
        assert(text.rows[1].title:find("Test farm", 1, true), "the running session is the first row")
        eq(text.detail.title, "Test farm")
        assert(#text.detail.loot >= 1, "the running session lists its loot")
        GF.UI.SelectPage("farm")
        local stopped, session = app:FarmStop()
        assert(stopped); eq(session.name, "Test farm")
        eq(app:GetFarmStatus(), nil)
        local stopAgain, why = app:FarmStop(); eq(stopAgain, false); eq(why, "farm_not_running")
        eq(app:GetFarmHistory().ranking[1] ~= nil or session.result.seconds == 0, true)
        assert(session.loot and session.loot[1], "a stopped session keeps its loot lines")
        SlashCmdList.GOBLINFLIP("farm start Slash")
        assert(app:FarmDB().current)
        SlashCmdList.GOBLINFLIP("farm stop")
        eq(app:FarmDB().current, nil)
    end)
    _G.C_Container, GF.CharDB, GF.Settings.db.farm = saved[1], saved[2], saved[3]
    assert(ok, err)
end)
test("character summary, link export and import merge safely", function()
    local C = GF.Domain.Characters
    local a = {characters = {
        ["R/A"] = {recipes = {[1] = {}, [2] = {}}, wealth = {{day = 10, gold = 100, items = 50}, {day = 11, gold = 200, items = 50}},
            inventory = {bags = {counts = {[5] = 3}, at = 900000}, mail = {counts = {[6] = 1}, at = 800000}}},
        ["R/B"] = {wealth = {{day = 11, gold = 1000, items = 0}}},
    }}
    local rows = C.Summary(a)
    eq(rows[1].key, "R/B"); eq(rows[2].total, 250); eq(rows[2].recipes, 2); eq(rows[2].ages.bags, 900000)
    local text = C.Export(a)
    local b = {characters = {["R/A"] = {wealth = {{day = 10, gold = 1, items = 1}},
        inventory = {bags = {counts = {[5] = 99}, at = 950000}}}}}
    local res = C.Import(b, text)
    eq(res.added, 1); eq(res.updated, 1)
    eq(b.characters["R/B"].linked, true); eq(b.characters["R/B"].wealth[1].gold, 1000)
    eq(#b.characters["R/A"].wealth, 2); eq(b.characters["R/A"].wealth[1].gold, 1)   -- own day kept, missing day added
    eq(b.characters["R/A"].inventory.bags.counts[5], 99)                            -- local snapshot is newer
    eq(b.characters["R/A"].inventory.mail.counts[6], 1)                             -- missing source taken
    local bad = C.Import({}, text:gsub("1000", "9999"))
    eq(bad, false)
    local _, why = C.Import({}, "GF1~C|x~K|1"); eq(why, "checksum")
    eq(select(2, C.Import({}, nil)), "empty")
    assert(C.Forget(b, "R/B")); assert(not C.Forget(b, "R/B"))
end)
test("characters page renders rows, protects the current character and links accounts", function()
    local V, app = GF.UI.CharactersView, GF.App
    local saved = GF.CharDB
    GF.CharDB = {characters = {[GF.Settings.GetCharacterKey()] = {wealth = {{day = 1, gold = 5, items = 0}}},
        ["R/Old"] = {wealth = {{day = 1, gold = 9, items = 0}}}}}
    local ok, err = pcall(function()
        V.Refresh()
        assert(V.rowButtons[1]:IsShown() and V.rowButtons[2]:IsShown() and not V.rowButtons[3]:IsShown())
        V.Select("R/Old")
        assert(V.detail.title:GetText():find("Old", 1, true), "the detail pane follows the selection")
        assert(V.detail.forget.enabled ~= false, "another character can be forgotten")
        V.Select(GF.Settings.GetCharacterKey())
        eq(V.detail.forget.enabled, false)                       -- the current character is protected
        local top = V.TopItems({inventory = {bags = {counts = {[5] = 2, [6] = 9}}}}, 1)
        eq(#top, 1); eq(top[1].itemId, 6)
        local forgot, reason = app:ForgetCharacter(GF.Settings.GetCharacterKey())
        eq(forgot, false); eq(reason, "own_character")
        assert(app:ForgetCharacter("R/Old"))
        local text = app:ExportLink()
        local good, result = app:ImportLink(text); assert(good); eq(result.added, 0)
        local bad, code = app:ImportLink("nonsense"); eq(bad, false); eq(code, "link_checksum")
        eq(V.Age(1000, 1000 + 7200), "2h"); eq(V.Age(nil, 5), "-")
        GF.UI.SelectPage("characters")
    end)
    GF.CharDB = saved
    assert(ok, err)
end)
test("price checker flags stale, disagreeing and below-vendor data and never trusts zero", function()
    local PC = GF.Domain.PriceCheck
    local r = PC.Evaluate({{source = "scan", copper = 100, age = 10}, {source = "tsm", copper = 120}}, 50)
    eq(r.price, 100); eq(r.source, "scan"); eq(r.sources, 2); eq(next(r.flags), nil)
    r = PC.Evaluate({{source = "scan", copper = 100, age = 3 * 86400}, {source = "tsm", copper = 400}}, 150)
    assert(r.flags.stale and r.flags.disagree and r.flags.belowVendor)
    r = PC.Evaluate({{source = "scan", copper = 0}, {source = "tsm"}}, nil)
    assert(r.flags.none); eq(r.price, nil)
    local s = PC.Summarize({{itemId = 1, result = r}, {itemId = 2, spread = 4, result = {flags = {disagree = true}}},
        {itemId = 3, spread = 9, result = {flags = {belowVendor = true}}}}, 1)
    eq(s.total, 3); eq(s.none, 1); eq(s.priced, 2); eq(#s.worst, 1); eq(s.worst[1].itemId, 3)
end)
test("optional price addons are used only when installed and never required", function()
    local PS = GF.Domain.PriceSource
    local order = PS.EffectiveOrder({"scan"}, {auctionator = true, tsm = false})
    eq(#order, 2); eq(order[2], "auctionator")
    eq(#PS.EffectiveOrder({"tsm", "scan"}, {tsm = true, auctionator = true}), 3)
    eq(#PS.EffectiveOrder({"scan"}, nil), 1)
    -- unusable sources are dropped even when the user listed them; auto puts usable ones first
    local manual = PS.EffectiveOrder({"tsm", "scan"}, {auctionator = true})
    eq(manual[1], "scan"); eq(manual[2], "auctionator"); eq(#manual, 2)
    local auto = PS.EffectiveOrder({"scan"}, {tsm = true, auctionator = true}, true)
    eq(auto[1], "auctionator"); eq(auto[2], "tsm"); eq(auto[3], "scan")
    eq(PS.EffectiveOrder({"scan"}, {}, true)[1], "scan")
    local saved = {_G.Auctionator, _G.TSM_API}
    _G.Auctionator = nil; _G.TSM_API = nil
    local PA = GF.PriceAddons
    eq(PA.Installed().auctionator, false); eq(PA.Auctionator(5), nil); eq(PA.TSM(5), nil)
    _G.Auctionator = {API = {v1 = {GetAuctionPriceByItemID = function(c, id) return c == "GoblinFlip" and id * 10 or nil end,
        GetAuctionAgeByItemID = function() return 1 end}}}
    _G.TSM_API = {GetCustomPriceValue = function(src, item) if item == "i:7" then return 777 end end}
    local copper, age = PA.Auctionator(5); eq(copper, 50); eq(age, 86400)
    eq(PA.TSM(7), 777); eq(PA.TSM(8), nil)
    GF.App.priceProbe = nil
    _G.TSM_API.GetCustomPriceValue = function(_, item) return item == "i:2589" and 50 or nil end   -- prices one common material
    local probe = GF.App:ProbePriceSources(true)
    assert(probe.auctionator.usable and probe.auctionator.priced > 0, "Auctionator answers for items, so it is usable")
    assert(probe.tsm.installed and probe.tsm.usable and probe.tsm.priced == 1, "TSM prices one sampled item, so it is usable")
    local result = GF.App:CheckPrice(7)
    assert(result.source == "auctionator" or result.source == "tsm", "usable addons come before our own scan")
    -- an installed addon that returns nothing must be ignored
    _G.Auctionator.API.v1.GetAuctionPriceByItemID = function() return nil end
    _G.TSM_API.GetCustomPriceValue = function() return nil end
    local none = GF.App:ProbePriceSources(true)
    assert(none.auctionator.installed and not none.auctionator.usable and not none.tsm.usable)
    eq(GF.App:GetPriceOrder()[1], "scan")
    GF.App.priceProbe = nil
    local lines = GF.App:GetPriceHealthLines(); eq(#lines, 3)
    _G.Auctionator, _G.TSM_API = saved[1], saved[2]
    SlashCmdList.GOBLINFLIP("pricecheck 7")
    SlashCmdList.GOBLINFLIP("pricecheck")
end)
test("auction house state: a shown frame proves open, close events and hooks close it", function()
    local app = GF.App
    local saved = {_G.AuctionHouseFrame, app.ahOpen}
    app.ahOpen = false
    _G.AuctionHouseFrame = {IsShown = function() return true end}
    assert(app:IsAuctionHouseOpen(), "a shown AH frame must count as open even without events")
    _G.AuctionHouseFrame = {IsShown = function() return false end}
    app.ahOpen = true      -- open event arrived before the frame is shown: must not be overwritten
    assert(app:IsAuctionHouseOpen(), "an event-set open flag must survive a not-yet-shown frame")
    app:HandleEvent("AUCTION_HOUSE_CLOSED")
    assert(not app:IsAuctionHouseOpen(), "the close event must close it")
    _G.AuctionHouseFrame, app.ahOpen = saved[1], saved[2]
    assert(GF.version:match("^%d+%.%d+%.%d+"), "version: " .. tostring(GF.version))
end)
test("enchanting is detected from the profession list or the Disenchant spell", function()
    local DB = GF.DisenchantBuddy
    local saved = {_G.GetProfessions, _G.GetProfessionInfo, _G.IsPlayerSpell, _G.C_TradeSkillUI, _G.GetNumSkillLines}
    _G.C_TradeSkillUI, _G.GetNumSkillLines = nil, nil
    _G.GetProfessions = function() return 1, 2 end
    _G.GetProfessionInfo = function(i)
        if i == 1 then return "Mining", 0, 100, 300, 0, 0, 186 end
        return "Enchanting", 0, 75, 300, 0, 0, 333
    end
    _G.IsPlayerSpell = nil
    local ok = DB.DetectSkill(true); assert(ok, "profession list should verify Enchanting")
    eq(DB.GetSkillStatus().evidence, "GetProfessionInfo")
    _G.GetProfessions = function() return 1 end
    assert(not DB.DetectSkill(true), "no Enchanting and no spell must stay unverified")
    _G.IsPlayerSpell = function(id) return id == 13262 end
    assert(DB.DetectSkill(true)); eq(DB.GetSkillStatus().evidence, "Disenchant spell known")
    _G.GetProfessions, _G.GetProfessionInfo, _G.IsPlayerSpell, _G.C_TradeSkillUI, _G.GetNumSkillLines = (table.unpack or unpack)(saved, 1, 5)
    DB.DetectSkill(true)
end)
test("AH tab is a slim scan panel; the window opens on request or when the player wants it beside the AH", function()
    local UI, app = GF.UI, GF.App
    local saved = {GF.Settings.db.settings.standaloneMode, app.ahOpen}
    local opened = 0
    local sShow = UI.Standalone.Show
    UI.Standalone.Show = function() opened = opened + 1 end
    local ok, err = pcall(function()
        GF.Settings.db.settings.standaloneMode = false
        app:OnAuctionHouseOpened(); eq(opened, 0)                    -- AH opening does not pop up the window
        GF.Settings.db.settings.standaloneMode = true
        app:OnAuctionHouseOpened(); eq(opened, 1)                    -- unless the player asked for it
        UI.Open("ledger"); eq(opened, 2); eq(UI.page, "ledger")      -- /gf and the minimap always open the window
    end)
    UI.Standalone.Show = sShow
    GF.Settings.db.settings.standaloneMode, app.ahOpen = saved[1], saved[2]
    assert(ok, err)
end)
test("AH panel shows state, numbers and the latest results", function()
    local P, app = GF.UI.AHPanel, GF.App
    local saved = {app.ahOpen, _G.AuctionHouseFrame}
    _G.AuctionHouseFrame = nil
    app.ahOpen = true
    local ok, err = pcall(function()
        P.Refresh()
        assert(P.scan.enabled ~= false, "scan is enabled while the AH is open and nothing runs")
        app.ahOpen = false
        P.Refresh()
        eq(P.scan.enabled, false)
        assert(P.StateText({scanState = GF.SCAN_STATE.IDLE}, true):find("Ready", 1, true) or GetLocale() == "deDE")
        assert(P.AgeText(0, 100) == GF.L["No scan yet"])
        eq(P.AgeText(1000, 1000 + 600), string.format(GF.L["%d min ago"], 10))
    end)
    app.ahOpen, _G.AuctionHouseFrame = saved[1], saved[2]
    assert(ok, err)
end)
test("minimap icon reports its state and can be reset", function()
    local M = GF.UI.MinimapIcon
    assert(M.Status():find("button created", 1, true), M.Status())
    GF.Settings.db.minimapIcon.hide = true
    assert(M.Reset():find("hidden by setting: false", 1, true))
    SlashCmdList.GOBLINFLIP("minimap")
    assert(type(_G.GoblinFlip_OnAddonCompartmentClick) == "function")
end)
test("every page has a content frame with anchors, or WoW would draw nothing", function()
    SlashCmdList.GOBLINFLIP("")
    for id, page in pairs(GF.UI.pages) do
        local anchored = false
        for _, frame in ipairs(mock.frames) do
            if frame.parent == page and (frame.allPoints or frame.point) then anchored = true end
        end
        assert(anchored, "page '" .. id .. "' has no anchored content frame")
    end
end)
test("heatmap layout aligns weekdays and scales levels; bars scale to the largest", function()
    local C = GF.UI.Charts
    local cells = C.Heatmap({[3] = 100, [2] = -50, [1] = 0, [-5] = 20}, 3, 2)   -- day 3 is a Sunday
    eq(#cells, 14)
    local last = cells[#cells]
    eq(last.day, 3); eq(last.col, 1); eq(last.row, 6); eq(last.level, 3)
    eq(cells[1].row, 0); eq(cells[1].col, 0)                                   -- first column starts on a Monday
    local byDay = {}
    for _, c in ipairs(cells) do byDay[c.day] = c end
    eq(byDay[2].level, -2); eq(byDay[1].level, 0); eq(byDay[-5].level, 1); eq(byDay[0].level, nil)
    local w = C.HBars({50, 100, 0}, 110)
    eq(w[2], 110); eq(w[1], 55); eq(w[3], 0)
    eq(C.HBars({0, 0}, 10)[1], 0)
end)
test("overview cards, chips and heatmap cells are anchored and sized", function()
    local O = GF.UI.Overview
    GF.UI.SelectPage("overview")
    O.Refresh()
    local anchored, cards = 0, 0
    for _, frame in ipairs(mock.frames) do
        if frame.parent == O.frame then
            cards = cards + 1
            assert(frame.point, "overview card without an anchor")
            assert(frame.width > 0 and frame.height > 0, "overview card without a size")
            anchored = anchored + 1
        end
    end
    assert(cards >= 6, "expected the overview cards, got " .. cards)
    assert(O.heat.cells and #O.heat.cells >= 85 and #O.heat.cells <= 91, "13 weeks of heatmap cells expected")
    for _, cell in ipairs(O.heat.cells) do assert(cell.point and cell.width > 0, "heatmap cell without anchor or size") end
    for _, chip in ipairs(O.chips) do assert(chip.point and chip.width > 0) end
end)
test("crafting page: search, sell mode, selection and detail pane", function()
    local V, app = GF.UI.CraftingView, GF.App
    local saved = {app.identity, GF.CharDB, GF.Settings.db.priceSnapshot, _G.C_Item}
    local ok, err = pcall(function()
        app.identity = {key = "m"}
        GF.Settings.db.priceSnapshot = {marketKey = "m", observedAt = 100, items = {[20] = 100, [10] = 1000}}
        local key = GF.Settings.GetCharacterKey()
        GF.CharDB = {characters = {[key] = {recipes = {
            [1] = {name = "Alpha", outputItemId = 10, outputQty = 2, reagents = {{itemId = 20, count = 3}}},
            [2] = {name = "Beta", outputItemId = 10, outputQty = 1, reagents = {{itemId = 20, count = 1}}},
        }, inventory = {bags = {counts = {[20] = 2}, at = 1}}}}}
        _G.C_Item = {GetItemInfo = function() return nil end}
        V.mode, V.search, V.crafter, V.hideIncomplete = "recipes", nil, nil, false
        V.Refresh()
        assert(V.rowButtons[1]:IsShown() and V.rowButtons[2]:IsShown() and not V.rowButtons[3]:IsShown())
        V.search = "alp"; V.Refresh()
        assert(V.rowButtons[1]:IsShown() and not V.rowButtons[2]:IsShown(), "search should keep only Alpha")
        assert(V.rowButtons[1].cells[1]:GetText():find("Alpha", 1, true))
        V.rowButtons[1]:Click()
        eq(V.selectedRecipeId, 1)
        assert(V.detail.title:GetText():find("Alpha", 1, true), "detail title")
        assert(V.shoppingButtons[1]:IsShown(), "reagent row missing")
        assert(V.rowButtons[1].selectedTex:IsShown(), "selected mark missing")
        V.search = nil
        V.SetMode("sell")
        assert(V.rowButtons[1]:IsShown(), "owned item should be listed in sell mode")
        V.rowButtons[1]:Click()
        eq(V.selectedItemId, 20)
        assert(V.shoppingButtons[1]:IsShown(), "where-it-is row missing")
        V.SetMode("recipes")
        V.CycleSort(); V.CycleSort()
        eq(V.sortKey, "cost")
    end)
    app.identity, GF.CharDB, GF.Settings.db.priceSnapshot, _G.C_Item = saved[1], saved[2], saved[3], saved[4]
    V.mode, V.search, V.selectedRecipeId, V.selectedItemId = "recipes", nil, nil, nil
    V.sortKey, V.desc = "profit", true
    assert(ok, err)
end)
test("profession reader: modern API keeps names and learned recipes only; legacy API works without it", function()
    local P = GF.Professions
    local saved = {_G.C_TradeSkillUI, _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillItemLink,
        _G.GetTradeSkillNumReagents, _G.GetTradeSkillReagentInfo, _G.GetTradeSkillReagentItemLink,
        _G.GetTradeSkillNumMade, _G.GetTradeSkillRecipeLink, GF.CharDB}
    GF.CharDB = GF.Settings.db
    local key = GF.Settings.GetCharacterKey()
    local ok, err = pcall(function()
        _G.C_TradeSkillUI = {
            GetAllRecipeIDs = function() return {11, 12} end,
            GetRecipeInfo = function(id) return {name = id == 11 and "Known" or "Unknown", learned = id == 11} end,
            GetRecipeSchematic = function() return {outputItemID = 500, quantityMin = 1, reagentSlotSchematics = {
                {quantityRequired = 2, reagentType = 1, reagents = {{itemID = 600}}},
                {quantityRequired = 1, reagentType = 0, reagents = {{itemID = 601}}}}} end,
        }
        GF.CharDB.characters = {}
        local saved1 = P.Read(); eq(saved1, 1)
        local r = GF.CharDB.characters[key].recipes
        eq(r[11].name, "Known"); eq(r[12], nil); eq(#r[11].reagents, 1)
        -- legacy API
        _G.C_TradeSkillUI = nil
        _G.GetNumTradeSkills = function() return 3 end
        _G.GetTradeSkillInfo = function(i) if i == 1 then return "Weapons", "header" end return "Bar " .. i, "optimal" end
        _G.GetTradeSkillItemLink = function(i) return "|Hitem:70" .. i .. ":0|h[x]|h" end
        _G.GetTradeSkillNumReagents = function() return 1 end
        _G.GetTradeSkillReagentInfo = function() return "ore", 1, 3 end
        _G.GetTradeSkillReagentItemLink = function() return "|Hitem:800:0|h[ore]|h" end
        _G.GetTradeSkillNumMade = function() return 2, 2 end
        _G.GetTradeSkillRecipeLink = function(i) return "|Henchant:90" .. i .. "|h[x]|h" end
        GF.CharDB.characters = {}
        eq(P.Read(), 2)
        local lr = GF.CharDB.characters[key].recipes
        eq(lr[902].name, "Bar 2"); eq(lr[902].outputItemId, 702); eq(lr[902].outputQty, 2); eq(lr[902].reagents[1].itemId, 800)
        _G.GetNumTradeSkills = nil
        local _, _, status = P.Read(); eq(status, "no_api")
    end)
    _G.C_TradeSkillUI, _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillItemLink = saved[1], saved[2], saved[3], saved[4]
    _G.GetTradeSkillNumReagents, _G.GetTradeSkillReagentInfo, _G.GetTradeSkillReagentItemLink = saved[5], saved[6], saved[7]
    _G.GetTradeSkillNumMade, _G.GetTradeSkillRecipeLink, GF.CharDB = saved[8], saved[9], saved[10]
    assert(ok, err)
end)
test("automatic indexing opens each profession, reads and closes it", function()
    local P = GF.Professions
    local saved = {_G.C_TradeSkillUI, _G.GetProfessions, _G.GetProfessionInfo, _G.C_Timer, GF.CharDB, _G.InCombatLockdown}
    GF.CharDB = GF.Settings.db
    GF.CharDB.characters = {}
    local opened, closed, timers = {}, 0, {}
    local ok, err = pcall(function()
        _G.InCombatLockdown = function() return false end
        _G.GetProfessions = function() return 1, 2 end
        _G.GetProfessionInfo = function(i) return "P", 0, 1, 1, 1, 0, i == 1 and 164 or 333 end
        _G.C_Timer = {After = function(_, fn) timers[#timers + 1] = fn end}
        _G.C_TradeSkillUI = {
            OpenTradeSkill = function(line) opened[#opened + 1] = line end,
            CloseTradeSkill = function() closed = closed + 1 end,
            GetAllRecipeIDs = function() return {1} end,
            GetRecipeSchematic = function() return {outputItemID = 9, reagentSlotSchematics = {{quantityRequired = 1, reagents = {{itemID = 8}}}}} end,
        }
        P.auto = "idle"
        assert(P.IndexAll())
        local again, reason = P.IndexAll(); eq(again, false); eq(reason, "running")
        eq(#opened, 1); eq(opened[1], 164)
        timers[1]()                          -- first profession read and closed, second opens
        eq(#opened, 2); eq(opened[2], 333)
        timers[2]()
        eq(closed, 2); eq(P.auto, "done"); eq(P.autoCount, 2)
        _G.InCombatLockdown = function() return true end
        local blocked, why = P.IndexAll(); eq(blocked, false); eq(why, "combat")
        _G.InCombatLockdown = function() return false end
        _G.C_TradeSkillUI.OpenTradeSkill = nil
        local u, w = P.IndexAll(); eq(u, false); eq(w, "unsupported")
    end)
    _G.C_TradeSkillUI, _G.GetProfessions, _G.GetProfessionInfo, _G.C_Timer, GF.CharDB, _G.InCombatLockdown = saved[1], saved[2], saved[3], saved[4], saved[5], saved[6]
    P.auto = "idle"
    assert(ok, err)
end)
test("data status reports what is missing and what fixes it", function()
    local app = GF.App
    local saved = GF.CharDB
    GF.CharDB = {characters = {}}
    local ok, err = pcall(function()
        local s = app:GetDataStatus()
        eq(#s.items, 5)
        for i = 1, 4 do assert(not s.items[i].ok, s.items[i].id .. " should be missing") end
        assert(s.hint ~= "")
        local key = GF.Settings.GetCharacterKey()
        GF.Domain.Wealth.Record(GF.CharDB, key, {gold = 5}, app:Now())
        GF.Domain.Inventory.Set(GF.CharDB, key, "bags", {[1] = 1}, app:Now())
        local s2 = app:GetDataStatus()
        assert(s2.items[1].ok and s2.items[2].ok and not s2.items[3].ok)
        assert(s2.hint:find("Index professions", 1, true) or s2.hint:find("Berufe", 1, true) or s2.hint:find("recipe", 1, true))
        SlashCmdList.GOBLINFLIP("status")
        GF.UI.SelectPage("overview"); GF.UI.Overview.Refresh()
    end)
    GF.CharDB = saved
    assert(ok, err)
end)
test("gold flow is booked to categories and summarised", function()
    local F = GF.Domain.Flow
    eq(F.Classify(-50, {repair = true, merchant = true}), "repairs")
    eq(F.Classify(100, {merchant = true}), "vendor")
    eq(F.Classify(100, {auction = true}), "auction")
    eq(F.Classify(100, {mail = true}), "mail")
    eq(F.Classify(100, {}), "loot"); eq(F.Classify(-100, {}), "other")
    local db = {}
    assert(F.Add(db, "R/A", 10, "vendor", 300)); assert(F.Add(db, "R/A", 10, "repairs", -120))
    assert(F.Add(db, "R/B", 11, "vendor", -80)); assert(F.Add(db, "R/B", 11, "quest", 40))
    assert(not F.Add(db, "R/B", 11, "quest", 0)); assert(not F.Add(db, "R/B", 11, "quest", 1.5))
    F.Add(db, "R/C", 10, "loot", 5); F.Add(db, "R/C", 500, "loot", 10)   -- a far later day prunes day 10 of that character
    local s = F.Summary(db, 10, 11)
    eq(s.income, 340); eq(s.spend, 200); eq(s.net, 140)   -- R/C day 10 was pruned, so it is not counted
    eq(s.topSource.category, "vendor"); eq(s.topSource.amount, 300); eq(s.topSpend.category, "repairs")
    eq(F.Summary(db, 9, 9).income, 0); eq(F.Summary(db, 9, 9).topSource, nil)
    assert(not db.characters["R/C"].flow[10], "old days are pruned")
    -- adapter: money change while a merchant is open
    local T = GF.FlowTracker
    local saved = {GF.CharDB, T.lastMoney, T.ctx}
    GF.CharDB = {}
    T.ctx = {merchant = true}
    local money = mock.money
    T.lastMoney = money - 70
    T.OnMoney()
    local day = GF.Domain.Wealth.DayOf(time())
    eq(GF.CharDB.characters[GF.Settings.GetCharacterKey()].flow[day].vendor.income, 70)
    GF.CharDB, T.lastMoney, T.ctx = saved[1], saved[2], saved[3]
end)
test("every tab shows its data once there is data (set GF_DUMP=1 to print what each tab shows)", function()
    local app, UI = GF.App, GF.UI
    local key, now = GF.Settings.GetCharacterKey(), app:Now()
    local saved = {GF.CharDB, app.identity, GF.Settings.db.priceSnapshot, _G.C_Item, app.lastScanAt}
    GF.CharDB = {characters = {}}
    local D = 86400
    local ok, err = pcall(function()
        app.identity = {key = "m"}
        GF.Settings.db.priceSnapshot = {marketKey = "m", observedAt = now, items = {[20] = 100, [10] = 1000}}
        _G.C_Item = {GetItemInfo = function() return nil end}
        for i = 0, 6 do
            GF.Domain.Wealth.Record(GF.CharDB, key, {gold = 100000 + i * 5000, items = 2000}, now - (6 - i) * D)
            GF.Domain.Wealth.Record(GF.CharDB, "R/Alt", {gold = 50000 - i * 300, items = 0}, now - (6 - i) * D)
            GF.Domain.Flow.Add(GF.CharDB, key, GF.Domain.Wealth.DayOf(now - (6 - i) * D), "vendor", 5000)
            GF.Domain.Flow.Add(GF.CharDB, key, GF.Domain.Wealth.DayOf(now - (6 - i) * D), "repairs", -1200)
        end
        GF.Domain.Inventory.Set(GF.CharDB, key, "bags", {[20] = 9}, now)
        GF.Domain.RecipeStore.Save(GF.CharDB, key, {[1] = {name = "Test Potion", outputItemId = 10, outputQty = 1,
            reagents = {{itemId = 20, count = 3}}}}, now)
        app.lastScanAt = now - 300
        app:FarmStart("Dump farm"); app:FarmStop()
        local expectations = {overview = 8, crafting = 4, plan = 3, dashboard = 4, farm = 4, characters = 6, ledger = 1, history = 1,
            trade = 2, options = 10, health = 1}
        for page, minimum in pairs(expectations) do
            UI.SelectPage(page)
            if page == "overview" then UI.Overview.Refresh() elseif page == "crafting" then UI.CraftingView.Refresh()
            elseif page == "plan" then UI.PlanView.Refresh()
            elseif page == "dashboard" then UI.Dashboard.Refresh()
            elseif page == "farm" then UI.FarmView.Refresh() elseif page == "characters" then UI.CharactersView.Refresh() end
            local texts = {}
            for _, fs in ipairs(mock.fonts) do
                local p, inPage = fs.parent, false
                while p do if p == UI.pages[page] then inPage = true; break end; p = p.parent end
                if inPage and fs.text and fs.text ~= "" then texts[#texts + 1] = fs.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " / ") end
            end
            if os.getenv("GF_DUMP") then print("== " .. page .. " (" .. #texts .. " texts)"); for _, x in ipairs(texts) do print("   " .. x) end end
            assert(#texts >= minimum, page .. " shows only " .. #texts .. " texts, expected at least " .. minimum)
        end
        UI.AHPanel.Refresh()
    end)
    GF.CharDB, app.identity, GF.Settings.db.priceSnapshot, _G.C_Item, app.lastScanAt = saved[1], saved[2], saved[3], saved[4], saved[5]
    assert(ok, err)
end)
test("a page that fails to build shows its error and does not take the others down", function()
    local UI = GF.UI
    local saved = UI.Overview.Create
    UI.root:SetParent(nil)
    local sRoot, sPages, sNav = UI.root, UI.pages, UI.nav
    UI.root, UI.pages, UI.nav = nil, nil, nil
    UI.Overview.Create = function() error("boom") end
    local parent = CreateFrame("Frame", nil, UIParent)
    local ok, err = pcall(UI.Build, parent)
    UI.Overview.Create = saved
    local errors, pages = UI.buildErrors, UI.pages
    UI.root, UI.pages, UI.nav = sRoot, sPages, sNav
    assert(ok, err)
    assert(errors.overview and errors.overview:find("boom", 1, true), "the overview error must be recorded")
    eq(errors.trade, nil); eq(errors.crafting, nil); eq(errors.farm, nil); eq(errors.characters, nil)
    assert(pages.crafting and pages.farm and pages.characters)
    UI.buildErrors = {}
    for i = #mock.messages, 1, -1 do   -- the failure above is expected; keep it out of the final no-errors check
        if mock.messages[i]:find("boom", 1, true) then table.remove(mock.messages, i) end
    end
end)
test("settings page: category navigation switches tabs and the new switches write their settings", function()
    local O = GF.UI.Options
    O.SelectTab("scanning")
    eq(O.currentTab, "scanning")
    assert(O.tabButtons.scanning.active and not O.tabButtons.general.active, "the active category is marked")
    assert(O.heading:GetText() ~= "", "the category heading is shown")
    O.SelectTab("general")
    O.autoIndexCheck:SetChecked(false)
    O.autoIndexCheck:Click()
    eq(GF.Settings.Get("autoIndexProfessions"), O.autoIndexCheck:GetChecked() and true or false)
    O.priceAutoCheck:SetChecked(true)
    O.priceAutoCheck:Click()
    eq(GF.Settings.Get("priceAuto"), O.priceAutoCheck:GetChecked() and true or false)
    GF.Settings.Set("autoIndexProfessions", true); GF.Settings.Set("priceAuto", true)
end)
test("price history: scan price is a quantity-weighted lower quartile, days roll up to medians", function()
    local PH = GF.Domain.PriceHistory
    local scan = PH.ScanPrices({
        {itemId = 1, buyoutUnit = 100, quantity = 1}, {itemId = 1, buyoutUnit = 200, quantity = 10},
        {itemId = 1, buyoutUnit = 10000, quantity = 1}, {itemId = 2, buyoutUnit = 50, quantity = 3},
        {itemId = 3, buyoutUnit = 0, quantity = 1}, {itemId = 4, quantity = 1},
    })
    eq(scan[1].price, 200); eq(scan[1].min, 100); eq(scan[1].minQty, 1); eq(scan[1].qty, 12)   -- the lone 100 listing is not the price
    eq(scan[2].price, 50); eq(scan[3], nil); eq(scan[4], nil)
    local store, D = {}, 86400
    local t0 = 20000 * D
    PH.Record(store, {[1] = {price = 100, qty = 5, min = 90, minQty = 2}}, t0 + 100)
    PH.Record(store, {[1] = {price = 300, qty = 6, min = 90, minQty = 2}}, t0 + 200)
    PH.Record(store, {[1] = {price = 200, qty = 7, min = 80, minQty = 1}}, t0 + 300)
    local s = PH.Stats(store.items[1], 20000)
    eq(s.days, 1); eq(s.price, 200)                                 -- median of the day's three scans
    for d = 1, 10 do PH.Record(store, {[1] = {price = 1000 + d, qty = 1, min = 900, minQty = 1}}, t0 + d * D) end
    s = PH.Stats(store.items[1], 20010)
    eq(s.days, 11); eq(s.price, 1010); eq(s.market, 1005); eq(s.usual, 1005)   -- median of 200 and 1001..1010
    assert(s.change7 > 0 and s.change7 < 1, "7-day change is relative to the price a week earlier")
    PH.Record(store, {[2] = {price = 5, qty = 1, min = 5, minQty = 1}}, t0 + 45 * D)
    assert(store.items[1] == nil or PH.Stats(store.items[1], 20045) == nil, "data older than 30 days is dropped")
    eq(PH.Stats(nil, 1), nil)
    local e = {}
    for i = 1, 12 do PH.Record({items = {[9] = e}}, {[9] = {price = i, qty = 1, min = i, minQty = 1}}, t0) end
    eq(select(2, e.s:gsub(",", ",")) + 1 <= PH.MAX_SAMPLES, true)
end)
test("deals: flips need a margin and enough days, rare finds a deep discount; alerts fire once per crossing", function()
    local PH = GF.Domain.PriceHistory
    local store, D, t0 = {}, 86400, 20000 * 86400
    for d = 0, 9 do
        PH.Record(store, {[1] = {price = 1000, qty = 9, min = 1000, minQty = 3}, [2] = {price = 1000, qty = 9, min = 1000, minQty = 3},
            [3] = {price = 1000, qty = 9, min = 1000, minQty = 3}}, t0 + d * D)
    end
    PH.Record(store, {[1] = {price = 700, qty = 9, min = 700, minQty = 3},     -- 30% under market: flip and rare
        [2] = {price = 980, qty = 9, min = 980, minQty = 3},                   -- only 2% under: nothing
        [4] = {price = 100, qty = 1, min = 100, minQty = 1}}, t0 + 10 * D)     -- new item, no history
    local opts = {cut = 5, minProfit = 10, minMargin = 10, minDays = 3, rarePct = 25, rareDays = 4}
    local flips, rares = PH.Deals(store, 20010, opts)
    eq(#flips, 1); eq(flips[1].itemId, 1); eq(flips[1].buy, 700); eq(flips[1].profit, 950 - 700); eq(flips[1].qty, 3)
    eq(#rares, 1); eq(rares[1].itemId, 1)
    eq(#PH.Deals(store, 20010, {cut = 30, minProfit = 10, minMargin = 10, minDays = 3, rarePct = 25, rareDays = 4}), 0)   -- a high cut removes the flip
    local alerts = {[1] = {below = 750}, [2] = {above = 5000}, [3] = {below = 10}}
    local fired = PH.CheckAlerts(store, alerts)
    eq(#fired, 1); eq(fired[1].itemId, 1); eq(fired[1].kind, "below")
end)
test("scan completion stores history; market info, deals, alerts, watchlist and tooltip lines use it", function()
    local app = GF.App
    local saved = {app.identity, GF.Settings.db.priceHistory, GF.Settings.db.priceAlerts, GF.Settings.db.watchlist, GF.Settings.db.settings.minProfit}
    local D = 86400
    local ok, err = pcall(function()
        GF.Settings.db.priceHistory, GF.Settings.db.priceAlerts, GF.Settings.db.watchlist = nil, nil, nil
        GF.Settings.db.settings.minProfit = 1
        app.identity = {key = "hist", house = "horde"}
        local now = app:Now()
        for d = 6, 1, -1 do app:RecordHistory("hist", {[77] = {price = 1000, qty = 20, min = 1000, minQty = 4}}, now - d * D) end
        local messages = #mock.messages
        assert(app:SetPriceAlert(77, 800, nil))
        app:RecordHistory("hist", {[77] = {price = 700, qty = 20, min = 650, minQty = 2}}, now)
        eq(#mock.messages, messages + 1)                              -- the alert fired once
        app:RecordHistory("hist", {[77] = {price = 690, qty = 20, min = 640, minQty = 2}}, now + 1)
        eq(#mock.messages, messages + 1)                              -- and not again while the price stays under
        local info = app:GetMarketInfo(77)
        eq(info.cheapest, 640); eq(info.cheapestQty, 2); eq(info.market, 1000); assert(info.fresh)   -- one cheap day does not move the 14-day median
        local flips = app:GetDeals()
        eq(#flips, 1); eq(flips[1].itemId, 77); eq(flips[1].buy, 640)
        app.identity.house = GF.Domain.Market.HOUSE_NEUTRAL
        eq(app:AhCut(), 15)
        app.identity.house = "horde"
        app:SetWatched(77, true); assert(app:IsWatched(77)); app:SetWatched(77, false); assert(not app:IsWatched(77))
        -- the price source falls back to the history for an item the latest scan missed
        GF.Settings.db.priceSnapshot = {marketKey = "hist", observedAt = now, items = {}}
        eq((app:GetItemPrice(77)), 695)   -- the day price: median of the two scans (700, 690)
        -- tooltip lines
        local lines = {}
        local tip = {AddLine = function(_, text) lines[#lines + 1] = text end, AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " " .. b end}
        GF.UI.Tooltip.AddMarketLines(tip, 77, 5000)
        assert(table.concat(lines, "\n"):find("Market value", 1, true) or GetLocale() == "deDE", table.concat(lines, "\n"))
        assert(#lines >= 4, "market, cheapest, usual and 7-day lines expected")
        SlashCmdList.GOBLINFLIP("alert 77 above 5g")
        eq(app:PriceAlerts()[77].above, 50000)
        SlashCmdList.GOBLINFLIP("alert 77 off")
        eq(app:PriceAlerts()[77], nil)
        GF.UI.SelectPage("market"); GF.UI.MarketView.Select(77)
        eq(GF.UI.MarketView.selected, 77)
    end)
    app.identity, GF.Settings.db.priceHistory, GF.Settings.db.priceAlerts, GF.Settings.db.watchlist, GF.Settings.db.settings.minProfit = saved[1], saved[2], saved[3], saved[4], saved[5]
    for i = #mock.messages, 1, -1 do if mock.messages[i]:find("Price alert", 1, true) or mock.messages[i]:find("Preisalarm", 1, true) then table.remove(mock.messages, i) end end
    assert(ok, err)
end)
test("craft rows and shopping list use stored recipes and the price snapshot", function()
    local app = GF.App
    local savedIdentity, savedCharDB, savedSnap = app.identity, GF.CharDB, GF.Settings.db.priceSnapshot
    local savedItem = _G.C_Item
    local ok, err = pcall(function()
        app.identity = {key = "m"}
        GF.Settings.db.priceSnapshot = {marketKey = "m", observedAt = 100, items = {[20] = 100, [10] = 1000}}
        GF.CharDB = {characters = {[GF.Settings.GetCharacterKey()] = {recipes = {
            [1] = {name = "Test", outputItemId = 10, outputQty = 2, reagents = {{itemId = 20, count = 3}}},
        }}}}
        _G.C_Item = {GetItemInfo = function() return nil end}
        local rows = app:GetCraftRows()
        eq(#rows, 1); eq(rows[1].profit, 1600); eq(rows[1].route, "AH")
        local shopping = app:GetCraftShopping(1)
        eq(shopping[1].itemId, 20); eq(shopping[1].qty, 3); eq(shopping[1].cost, 300)
    end)
    app.identity, GF.CharDB, GF.Settings.db.priceSnapshot, _G.C_Item = savedIdentity, savedCharDB, savedSnap, savedItem
    assert(ok, err)
end)
test("crafting page lists stored recipes, keeps selection, and shows the shopping list", function()
    local V = GF.UI.CraftingView
    assert(V and V.frame, "crafting page missing")
    local app = GF.App
    local savedIdentity, savedCharDB, savedSnap = app.identity, GF.CharDB, GF.Settings.db.priceSnapshot
    local ok, err = pcall(function()
        GF.CharDB = {characters = {}}
        V.Refresh()
        assert(V.empty:IsShown(), "empty state missing")
        app.identity = {key = "m"}
        GF.Settings.db.priceSnapshot = {marketKey = "m", observedAt = 100, items = {[20] = 100, [10] = 1000}}
        GF.CharDB = {characters = {[GF.Settings.GetCharacterKey()] = {recipes = {
            [1] = {name = "Test", outputItemId = 10, outputQty = 2, reagents = {{itemId = 20, count = 3}}},
        }}}}
        V.Refresh()
        assert(not V.empty:IsShown())
        assert(V.rowButtons[1]:IsShown())
        assert(V.rowButtons[1].cells[1]:GetText():find("Test", 1, true), "row text missing the recipe name")
        V.rowButtons[1]:Click()
        eq(V.selectedRecipeId, 1)
        assert(V.shoppingButtons[1]:IsShown(), "shopping row missing")
        V.Refresh()
        eq(V.selectedRecipeId, 1)
    end)
    app.identity, GF.CharDB, GF.Settings.db.priceSnapshot = savedIdentity, savedCharDB, savedSnap
    assert(ok, err)
end)
test("onboarding includes a profession indexing step before the final review", function()
    local Setup = GF.UI.Onboarding
    Setup.Show()
    Setup.SaveStep(6); Setup.Render()
    assert(Setup.title:GetText():find(GF.L["Your professions"], 1, true), "profession step missing: " .. Setup.title:GetText())
    assert(Setup.counter:GetText():find("6", 1, true) and Setup.counter:GetText():find("7", 1, true))
    assert(Setup.info:GetText():find("recipes", 1, true))
    Setup.SaveStep(4); Setup.Render()
    assert(Setup.info:GetText() ~= "", "disenchant page should report the skill state")
    Setup.SaveStep(5); Setup.Render()
    assert(Setup.scanNow, "scan button missing on the scan page")
end)
test("price source order moves a source up or down and stays a list", function()
    local PS = GF.Domain.PriceSource
    local source = {"a", "b", "c"}
    local moved = PS.MoveSource(source, "b", -1)
    eq(moved[1], "b"); eq(moved[2], "a"); eq(moved[3], "c")
    eq(source[1], "a")
    eq(PS.MoveSource({"a", "b"}, "a", -1)[1], "a")
    eq(#PS.MoveSource({"a", "b"}, "b", 1), 2)
end)
test("price source rows show the current order", function()
    local rows = GF.UI.Options.priceSourceRows
    assert(rows and rows[1], "price source rows missing")
    assert(rows[1].label:GetText():find("scan", 1, true), "first row should show scan")
    rows[1].down:Click()
    eq(GF.Settings.Get("priceSources")[1], "scan")
end)
test("no swallowed startup or UI errors", function()
    for _, message in ipairs(mock.messages) do
        assert(not message:find("Error during", 1, true) and not message:find("UI:", 1, true)
            and not message:find("Scheduled action:", 1, true) and not message:find("Item resolution:", 1, true), message)
    end
end)
test("material strategy evaluates a reagent purchase without flip profit", function()
    local MS = GF.Domain.MaterialStrategy
    local result = MS.Evaluate({itemId = 20, quantity = 5, buyoutTotal = 500}, {recipeId = 1, outputItemId = 10})
    eq(result.strategy, "material")
    eq(result.recipeId, 1)
    eq(result.outputItemId, 10)
    assert(MS.Evaluate({itemId = 20, quantity = 0, buyoutTotal = 500}, {}) == nil)
    assert(MS.Evaluate({itemId = 20, quantity = 5, buyoutTotal = 0}, {}) == nil)
    assert(MS.Evaluate({itemId = 0, quantity = 5, buyoutTotal = 500}, {}) == nil)
    local PE = GF.Domain.ProfitEngine
    local opportunity = PE.EvaluateLive({itemId = 20, quantity = 5, buyoutTotal = 500, marketKey = "k", strategy = "material"}, "material", {}, 500, 5)
    eq(opportunity.strategy, "material")
    eq(opportunity.itemId, 20)
    eq(opportunity.profit, nil)
end)

test("material plan aggregates missing reagents across recipes", function()
    local MP = GF.Domain.MaterialPlan
    local ctx = {
        recipes = {
            [1] = {outputItemId = 10, outputQty = 1, name = "A", reagents = {{itemId = 20, count = 2}, {itemId = 21, count = 1}}},
            [2] = {outputItemId = 11, outputQty = 2, name = "B", reagents = {{itemId = 20, count = 1}}},
        },
        ahUnit = function(id) return ({[10] = 1000, [11] = 500, [20] = 100, [21] = 50})[id] end,
        npcSell = function() return nil end,
        npcBuy = function() return nil end,
        owned = function(id) return id == 20 and 4 or 0 end,
        ahCutPercent = 0,
    }
    ctx.index = GF.Domain.CraftEngine.BuildIndex(ctx.recipes)
    local plan = MP.BuildPlan({1, 2}, {[1] = 2, [2] = 1}, ctx)
    -- recipe 1: 2 crafts x (2x20 + 1x21) = 4x20 + 2x21; recipe 2: 1x20
    -- 4 owned of item 20, so only 1x20 + 2x21 are missing
    eq(plan.totalCost, 100 + 100)
    local missing = {}
    for _, line in ipairs(plan.shopping) do missing[line.itemId] = line.qty end
    eq(missing[20], 1); eq(missing[21], 2)
    eq(plan.totalProceeds, 2 * 1000 + 2 * 500)
    eq(plan.totalProfit, plan.totalProceeds - plan.totalCost)
    eq(#plan.rows, 2)
    eq(plan.rows[1].complete, true)
    eq(plan.rows[1].buys[21], 2); eq(plan.rows[1].buys[20], nil)
    eq(plan.rows[2].buys[20], 1)
end)

test("ledger accepts material strategy transactions", function()
    local L = GF.Domain.Ledger.New({now = function() return 100 end, idFactory = function(p) return p .. "-1" end})
    local tx, reason = L:Create({strategy = "material", marketKey = "m", characterKey = "k", itemId = 20,
        purchasedQuantity = 5, purchasedCost = 500}, 100)
    eq(reason, nil)
    eq(tx.strategy, "material")
    eq(tx.purchasedCost, 500)
    assert(L:Create({strategy = "nope", marketKey = "m", itemId = 20, purchasedQuantity = 1, purchasedCost = 1}, 100) == nil)
end)

test("mail auto-match marks the ledger as received", function()
    local savedDB = GF.CharDB
    GF.CharDB = {}
    local L = GF.Domain.Ledger.New({now = function() return 1 end, idFactory = function(p) return p .. "-x" end})
    local tx, reason = L:Create({strategy = "vendor", marketKey = "m", characterKey = "k", itemId = 7,
        itemLink = "|Hitem:7:0|h[x]|h", purchasedQuantity = 3, purchasedCost = 100}, 1)
    eq(reason, nil)
    tx.status = "confirmed"
    GF.App.ledger = L
    local saved = {_G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItemLink, _G.GetInboxItem}
    _G.GetInboxNumItems = function() return 1 end
    _G.GetInboxHeaderInfo = function() return 0, 0, "S", "s", 0, 0, 10, true, false, false, 3 end
    _G.GetInboxItemLink = function() return "|Hitem:7:0|h[x]|h" end
    _G.GetInboxItem = function() return "x", 7, 3, 3 end
    GF.Mailbox.Clear()
    local obs = GF.Mailbox.Scan()
    eq(obs.received and obs.received[1] and obs.received[1].quantity, 3)
    eq(L:Get(tx.id).receivedQuantity, 3)
    _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItemLink, _G.GetInboxItem = (table.unpack or unpack)(saved, 1, 4)
    GF.App.ledger = nil
    GF.CharDB = savedDB
end)

test("merchant vendor sale links a received purchase into the ledger", function()
    local savedDB = GF.CharDB
    GF.CharDB = {}
    local L = GF.Domain.Ledger.New({now = function() return 1 end, idFactory = function(p) return p .. "-y" end})
    local tx, reason = L:Create({strategy = "vendor", marketKey = "m", characterKey = "k", itemId = 7,
        itemLink = "|Hitem:7:0|h[x]|h", purchasedQuantity = 2, purchasedCost = 100}, 1)
    eq(reason, nil)
    tx.status = "received"
    tx.receivedQuantity = 2
    GF.App.ledger = L
    GF.Merchant.RecordVendorSale(7, 2, 50)
    local after = L:Get(tx.id)
    eq(after.disposedQuantity, 2)
    eq(after.realizedProceeds, 100)
    GF.Merchant.Clear()
    GF.App.ledger = nil
    GF.CharDB = savedDB
end)

test("companion addon detection reports presence", function()
    local saved = {_G.GetAddOnList, _G.GetNumAddOns}
    _G.GetNumAddOns = function() return 2 end
    _G.GetAddOnList = function(i) return i == 1 and "OneForAll" or "MasterCrafter" end
    local status = GF.CompanionAddons.GetStatus()
    eq(status[1].installed, true); eq(status[2].installed, true)
    eq(status[1].command, "/ofa"); eq(status[2].command, "/mcf")
    _G.GetAddOnList, _G.GetNumAddOns = (table.unpack or unpack)(saved, 1, 2)
    local lines = GF.CompanionAddons.GetHealthLines()
    assert(#lines == 2)
end)

test("build plan page renders with totals and shopping list", function()
    local savedDB = GF.CharDB
    GF.CharDB = {}
    local inv = GF.Domain.Inventory
    inv.Set(GF.CharDB, "R/A", "bags", {[20] = 4}, 1)
    GF.Domain.RecipeStore.Save(GF.CharDB, "R/A", {
        [1] = {outputItemId = 10, outputQty = 1, name = "A", reagents = {{itemId = 20, count = 2}}},
    }, 1)
    GF.UI.SelectPage("plan")
    eq(GF.UI.page, "plan")
    local plan = GF.App:GetBuildPlan(2)
    eq(plan.recipes, 1)
    eq(plan.totalCost, 0)  -- 4 owned, 2 crafts x 2 reagents = 4 needed
    local shopping = plan.shopping
    assert(#shopping == 0, "no shopping needed when all owned")
    local t = GF.UI.PlanView
    assert(t.frame, "plan frame missing")
    assert(t.summaryText, "summary text missing")
    assert(t.rowButtons[1], "row buttons missing")
    assert(t.shoppingButtons[1], "shopping buttons missing")
    GF.UI.SelectPage("crafting")
    GF.CharDB = savedDB
end)

test("material purchase request is guarded like other purchases", function()
    local savedDB = GF.CharDB
    GF.CharDB = {}
    local identity = GF.App.identity
    GF.App.identity = nil
    local ok, reason = GF.App:RequestMaterialPurchase({itemId = 20, quantity = 2, buyoutTotal = 200})
    assert(ok == false)
    eq(reason, "market_unknown")
    GF.App.identity = identity
    GF.CharDB = savedDB
end)

test("OpenRecipe opens the recipe pre-selected, with a profession fallback", function()
    local saved = _G.C_TradeSkillUI
    local opened = {}
    _G.C_TradeSkillUI = {OpenRecipe = function(id) opened[#opened + 1] = id end}
    local ok, reason = GF.App:OpenRecipe(42)
    eq(ok, true); eq(opened[1], 42)
    _G.C_TradeSkillUI = {GetTradeSkillLineForRecipe = function() return 3, "Alch", 1 end,
        OpenTradeSkill = function(id) opened[#opened + 1] = id end}
    local ok2 = GF.App:OpenRecipe(42)
    eq(ok2, true); eq(opened[#opened], 3)
    _G.C_TradeSkillUI = saved
end)

test("SearchInAH pre-fills the search box and starts the search", function()
    local saved = _G.AuctionHouseFrame
    local texts, started = {}, 0
    _G.AuctionHouseFrame = {
        SearchBar = {
            SearchBox = {SetText = function(_, text) texts[#texts + 1] = text end},
            StartSearch = function() started = started + 1 end,
        }
    }
    local ok = GF.App:SearchInAH("Test Potion")
    eq(ok, true)
    eq(texts[1], "Test Potion")
    eq(started, 1)
    _G.AuctionHouseFrame = saved
end)

test("build and sell links on the plan page", function()
    local savedDB, savedTS = GF.CharDB, _G.C_TradeSkillUI
    GF.CharDB = {}
    local charKey = GF.Settings.GetCharacterKey()
    local inv = GF.Domain.Inventory
    inv.Set(GF.CharDB, charKey, "bags", {[20] = 4}, 1)
    GF.Domain.RecipeStore.Save(GF.CharDB, charKey, {
        [1] = {name = "A", outputItemId = 10, outputQty = 1, reagents = {{itemId = 20, count = 2}}},
    }, 1)
    local opened = {}
    _G.C_TradeSkillUI = {OpenRecipe = function(id) opened[#opened + 1] = id end}
    local texts, started = {}, 0
    local savedAH = _G.AuctionHouseFrame
    _G.AuctionHouseFrame = {
        SearchBar = {
            SearchBox = {SetText = function(_, text) texts[#texts + 1] = text end},
            StartSearch = function() started = started + 1 end,
        }
    }
    GF.UI.SelectPage("plan")
    local plan = GF.App:GetBuildPlan(1)
    eq(#plan.rows, 1)
    local button = GF.UI.PlanView.rowButtons[1]
    assert(button and button.recipeId == 1, "first row must be the recipe")
    button:Click()
    eq(opened[1], 1)
    button.ahButton:Click()
    eq(texts[1], "A")
    eq(started, 1)
    _G.C_TradeSkillUI = savedTS
    _G.AuctionHouseFrame = savedAH
    GF.CharDB = savedDB
end)

test("dashboard renders bought vs sold vs margin", function()
    local savedDB, savedLedger = GF.CharDB, GF.App.ledger
    GF.CharDB = {}
    local key = GF.Settings.GetCharacterKey()
    GF.Domain.Wealth.Record(GF.CharDB, key, {gold = 12345, items = 100}, GF.App:Now())
    local L = GF.Domain.Ledger.New({now = function() return 1 end, idFactory = function(p) return p .. "-d" end})
    local tx = L:Create({strategy = "vendor", marketKey = "m", characterKey = key, itemId = 10,
        itemName = "Test Item", purchasedQuantity = 2, purchasedCost = 500}, 1)
    tx.status = "received"
    tx.receivedQuantity = 2
    L:AddProceeds(tx.id, 700, 2, "sale1", 1)
    GF.App.ledger = L
    GF.UI.SelectPage("dashboard")
    eq(GF.UI.page, "dashboard")
    local dash = GF.UI.Dashboard
    assert(dash.frame, "dashboard frame missing")
    local m = GF.App:GetLedgerMetrics()
    eq(m.transactions, 1)
    eq(m.realizedProceeds, 700)
    eq(m.realizedCost, 500)
    eq(m.realizedProfit, 200)
    local t = dash.Format({
        wealth = "1g", today = 47, metrics = m,
        flow = {income = 50000, spend = 1000, net = 40000, topSource = {category = "vendor", amount = 50000}, topSpend = {category = "repairs", amount = 1000}},
    })
    local strip = function(s) return (s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    eq(strip(t.margin), "+2s")
    eq(strip(t.net), "+4g")
    eq(strip(t.bought), "5s")
    eq(strip(t.sold), "7s")
    eq(dash.wealthTile.value:GetText(), "1g 24s 45c")
    GF.App.ledger = savedLedger
    GF.CharDB = savedDB
end)

print(string.format("%d tests passed (%s)", count, GetLocale()))
