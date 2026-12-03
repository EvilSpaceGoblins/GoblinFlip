-- First-run setup: seven short pages. Every page says what it is for and, where possible,
-- what GoblinFlip detected. Nothing here scans or buys; scanning needs the auction house.

local _, GF = ...
local Setup, W = {VERSION = 2}, GF.UI.Widgets
GF.UI.Onboarding = Setup

local GOLD, GREEN, GREY, RED = "|cfff5c252", "|cff55ee55", "|cffa08c70", "|cffee5555"

local pages = {
    {"Welcome to GoblinFlip",
        "GoblinFlip finds auctions you can resell for a profit, works out what your crafts earn, and tracks your gold across all your characters.\n\nIt never buys anything without your click. This takes about a minute, and you can open it again any time with /gf setup."},
    {"Where do prices come from?",
        "GoblinFlip needs auction data, and the auction house only gives it out while it is open.\n\n• Auctionator: you press its Get All button, GoblinFlip reads the result.\n• Native: GoblinFlip scans by itself with its own Scan button.\n\nNot sure? Pick Native."},
    {"Set your limits",
        "These protect your gold. Type amounts like 1g 20s. A limit of 0 means no limit.\n\nMinimum profit and ROI (profit as a percent of the price) also apply to the live price you see before buying."},
    {"Disenchanting (DE)",
        "Disenchanting is what Enchanters do to green and better gear: it breaks it into dusts, essences and shards. You can buy gear cheaply, disenchant it and sell the materials.\n\nThe result is random, so GoblinFlip can only estimate it.\n\n• Vendor only: list only items that sell to a vendor for more than they cost. Exact numbers, no guessing.\n• Also show DE estimates: additionally list gear worth disenchanting. Needs Enchanting on this character."},
    {"Your first scan",
        "Scanning needs the auction house, so it happens later, not now.\n\nOpen the auction house and press the GoblinFlip scan button (top right of the AH window, or inside the GoblinFlip tab). With Auctionator, click its Get All first.\n\nNothing runs on its own. An empty result just means nothing was profitable."},
    {"Your professions",
        "Nothing to set up. Whenever you open a profession window, GoblinFlip saves its recipes for that character by itself.\n\nOpen each profession once. After that, the Crafting tab shows what your characters can make and what it earns, using the items in all your characters' bags, banks and mail."},
    {"Ready",
        "Before buying: select an auction, check the live price, then press Review purchase and Confirm purchase.\n\nIf a purchase cannot be confirmed, check in the game and resolve it in the Ledger. Setup itself never buys anything."},
}

