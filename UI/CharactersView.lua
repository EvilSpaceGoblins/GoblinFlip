-- Characters page: every character's gold, item value, recipes and data age, plus the
-- account link (export text for another account, import text from one).

local _, GF = ...

local View, W = {maxRows = 14, staleDays = 7}, GF.UI.Widgets
GF.UI.CharactersView = View

local function money(copper) return GF.Util.FormatMoney(copper) end
local function short(key) return key:match("[^/]+$") or key end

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
        return stale(row.ages[source], now) and ("|cffee9944" .. text .. "|r") or text
    end
    return {
        name = short(row.key) .. (row.key == current and " *" or "") .. (row.linked and " (link)" or ""),
        gold = money(row.gold), items = money(row.items), total = money(row.total),
        recipes = tostring(row.recipes),
        ages = string.format("%s %s / %s %s / %s %s", GF.L["bags"], age("bags"), GF.L["bank"], age("bank"),
            GF.L["mail"], age("mail")),
    }
end

local COLS = {{"name", 150}, {"gold", 110}, {"items", 110}, {"total", 120}, {"recipes", 70}, {"ages", 330}}

function View.Refresh()
    if not View.frame then return end
    local rows, current = GF.App:GetCharacters()
    local now = _G.time and _G.time() or 0
    View.empty:SetShown(#rows == 0)
    for i, line in ipairs(View.lines) do
        local row = rows[i]
        if row then
            line.key = row.key
            local text = View.RowText(row, now, current)
            for _, col in ipairs(COLS) do line.cells[col[1]]:SetText(text[col[1]]) end
            line.forget:SetEnabled(row.key ~= current)
            line.forget:SetText(GF.L["Forget"])
            line.confirm = false
            line:Show()
        else
            line.key = nil
            line:Hide()
        end
    end
end

function View.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    View.frame = f
    local x = 8
    for _, col in ipairs(COLS) do
        local h = W.CreateFontString(f, GF.L[col[1] == "ages" and "Data age" or (col[1]:gsub("^%l", string.upper))], "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", x, -8)
        x = x + col[2]
    end
    View.empty = W.CreateFontString(f, GF.L["No characters yet. Log in on each character once."], "GameFontNormal")
    View.empty:SetPoint("TOPLEFT", 8, -34)
    View.lines = {}
    for i = 1, View.maxRows do
        local line = CreateFrame("Frame", nil, f)
        line:SetSize(1040, 20)
        line:SetPoint("TOPLEFT", 0, -26 - (i - 1) * 22)
        line.cells = {}
        local cx = 8
        for _, col in ipairs(COLS) do
            local fs = W.CreateFontString(line, "", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", cx, 0)
            fs:SetWidth(col[2] - 6)
            fs:SetJustifyH("LEFT")
            line.cells[col[1]] = fs
            cx = cx + col[2]
        end
        line.forget = W.CreateButton(line, GF.L["Forget"], 90, 18)
        line.forget:SetPoint("LEFT", cx, 0)
        line.forget:SetScript("OnClick", function()
            -- two clicks: the first arms, the second deletes
            if not line.confirm then line.confirm = true; line.forget:SetText(GF.L["Really?"]); return end
            GF.UI.Action(GF.App.ForgetCharacter, GF.App, line.key)
            View.Refresh()
        end)
        line:Hide()
        View.lines[i] = line
    end

    local link = W.CreateFontString(f, GF.L["Account link: copy the text below into the other account, or paste text from it here."], "GameFontNormalSmall")
    link:SetPoint("TOPLEFT", 8, -26 - View.maxRows * 22 - 10)
    View.box = W.CreateEditBox(f, 760, 22, 0)
    View.box:SetPoint("TOPLEFT", 12, -26 - View.maxRows * 22 - 34)
    local export = W.CreateButton(f, GF.L["Export"], 100, 24)
    export:SetPoint("LEFT", View.box, "RIGHT", 12, 0)
    export:SetScript("OnClick", function()
        View.box:SetText(GF.App:ExportLink())
        View.box:HighlightText()
        View.box:SetFocus()
    end)
    local import = W.CreateButton(f, GF.L["Import"], 100, 24)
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
