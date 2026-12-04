-- Characters page: a list of every character you have logged in on, the selected one's gold,
-- inventory, recipes and gold history on the right, and the account link (export and import
-- text for a second account) underneath.

local _, GF = ...

local View, W = {maxRows = 24, staleDays = 7, maxItems = 8}, GF.UI.Widgets
GF.UI.CharactersView = View
local Theme, Charts = GF.UI.Theme, GF.UI.Charts

local LIST_W, ROW_H = 330, 40

local function money(copper) return GF.Util.FormatMoney(copper or 0) end
local function short(key) return key:match("[^/]+$") or key end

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

--- "3d" style age of an epoch time, or "-" when unknown.
function View.Age(at, now)
    if not at or at <= 0 then return "-" end
    local s = math.max(0, now - at)
    if s < 3600 then return math.floor(s / 60) .. "m" end
    if s < 86400 then return math.floor(s / 3600) .. "h" end
    return math.floor(s / 86400) .. "d"
end

local function stale(at, now) return not at or now - at > View.staleDays * 86400 end

--- Row text for a character summary row; stale data is coloured so it stands out.
function View.RowText(row, now, current)
    local function age(source)
        local text = View.Age(row.ages[source], now)
        return stale(row.ages[source], now) and Theme.Paint("warn", text) or text
    end
    return {
        name = short(row.key) .. (row.key == current and " *" or "") .. (row.linked and " (link)" or ""),
        gold = money(row.gold), items = money(row.items), total = money(row.total),
        recipes = tostring(row.recipes),
        ages = string.format("%s %s / %s %s / %s %s", GF.L["bags"], age("bags"), GF.L["bank"], age("bank"),
            GF.L["mail"], age("mail")),
    }
end

--- The largest stacks a character holds, as {itemId, qty, unit} (unit = best known price or nil).
function View.TopItems(entry, limit)
    local totals = {}
    for _, snap in pairs(entry and entry.inventory or {}) do
        for itemId, n in pairs(snap.counts or {}) do totals[itemId] = (totals[itemId] or 0) + n end
    end
    local list = {}
    for itemId, qty in pairs(totals) do
        local unit = GF.App and GF.App:GetItemPrice(itemId) or nil
        list[#list + 1] = {itemId = itemId, qty = qty, unit = unit, value = unit and unit * qty or 0}
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        if a.qty ~= b.qty then return a.qty > b.qty end
        return a.itemId < b.itemId
    end)
    for i = (limit or 8) + 1, #list do list[i] = nil end
    return list
end

function View.Select(key)
    View.selectedKey = key
    View.confirm = false
    View.Refresh()
end

