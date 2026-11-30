-- Farm page: start and stop sessions, see the live valuation of the loot, compare farms.

local _, GF = ...

local View, W = {maxLoot = 10, maxRank = 8, maxRecent = 8}, GF.UI.Widgets
GF.UI.FarmView = View

local function money(copper) return GF.Util.FormatMoney(copper) end
local function hours(seconds) return string.format("%.1f h", seconds / 3600) end

local function itemName(itemId)
    local ok, name = pcall(function() return select(1, GetItemInfo(itemId)) end)
    return (ok and type(name) == "string") and name or ("#" .. tostring(itemId))
end

--- Text blocks for the page from plain data; separate so tests need no client.
function View.Format(status, history)
    local t = {loot = {}, rank = {}, recent = {}}
    if status then
        local v = status.value
        t.summary = string.format("%s  %s   |   %s %s / h   |   %s %s / h   |   %s %s",
            status.session.name, GF.UI.FarmHUD.Format(status)[1]:match("%S+$"),
            GF.L["Gold"], money(status.goldPerHour), GF.L["Total value"], money(status.perHour),
            GF.L["Sell raw"], money(v.rawTotal))
        for i, r in ipairs(v.rows) do
            if i > View.maxLoot then break end
            local use = r.use == "craft" and (GF.L["craft"] .. " " .. (r.recipeName or ""))
                or (r.use == "sell" and GF.L["sell"] or GF.L["no price"])
            t.loot[i] = string.format("%s x%d   %s   %s", itemName(r.itemId), r.qty, use,
                r.bestValue and money(r.bestValue) or "-")
        end
        if #t.loot == 0 then t.loot[1] = GF.UI.Theme.Paint("muted", GF.L["No loot yet."]) end
    else
        t.summary = GF.L["No farm session is running."]
        t.loot[1] = GF.UI.Theme.Paint("muted", GF.L["Start a farm session to see its loot here."])
    end
    for i, g in ipairs(history.ranking) do
        if i > View.maxRank then break end
        t.rank[i] = string.format("%d. %s   %s / h   (%d x, %s)", i, g.name, money(g.perHour), g.runs, hours(g.seconds))
    end
    if #t.rank == 0 then t.rank[1] = GF.UI.Theme.Paint("muted", GF.L["Finish a session to rank your farms."]) end
    if #history.recent == 0 then t.recent[1] = GF.UI.Theme.Paint("muted", GF.L["No sessions saved yet."]) end
    for i, s in ipairs(history.recent) do
        t.recent[i] = string.format("%s   %s   %s", s.name, hours(s.result.seconds), money(s.result.total))
    end
    return t
end

local function lines(parent, count, y)
    local out = {}
    for i = 1, count do
        local fs = W.CreateFontString(parent, "", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 8, y - (i - 1) * 16)
        fs:SetPoint("TOPRIGHT", -8, y - (i - 1) * 16)
        fs:SetJustifyH("LEFT")
        out[i] = fs
    end
    return out
end

local panel = GF.UI.Theme.Card

function View.Refresh()
    if not View.frame then return end
    local status = GF.App:GetFarmStatus()
    local t = View.Format(status, GF.App:GetFarmHistory())
    View.summary:SetText(t.summary)
    View.start:SetEnabled(status == nil)
    View.stop:SetEnabled(status ~= nil)
    for i, fs in ipairs(View.lootLines) do fs:SetText(t.loot[i] or "") end
    for i, fs in ipairs(View.rankLines) do fs:SetText(t.rank[i] or "") end
    for i, fs in ipairs(View.recentLines) do fs:SetText(t.recent[i] or "") end
end

function View.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    View.frame = f
    local label = W.CreateFontString(f, GF.L["Farm name"], "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 8, -10)
    View.name = W.CreateEditBox(f, 200, 22, 40)
    View.name:SetPoint("TOPLEFT", 90, -6)
    View.name:SetText("Farm")
    View.start = W.CreateButton(f, GF.L["Start farming"], 130, 24)
    View.start:SetPoint("LEFT", View.name, "RIGHT", 12, 0)
    View.start:SetScript("OnClick", function()
        local ok = GF.UI.Action(GF.App.FarmStart, GF.App, View.name:GetText())
        if ok then GF.UI.FarmHUD.Show() end
        View.Refresh()
    end)
    View.stop = W.CreateButton(f, GF.L["Stop and save"], 130, 24)
    View.stop:SetPoint("LEFT", View.start, "RIGHT", 8, 0)
    View.stop:SetScript("OnClick", function() GF.UI.Action(GF.App.FarmStop, GF.App); View.Refresh() end)
    local hud = W.CreateButton(f, GF.L["Show HUD"], 110, 24)
    hud:SetPoint("LEFT", View.stop, "RIGHT", 8, 0)
    hud:SetScript("OnClick", function() GF.UI.FarmHUD.Toggle() end)

    View.summary = W.CreateFontString(f, "", "GameFontHighlight")
    View.summary:SetPoint("TOPLEFT", 8, -40)
    View.summary:SetPoint("TOPRIGHT", -8, -40)
    View.summary:SetJustifyH("LEFT")

    local loot = panel(f, 5, -64, 1040, 200, GF.L["Loot and best use"])
    View.lootLines = lines(loot, View.maxLoot, -26)
    local rank = panel(f, 5, -274, 515, 160, GF.L["Best farms per hour"])
    View.rankLines = lines(rank, View.maxRank, -26)
    local recent = panel(f, 530, -274, 515, 160, GF.L["Recent sessions"])
    View.recentLines = lines(recent, View.maxRecent, -26)
    View.Refresh()
    return f
end