function Setup.State() return GF.Settings.db.onboarding end
function Setup.SaveStep(step)
    Setup.State().step = GF.Util.Clamp(step, 1, #pages)
    GF.App:Save()
end

--- Lines of detected facts for one step, as plain text.
function Setup.Info(step)
    if step == 1 then
        local b = GF.Compat.GetBuildInfo()
        return string.format("%sClient%s %s (%s)   %sGoblinFlip%s %s", GREY, "|r", tostring(b.version), tostring(b.build),
            GREY, "|r", GF.version)
    elseif step == 2 then
        GF.App:CheckDependencies()
        local lines = {}
        for _, h in ipairs(GF.App.health) do
            local ok = h.state == "ready"
            lines[#lines + 1] = string.format("%s%s|r  %s", ok and GREEN or GREY, ok and "ready" or h.state, h.name)
        end
        return table.concat(lines, "\n")
    elseif step == 4 then
        local skill = GF.DisenchantBuddy.GetSkillStatus(true)
        if skill.verified then
            return string.format("%sEnchanting found on this character|r %s(%s)|r", GREEN, GREY, tostring(skill.evidence))
        end
        return string.format("%sNo Enchanting found on this character.|r Estimates will be hidden until you have it, or until you turn on \"Assume I can disenchant\" in Settings.", RED)
    elseif step == 5 then
        if GF.App:IsAuctionHouseOpen() then return GREEN .. "The auction house is open. You can scan now." .. "|r" end
        return GREY .. "The auction house is closed." .. "|r"
    elseif step == 6 then
        local key = GF.Settings.GetCharacterKey()
        local entry = GF.CharDB and GF.CharDB.characters and GF.CharDB.characters[key]
        local count, chars = 0, 0
        for _ in pairs(entry and entry.recipes or {}) do count = count + 1 end
        for _, e in pairs(GF.CharDB and GF.CharDB.characters or {}) do
            if e.recipes and next(e.recipes) then chars = chars + 1 end
        end
        return string.format("This character: %s%d recipes saved|r   Characters with recipes: %s%d|r",
            count > 0 and GREEN or GREY, count, chars > 0 and GREEN or GREY, chars)
    end
    return ""
end

function Setup.Render()
    local step = Setup.State().step
    Setup.title:SetText(GF.L[pages[step][1]])
    Setup.counter:SetText(string.format(GF.L["Step %d of %d"], step, #pages))
    Setup.body:SetText(GF.L[pages[step][2]])
    Setup.info:SetText(Setup.Info(step))
    for i, dot in ipairs(Setup.dots) do
        local c = i < step and {0.9, 0.7, 0.2} or (i == step and {1, 0.9, 0.5} or {0.3, 0.3, 0.3})
        dot:SetColorTexture(c[1], c[2], c[3], 1)
    end
    Setup.back:SetEnabled(step > 1)
    Setup.next:SetText(GF.L[step == #pages and "Finish" or "Next"])
    for id, group in pairs(Setup.groups) do for _, w in ipairs(group) do w:SetShown(id == step) end end
    if step == 2 then
        local report = GF.Compat.GetReport()
        Setup.auctionator:SetEnabled(report.canScanAuctionator)
        Setup.native:SetEnabled(report.canScanNative)
    elseif step == 3 then
        for key, box in pairs(Setup.money) do box:SetText(GF.Util.FormatMoney(GF.Settings.Get(key))) end
        Setup.roi:SetText(tostring(GF.Settings.Get("minRoi")))
    elseif step == 5 then
        Setup.scanNow:SetEnabled(GF.App:IsAuctionHouseOpen())
    end
end

function Setup.Create()
    if Setup.frame then return end
    local f = CreateFrame("Frame", "GoblinFlipSetup", UIParent)
    Setup.frame = f
    f:EnableMouse(true)
    GF.UI.Theme.Fill(f, GF.UI.Theme.c.bg)
    GF.UI.Theme.Border(f, GF.UI.Theme.c.border)
    local innerFrame = CreateFrame("Frame", nil, f)
    innerFrame:SetPoint("TOPLEFT", 3, -3)
    innerFrame:SetPoint("BOTTOMRIGHT", -3, 3)
    GF.UI.Theme.Border(innerFrame, GF.UI.Theme.c.borderSoft)
    f.TitleText = W.CreateFontString(f, "", "GameFontNormal")
    f.TitleText:Hide()
    f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.CloseButton:SetPoint("TOPRIGHT", -6, -6)
    f:SetSize(680, 560)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetScale(math.min(1, (UIParent:GetHeight() - 30) / 560))
    if f.TitleText then f.TitleText:SetText(GF.L["GoblinFlip setup"]) end

    Setup.title = W.CreateFontString(f, "", "GameFontNormalHuge")
    Setup.title:SetPoint("TOPLEFT", 28, -40)
    Setup.counter = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Setup.counter:SetPoint("TOPRIGHT", -28, -46)
    local accent = f:CreateTexture(nil, "ARTWORK")
    accent:SetColorTexture(0.96, 0.76, 0.32, 0.9)
    accent:SetHeight(2)
    accent:SetPoint("TOPLEFT", 24, -72)
    accent:SetPoint("TOPRIGHT", -24, -72)

    local card = f:CreateTexture(nil, "BACKGROUND")
    card:SetColorTexture(0.095, 0.072, 0.052, 0.95)
    card:SetPoint("TOPLEFT", 24, -82)
    card:SetPoint("BOTTOMRIGHT", -24, 100)
    Setup.body = W.CreateFontString(f, "", "GameFontHighlight")
    Setup.body:SetPoint("TOPLEFT", 38, -96)
    Setup.body:SetWidth(604)
    Setup.body:SetJustifyH("LEFT")
    Setup.body:SetJustifyV("TOP")
    Setup.info = W.CreateFontString(f, "", "GameFontNormal")
    Setup.info:SetPoint("BOTTOMLEFT", 38, 232)
    Setup.info:SetWidth(604)
    Setup.info:SetJustifyH("LEFT")

    Setup.dots = {}
    for i = 1, #pages do
        local dot = f:CreateTexture(nil, "ARTWORK")
        dot:SetSize(10, 10)
        dot:SetPoint("BOTTOM", (i - (#pages + 1) / 2) * 18, 72)
        Setup.dots[i] = dot
    end

    Setup.groups, Setup.money = {}, {}
    local function button(step, text, x, y, fn)
        local b = W.CreateButton(f, GF.L[text], 210, 30)
        b:SetPoint("BOTTOMLEFT", x, y)
        b:SetScript("OnClick", fn)
        Setup.groups[step] = Setup.groups[step] or {}
        table.insert(Setup.groups[step], b)
        return b
    end
    local function stepOn(step) Setup.SaveStep(step); Setup.Render() end

    Setup.auctionator = button(2, "Use Auctionator", 38, 150, function() GF.UI.SetSetting("scanProvider", "auctionator"); stepOn(3) end)
    Setup.native = button(2, "Use Native", 262, 150, function() GF.UI.SetSetting("scanProvider", "native"); stepOn(3) end)

    Setup.groups[3] = {}
    local labels = {sessionBudget = "Session budget", maxBuyout = "Per purchase limit", minProfit = "Minimum profit"}
    for i, key in ipairs({"sessionBudget", "maxBuyout", "minProfit"}) do
        local label = W.CreateFontString(f, GF.L[labels[key]], "GameFontNormal")
        label:SetPoint("BOTTOMLEFT", 38, 330 - i * 42)
        local box = W.CreateEditBox(f, 220, 26, 40)
        box:SetPoint("LEFT", label, "LEFT", 220, 0)
        Setup.money[key] = box
        table.insert(Setup.groups[3], label); table.insert(Setup.groups[3], box)
    end
    local roiLabel = W.CreateFontString(f, GF.L["Minimum ROI %"], "GameFontNormal")
    roiLabel:SetPoint("BOTTOMLEFT", 38, 330 - 4 * 42)
    Setup.roi = W.CreateEditBox(f, 220, 26, 12)
    Setup.roi:SetPoint("LEFT", roiLabel, "LEFT", 220, 0)
    table.insert(Setup.groups[3], roiLabel); table.insert(Setup.groups[3], Setup.roi)

    button(4, "Vendor only", 38, 150, function() GF.UI.SetSetting("disenchantEnabled", false); stepOn(5) end)
    button(4, "Also show DE estimates", 262, 150, function() GF.UI.SetSetting("disenchantEnabled", true); stepOn(5) end)

    Setup.scanNow = button(5, "Scan now", 38, 150, function()
        GF.UI.Action(GF.App.RequestScan, GF.App)
        Setup.Render()
    end)

    button(7, "Open GoblinFlip", 38, 150, function() GF.UI.Open("dashboard") end)

    Setup.back = W.CreateButton(f, GF.L["Back"], 100, 28)
    Setup.back:SetPoint("BOTTOMLEFT", 28, 24)
    Setup.back:SetScript("OnClick", function() stepOn(Setup.State().step - 1) end)
    Setup.next = W.CreateButton(f, GF.L["Next"], 100, 28)
    Setup.next:SetPoint("BOTTOMRIGHT", -28, 24)
    Setup.next:SetScript("OnClick", function()
        local step = Setup.State().step
        if step == 3 then
            local values = {}
            for key, box in pairs(Setup.money) do
                local value, reason = GF.Util.ParseMoney(box:GetText())
                if not value then GF.Util.Print(reason); return end
                values[key] = value
            end
            local roi = tonumber(Setup.roi:GetText())
            if not GF.Util.IsFiniteNumber(roi) or roi < 0 or roi > 1000000 then GF.Util.Print("Invalid ROI."); return end
            for key, value in pairs(values) do GF.UI.SetSetting(key, value) end
            GF.UI.SetSetting("minRoi", roi)
        end
        if step == #pages then
            Setup.State().version = Setup.VERSION
            Setup.State().completed = true
            Setup.State().skipped = false
            GF.App:Save(); f:Hide(); GF.UI.Open("dashboard")
        else stepOn(step + 1) end
    end)
    local skip = W.CreateButton(f, GF.L["Skip for now"], 130, 28)
    skip:SetPoint("BOTTOM", 0, 24)
    skip:SetScript("OnClick", function() Setup.State().skipped = true; GF.App:Save(); f:Hide() end)
    f.CloseButton:SetScript("OnClick", function() Setup.State().skipped = true; GF.App:Save(); f:Hide() end)
    f:Hide()
end

function Setup.Show()
    if GF.Settings.readOnly then GF.Util.Print("Setup disabled for newer saved data."); return end
    Setup.Create(); Setup.Render(); Setup.frame:Show()
end

function Setup.MaybeShow()
    local state = Setup.State()
    if not state.skipped and (not state.completed or state.version ~= Setup.VERSION) then Setup.Show() end
end
