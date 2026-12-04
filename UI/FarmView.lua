-- Farm page: start and stop sessions on top, a list of sessions or farms on the left, the numbers
-- and loot of the selected one on the right. All numbers come from App:GetFarmStatus / GetFarmHistory.

local _, GF = ...

local View, W = {maxRows = 40, maxLoot = 12, mode = "sessions"}, GF.UI.Widgets
GF.UI.FarmView = View
local Theme = GF.UI.Theme

local LIST_W, ROW_H = 420, 42

local function money(copper) return GF.Util.FormatMoney(copper or 0) end
local function hours(seconds) return string.format("%.1f h", seconds / 3600) end

local function itemName(itemId)
    local ok, name = pcall(function() return select(1, GetItemInfo(itemId)) end)
    return (ok and type(name) == "string") and name or ("#" .. tostring(itemId))
end

local function itemIcon(itemId)
    local api = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    if type(api) ~= "function" then return nil end
    local ok, icon = pcall(api, itemId)
    return ok and icon or nil
end

local function clock(seconds)
    seconds = math.floor(seconds)
    return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

local function useText(r)
    if r.use == "craft" then return GF.L["craft"] .. " " .. (r.recipeName or "") end
    if r.use == "sell" then return GF.L["sell"] end
    return GF.L["no price"]
end