function View.Refresh()
    if not View.frame then return end
    local rows, current = GF.App:GetCharacters()
    local now = _G.time and _G.time() or 0
    View.empty:SetShown(#rows == 0)
    local found = false
    for _, r in ipairs(rows) do if r.key == View.selectedKey then found = true end end
    if not found then View.selectedKey = rows[1] and rows[1].key or nil end

    for i, b in ipairs(View.rowButtons) do
        local r = rows[i]
        if r then
            local text = View.RowText(r, now, current)
            b.key = r.key
            b.cells[1]:SetText(text.name)
            b.cells[2]:SetText(text.ages)
            b.cells[3]:SetText(text.total)
            b.selectedTex:SetShown(r.key == View.selectedKey)
            b:Show()
        else
            b.key = nil
            b:Hide()
        end
    end

    local d = View.detail
    local sel
    for _, r in ipairs(rows) do if r.key == View.selectedKey then sel = r end end
    local entry = sel and GF.CharDB and GF.CharDB.characters and GF.CharDB.characters[sel.key]
    d.title:SetText(sel and short(sel.key) or GF.L["Select a character"])
    d.sub:SetText(sel and (sel.key:match("^(.-)/") or "") .. (sel.linked and ("   " .. GF.L["linked from another account"]) or "") or "")
    local numbers = sel and {
        {GF.L["Gold"], money(sel.gold)}, {GF.L["Items"], money(sel.items)}, {GF.L["Total"], money(sel.total)},
        {GF.L["Recipes"], tostring(sel.recipes)}, {GF.L["Last seen"], View.Age(sel.lastSeen, now)},
        {GF.L["Data age"], View.RowText(sel, now, current).ages},
    } or {}
    for i, pair in ipairs(d.numbers) do
        pair.label:SetText(numbers[i] and numbers[i][1] or "")
        pair.value:SetText(numbers[i] and numbers[i][2] or "")
    end

    -- gold history of this character: one bar per recorded day (last 30)
    local values = {}
    local wealth = entry and entry.wealth or {}
    for i = math.max(1, #wealth - 29), #wealth do values[#values + 1] = wealth[i].gold + wealth[i].items end
    Charts.Draw(d.chart, values)
    d.chartEmpty:SetShown(#values == 0)

    local items = View.TopItems(entry, View.maxItems)
    d.itemsEmpty:SetShown(#items == 0)
    for i, line in ipairs(d.itemRows) do
        local it = items[i]
        if it then
            line.left:SetText(string.format("%s x%d", itemName(it.itemId), it.qty))
            line.right:SetText(it.unit and money(it.value) or Theme.Paint("muted", GF.L["no price"]))
            local icon = itemIcon(it.itemId)
            if icon then line.icon:SetTexture(icon) end
            line.icon:SetShown(icon ~= nil)
            line:Show()
        else
            line:Hide()
        end
    end

    d.forget:SetEnabled(sel ~= nil and sel.key ~= current)
    d.forget:SetText(View.confirm and GF.L["Really?"] or GF.L["Forget"])
end

function View.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    View.frame = f

    local list = Theme.Panel(CreateFrame("Frame", nil, f))
    list:SetPoint("TOPLEFT")
    list:SetSize(LIST_W, 470)
    View.empty = W.CreateFontString(list, GF.L["No characters yet. Log in on each character once."], "GameFontNormal")
    View.empty:SetPoint("TOPLEFT", 14, -16)
    View.empty:SetWidth(LIST_W - 28)
    View.empty:SetJustifyH("LEFT")
    local scroll, content = W.CreateScrollFrame(list)
    scroll:SetPoint("TOPLEFT", 4, -4)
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
        local name = W.CreateFontString(b, "", "GameFontHighlight")
        name:SetPoint("TOPLEFT", 12, -5)
        name:SetWidth(170)
        name:SetJustifyH("LEFT")
        local sub = W.CreateFontString(b, "", "GameFontHighlightSmall")
        sub:SetPoint("TOPLEFT", 12, -21)
        sub:SetWidth(185)
        sub:SetWordWrap(false)
        sub:SetJustifyH("LEFT")
        sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local total = W.CreateFontString(b, "", "GameFontNormal")
        total:SetPoint("RIGHT", -10, 0)
        total:SetJustifyH("RIGHT")
        b.cells = {name, sub, total}
        b:SetScript("OnClick", function(self) View.Select(self.key) end)
        b:Hide()
        View.rowButtons[i] = b
    end
    View.lines = View.rowButtons

    local pane = Theme.Panel(CreateFrame("Frame", nil, f))
    pane:SetPoint("TOPLEFT", LIST_W + 10, 0)
    pane:SetPoint("TOPRIGHT")
    pane:SetHeight(470)
    local d = {numbers = {}, itemRows = {}}
    View.detail = d
    d.title = W.CreateFontString(pane, "", "GameFontNormalHuge")
    d.title:SetPoint("TOPLEFT", 16, -14)
    d.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    d.sub = W.CreateFontString(pane, "", "GameFontHighlightSmall")
    d.sub:SetPoint("TOPLEFT", 16, -44)
    d.sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    d.forget = W.CreateButton(pane, GF.L["Forget"], 110, 24)
    d.forget:SetPoint("TOPRIGHT", -14, -14)
    d.forget:SetScript("OnClick", function()
        if not View.confirm then View.confirm = true; View.Refresh(); return end
        GF.UI.Action(GF.App.ForgetCharacter, GF.App, View.selectedKey)
        View.confirm = false
        View.Refresh()
    end)

    local numbers = Theme.Card(pane, 12, -70, 698, 100, GF.L["Numbers"])
    for i = 1, 6 do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local label = W.CreateFontString(numbers, "", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 12 + col * 230, -28 - row * 34)
        label:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local value = W.CreateFontString(numbers, "", "GameFontHighlight")
        value:SetPoint("TOPLEFT", 12 + col * 230, -42 - row * 34)
        d.numbers[i] = {label = label, value = value}
    end

    local hist = Theme.Card(pane, 12, -180, 340, 280, GF.L["Gold history, 30 days"])
    d.chart = CreateFrame("Frame", nil, hist)
    d.chart:SetPoint("TOPLEFT", 10, -32)
    d.chart:SetSize(320, 230)
    d.chartEmpty = W.CreateFontString(hist, Theme.Paint("muted", GF.L["No history yet. It builds up as you log in."]), "GameFontHighlightSmall")
    d.chartEmpty:SetPoint("TOPLEFT", 10, -36)
    local inv = Theme.Card(pane, 362, -180, 348, 280, GF.L["Most valuable items"])
    d.itemsEmpty = W.CreateFontString(inv, Theme.Paint("muted", GF.L["Nothing recorded yet. Open your bank and mailbox once."]), "GameFontHighlightSmall")
    d.itemsEmpty:SetPoint("TOPLEFT", 10, -36)
    for i = 1, View.maxItems do
        local line = CreateFrame("Frame", nil, inv)
        line:SetSize(330, 24)
        line:SetPoint("TOPLEFT", 8, -30 - (i - 1) * 28)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(20, 20)
        line.icon:SetPoint("LEFT", 2, 0)
        line.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        line.left = W.CreateFontString(line, "", "GameFontHighlightSmall")
        line.left:SetPoint("LEFT", 28, 0)
        line.left:SetWidth(180)
        line.left:SetJustifyH("LEFT")
        line.right = W.CreateFontString(line, "", "GameFontHighlightSmall")
        line.right:SetPoint("RIGHT", -6, 0)
        line.right:SetJustifyH("RIGHT")
        line:Hide()
        d.itemRows[i] = line
    end

    -- account link
    local link = Theme.Card(f, 0, -480, 1060, 106, GF.L["Account link"])
    local hint = W.CreateFontString(link, GF.L["Copy the text into the other account, or paste text from it here."], "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 10, -28)
    hint:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    View.box = W.CreateEditBox(link, 800, 22, 0)
    View.box:SetPoint("TOPLEFT", 14, -56)
    local export = W.CreateButton(link, GF.L["Export"], 100, 24)
    export:SetPoint("LEFT", View.box, "RIGHT", 12, 0)
    export:SetScript("OnClick", function()
        View.box:SetText(GF.App:ExportLink())
        View.box:HighlightText()
        View.box:SetFocus()
    end)
    local import = W.CreateButton(link, GF.L["Import"], 100, 24)
    import:SetPoint("LEFT", export, "RIGHT", 8, 0)
    import:SetScript("OnClick", function()
        local ok, result = GF.UI.Action(GF.App.ImportLink, GF.App, View.box:GetText())
        if ok then
            GF.Util.Print(string.format(GF.L["Link imported: %d new, %d updated."], result.added, result.updated))
            View.Refresh()
        end
    end)
    View.Refresh()
    return f
end