--- Text for the page from plain data; separate so tests need no client.
--- Returns {summary, rows = {{title, sub, right, key}}, detail = {title, sub, numbers, loot}}.
function View.Format(status, history, mode, selection)
    local t = {rows = {}, loot = {}}
    if status then
        t.summary = string.format("%s  %s   |   %s %s / h   |   %s %s / h", status.session.name, clock(status.seconds),
            GF.L["Gold"], money(status.goldPerHour), GF.L["Total value"], money(status.perHour))
    else
        t.summary = GF.L["No farm session is running."]
    end
    if mode == "ranking" then
        for i, g in ipairs(history.ranking) do
            t.rows[#t.rows + 1] = {title = string.format("%d. %s", i, g.name), sub = string.format("%d x   %s", g.runs, hours(g.seconds)),
                right = money(g.perHour) .. " / h", key = {type = "farm", name = g.name}}
        end
    else
        if status then
            t.rows[#t.rows + 1] = {title = status.session.name .. "  " .. Theme.Paint("good", GF.L["running"]), sub = clock(status.seconds),
                right = money(status.value.total), key = {type = "current"}}
        end
        for i, s in ipairs(history.recent) do
            local r = s.result
            t.rows[#t.rows + 1] = {title = s.name, sub = string.format("%s   %s", hours(r.seconds), _G.date and date("%m-%d %H:%M", math.floor(s.startedAt or 0)) or ""),
                right = money(r.total), key = {type = "session", index = i}}
        end
    end

    local d = {numbers = {}, loot = {}}
    t.detail = d
    local sel = selection
    if sel and sel.type == "current" and status then
        local v = status.value
        d.title, d.sub = status.session.name, GF.L["running"] .. "  " .. clock(status.seconds)
        d.numbers = {{GF.L["Gold"], money(v.gold)}, {GF.L["Sell raw"], money(v.rawTotal)}, {GF.L["Best use"], money(v.bestTotal)},
            {GF.L["Total value"], money(v.total)}, {GF.L["Per hour"], money(status.perHour)}, {GF.L["Duration"], clock(status.seconds)}}
        for i, r in ipairs(v.rows) do
            if i > View.maxLoot then break end
            d.loot[i] = {itemId = r.itemId, left = string.format("%s x%d", itemName(r.itemId), r.qty), right = useText(r) .. "  " .. money(r.bestValue)}
        end
    elseif sel and sel.type == "session" and history.recent[sel.index] then
        local s = history.recent[sel.index]
        local r = s.result
        d.title, d.sub = s.name, string.format("%s   %s", hours(r.seconds), _G.date and date("%Y-%m-%d %H:%M", math.floor(s.startedAt or 0)) or "")
        d.numbers = {{GF.L["Gold"], money(r.gold)}, {GF.L["Sell raw"], money(r.rawTotal)}, {GF.L["Best use"], money(r.bestTotal)},
            {GF.L["Total value"], money(r.total)}, {GF.L["Per hour"], money(r.perHour)}, {GF.L["Duration"], clock(r.seconds)}}
        for i, l in ipairs(s.loot or {}) do
            if i > View.maxLoot then break end
            d.loot[i] = {itemId = l.itemId, left = string.format("%s x%d", itemName(l.itemId), l.qty), right = useText(l) .. "  " .. money(l.bestValue)}
        end
    elseif sel and sel.type == "farm" then
        for _, g in ipairs(history.ranking) do
            if g.name == sel.name then
                d.title, d.sub = g.name, string.format("%d x   %s", g.runs, hours(g.seconds))
                d.numbers = {{GF.L["Per hour"], money(g.perHour)}, {GF.L["Total value"], money(g.total)}, {GF.L["Runs"], tostring(g.runs)},
                    {GF.L["Duration"], hours(g.seconds)}}
            end
        end
        for _, s in ipairs(history.recent) do
            if s.name == sel.name and #d.loot < View.maxLoot then
                d.loot[#d.loot + 1] = {left = _G.date and date("%m-%d %H:%M", math.floor(s.startedAt or 0)) or "", right = money(s.result.total) .. "  (" .. money(s.result.perHour) .. " / h)"}
            end
        end
    else
        d.title, d.sub = GF.L["Select a session"], ""
    end
    return t
end

function View.Select(key)
    View.selection = key
    View.Refresh()
end

function View.Refresh()
    if not View.frame then return end
    local status = GF.App:GetFarmStatus()
    local history = GF.App:GetFarmHistory()
    local t = View.Format(status, history, View.mode, View.selection)
    View.summary:SetText(t.summary)
    View.start:SetEnabled(status == nil)
    View.stop:SetEnabled(status ~= nil)
    for _, chip in ipairs(View.chips) do Theme.SetActive(chip, chip.mode == View.mode) end

    -- keep a valid selection: the running session, else the newest entry
    local function same(a, b)
        if not a or not b or a.type ~= b.type then return false end
        return a.index == b.index and a.name == b.name
    end
    local found = false
    for _, r in ipairs(t.rows) do if same(r.key, View.selection) then found = true end end
    if not found then
        View.selection = t.rows[1] and t.rows[1].key or nil
        t = View.Format(status, history, View.mode, View.selection)
    end

    View.empty:SetShown(#t.rows == 0)
    View.empty:SetText(View.mode == "ranking" and GF.L["Finish a session to rank your farms."] or GF.L["No sessions saved yet."])
    for i, button in ipairs(View.rowButtons) do
        local r = t.rows[i]
        if r then
            button.key = r.key
            button.cells[1]:SetText(r.title)
            button.cells[2]:SetText(r.sub)
            button.cells[3]:SetText(r.right)
            button.selectedTex:SetShown(same(r.key, View.selection))
            button:Show()
        else
            button:Hide()
        end
    end

    local d = t.detail
    View.detail.title:SetText(d.title or "")
    View.detail.sub:SetText(d.sub or "")
    for i, pair in ipairs(View.detail.numbers) do
        pair.label:SetText(d.numbers[i] and d.numbers[i][1] or "")
        pair.value:SetText(d.numbers[i] and d.numbers[i][2] or "")
    end
    View.detail.lootEmpty:SetShown(#d.loot == 0)
    View.detail.lootEmpty:SetText(status and View.selection and View.selection.type == "current" and GF.L["No loot yet."] or "")
    for i, line in ipairs(View.detail.lootRows) do
        local l = d.loot[i]
        if l then
            line.left:SetText(l.left)
            line.right:SetText(l.right)
            local icon = l.itemId and itemIcon(l.itemId)
            if icon then line.icon:SetTexture(icon) end
            line.icon:SetShown(icon ~= nil)
            line:Show()
        else
            line:Hide()
        end
    end
end

function View.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    View.frame = f
    View.chips = {}

    -- controls
    local bar = Theme.Panel(CreateFrame("Frame", nil, f))
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(64)
    local label = W.CreateFontString(bar, GF.L["Farm name"], "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 12, -15)
    View.name = W.CreateEditBox(bar, 180, 22, 40)
    View.name:SetPoint("TOPLEFT", 90, -10)
    View.name:SetText("Farm")
    View.start = W.CreateButton(bar, GF.L["Start farming"], 120, 26)
    View.start:SetPoint("LEFT", View.name, "RIGHT", 12, 0)
    View.start:SetScript("OnClick", function()
        local ok = GF.UI.Action(GF.App.FarmStart, GF.App, View.name:GetText())
        if ok then GF.UI.FarmHUD.Show() end
        View.Refresh()
    end)
    View.stop = W.CreateButton(bar, GF.L["Stop and save"], 165, 26)
    View.stop:SetPoint("LEFT", View.start, "RIGHT", 6, 0)
    View.stop:SetScript("OnClick", function() GF.UI.Action(GF.App.FarmStop, GF.App); View.Refresh() end)
    local hud = W.CreateButton(bar, GF.L["Show HUD"], 100, 26)
    hud:SetPoint("LEFT", View.stop, "RIGHT", 6, 0)
    hud:SetScript("OnClick", function() GF.UI.FarmHUD.Toggle() end)
    View.summary = W.CreateFontString(bar, "", "GameFontHighlight")
    View.summary:SetPoint("TOPLEFT", 12, -42)
    View.summary:SetPoint("TOPRIGHT", -14, -42)
    View.summary:SetWordWrap(false)
    View.summary:SetJustifyH("LEFT")

    -- left list
    local list = Theme.Panel(CreateFrame("Frame", nil, f))
    list:SetPoint("TOPLEFT", 0, -72)
    list:SetSize(LIST_W, 514)
    local modes = {{"sessions", GF.L["Sessions"]}, {"ranking", GF.L["Ranking"]}}
    for i, m in ipairs(modes) do
        local chip = Theme.Chip(list, m[2], 120, 24)
        chip.mode = m[1]
        chip:SetPoint("TOPLEFT", 8 + (i - 1) * 126, -6)
        chip:SetScript("OnClick", function() View.mode = m[1]; View.selection = nil; View.Refresh() end)
        View.chips[i] = chip
    end
    View.empty = W.CreateFontString(list, "", "GameFontNormal")
    View.empty:SetPoint("TOPLEFT", 14, -50)
    View.empty:SetWidth(LIST_W - 28)
    View.empty:SetJustifyH("LEFT")
    local scroll, content = W.CreateScrollFrame(list)
    scroll:SetPoint("TOPLEFT", 4, -36)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    content:SetWidth(LIST_W - 34)
    content:SetHeight(View.maxRows * ROW_H)
    View.rowButtons = {}
    for i = 1, View.maxRows do
        local b = W.CreateRow(content, LIST_W - 34, ROW_H - 2)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        b.selectedTex = b:CreateTexture(nil, "BACKGROUND")
        b.selectedTex:SetAllPoints()
        b.selectedTex:SetColorTexture(Theme.c.accentDim[1], Theme.c.accentDim[2], Theme.c.accentDim[3], 0.3)
        b.selectedTex:Hide()
        local title = W.CreateFontString(b, "", "GameFontHighlight")
        title:SetPoint("TOPLEFT", 14, -6)
        title:SetWidth(220)
        title:SetJustifyH("LEFT")
        local sub = W.CreateFontString(b, "", "GameFontHighlightSmall")
        sub:SetPoint("TOPLEFT", 14, -22)
        sub:SetWidth(220)
        sub:SetJustifyH("LEFT")
        sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local right = W.CreateFontString(b, "", "GameFontNormal")
        right:SetPoint("RIGHT", -12, 0)
        right:SetJustifyH("RIGHT")
        b.cells = {title, sub, right}
        b:SetScript("OnClick", function(self) View.Select(self.key) end)
        b:Hide()
        View.rowButtons[i] = b
    end

    -- right detail
    local pane = Theme.Panel(CreateFrame("Frame", nil, f))
    pane:SetPoint("TOPLEFT", LIST_W + 10, -72)
    pane:SetPoint("BOTTOMRIGHT")
    local d = {numbers = {}, lootRows = {}}
    View.detail = d
    d.title = W.CreateFontString(pane, "", "GameFontNormalHuge")
    d.title:SetPoint("TOPLEFT", 16, -14)
    d.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    d.sub = W.CreateFontString(pane, "", "GameFontHighlightSmall")
    d.sub:SetPoint("TOPLEFT", 16, -44)
    d.sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    local numbers = Theme.Card(pane, 12, -66, 604, 100, GF.L["Numbers"])
    for i = 1, 6 do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local label = W.CreateFontString(numbers, "", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 12 + col * 198, -28 - row * 34)
        label:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local value = W.CreateFontString(numbers, "", "GameFontHighlight")
        value:SetPoint("TOPLEFT", 12 + col * 198, -42 - row * 34)
        d.numbers[i] = {label = label, value = value}
    end
    local loot = Theme.Card(pane, 12, -172, 604, 340, GF.L["Loot and best use"])
    d.lootEmpty = W.CreateFontString(loot, "", "GameFontHighlightSmall")
    d.lootEmpty:SetPoint("TOPLEFT", 12, -34)
    for i = 1, View.maxLoot do
        local line = CreateFrame("Frame", nil, loot)
        line:SetSize(580, 24)
        line:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 26)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(20, 20)
        line.icon:SetPoint("LEFT", 4, 0)
        line.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        line.left = W.CreateFontString(line, "", "GameFontHighlight")
        line.left:SetPoint("LEFT", 32, 0)
        line.left:SetWidth(240)
        line.left:SetJustifyH("LEFT")
        line.right = W.CreateFontString(line, "", "GameFontHighlightSmall")
        line.right:SetPoint("RIGHT", -8, 0)
        line.right:SetJustifyH("RIGHT")
        line:Hide()
        d.lootRows[i] = line
    end
    View.Refresh()
    return f
end
