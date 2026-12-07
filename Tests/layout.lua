-- Layout check: builds every screen on the mock client with realistic data, resolves each widget's
-- rectangle from its anchors, and fails on anything that overlaps, sticks out of its panel or does
-- not fit its button. Text sizes are estimates (WowMock.TextWidth), so this is not a screenshot.
-- Run: lua Tests/layout.lua        GF_SVG=<dir> also writes one drawing per screen.

local mock = dofile("Tests/WowMock.lua")
mock.Install()
local GF = {}

-- item names as long as real ones, so tight layouts fail here and not in the game
local NAMES = {"Elixir of the Mongoose", "Greater Eternal Essence", "Large Brilliant Shard", "Major Healing Potion",
    "Mooncloth Robe of the Eagle", "Thorium Bar", "Dreamfoil", "Arcane Crystal"}
local function nameOf(id) return NAMES[(tonumber(id) or 0) % #NAMES + 1] end
_G.GetItemInfo = function(id) return nameOf(id), "item:" .. tostring(id), 2, 20, 1, nil, nil, 20, nil, 134400, 375, 2, 1 end
_G.C_Item = {GetItemInfo = _G.GetItemInfo, GetItemIconByID = function() return 134400 end}

for line in io.lines("GoblinFlip.toc") do
    if line:match("%.lua%s*$") then assert(loadfile((line:gsub("\\", "/"):gsub("%s+$", ""))))("GoblinFlip", GF) end
end
mock.Event("ADDON_LOADED", "GoblinFlip")
mock.Event("PLAYER_LOGIN")

-- ---------------------------------------------------------------------------------------- data
local app = GF.App
local now, D = app:Now(), 86400
local me = GF.Settings.GetCharacterKey()
GF.CharDB = GF.Settings.db
app.identity = {key = "m", houseLabel = "Horde AH (Orgrimmar)"}
local prices = {}
for id = 1, 40 do prices[id] = 12345 * id end
GF.Settings.db.priceSnapshot = {marketKey = "m", observedAt = now, items = prices}
for i = 0, 29 do
    for n, key in ipairs({me, "TestRealm/Bankalternative", "TestRealm/Enchantress", "TestRealm/Miner"}) do
        GF.Domain.Wealth.Record(GF.CharDB, key, {gold = 12345678 / n + i * 54321, items = 987654 / n}, now - (29 - i) * D)
    end
    local day = GF.Domain.Wealth.DayOf(now - (29 - i) * D)
    GF.Domain.Flow.Add(GF.CharDB, me, day, "auction", 1234567)
    GF.Domain.Flow.Add(GF.CharDB, me, day, "repairs", -123456)
end
local recipes = {}
for r = 1, 14 do
    recipes[r] = {name = nameOf(r) .. " (" .. r .. ")", outputItemId = r, outputQty = 1,
        reagents = {{itemId = 20 + r % 8, count = 6}, {itemId = 30, count = 2}}}
end
for _, key in ipairs({me, "TestRealm/Enchantress"}) do
    GF.Domain.RecipeStore.Save(GF.CharDB, key, recipes, now)
    GF.Domain.Inventory.Set(GF.CharDB, key, "bags", {[20] = 3, [21] = 40, [30] = 1, [5] = 200}, now)
    GF.Domain.Inventory.Set(GF.CharDB, key, "bank", {[22] = 7, [23] = 12}, now - 9 * D)
end
for i = 1, 8 do
    app.ledger:Create({strategy = "vendor", itemId = i, itemName = nameOf(i), purchasedQuantity = 20, purchasedCost = 1234567,
        marketKey = "m", characterKey = me, status = GF.TX_STATUS.RECEIVED, receivedQuantity = 20, manual = true, source = "manual"})
end
local txs = app:GetLedgerTransactions({})
for i = 1, 5 do app:AddProceeds(txs[i].id, 9876543, 20) end
app.ledger:Create({strategy = "vendor", itemId = 9, itemName = nameOf(4), purchasedQuantity = 5, purchasedCost = 7654321,
    marketKey = "m", characterKey = me, status = GF.TX_STATUS.RECEIVED, receivedQuantity = 2, manual = true, source = "manual"})
for i = 1, 3 do
    app:FarmStart("Eastern Plaguelands herbs " .. i)
    mock.Advance(3600)
    app:FarmStop()
end
app:FarmStart("Winterspring")
-- price history for 40 items over 12 days, with today's scan cheaper so flips, rare finds and a watchlist exist
local PH = GF.Domain.PriceHistory
local store = app:HistoryStore("m", true)
for d = 11, 0, -1 do
    local scan = {}
    for id = 1, 40 do
        local base = 12345 * id
        local price = d == 0 and math.floor(base * (id % 3 == 0 and 0.6 or 0.8)) or base
        scan[id] = {price = price, qty = 50, min = price, minQty = 7}
    end
    PH.Record(store, scan, now - d * D)
end
for id = 1, 3 do app:SetWatched(id, true) end
app:SetPriceAlert(2, 5000, 90000000)
local rows = {}
for i = 1, 14 do
    rows[i] = {itemId = i, itemName = nameOf(i), quantity = 20, buyoutTotal = 1234567, profit = 987654, roi = 123.4,
        strategy = i % 2 == 0 and GF.STRATEGY_DISENCHANT or GF.STRATEGY_VENDOR, expectedProceeds = 2222221, proceeds = 2222221}
end
app.GetRows = function() return rows end
local snapshots = {{id = "s1", observedAt = now - 600, opportunities = rows, disenchant = {}}}
app.index.AllMarkets = function() return {{key = "Horde AH (Orgrimmar)"}} end
app.GetHistory = function() return snapshots end
app.lastScanAt, app.ahOpen = now - 600, true

-- ------------------------------------------------------------------------------------ geometry
local FX = {LEFT = 0, RIGHT = 1}
local function factor(point)
    local fx = point:find("LEFT") and 0 or (point:find("RIGHT") and 1 or 0.5)
    local fy = point:find("TOP") and 0 or (point:find("BOTTOM") and 1 or 0.5)
    return fx, fy
end

local cache, forced = {}, {}
local rectOf

local function natural(o, width)
    -- UIDropDownMenuTemplate draws 25 px of art on each side of its set width and is 32 px high
    if o.template == "UIDropDownMenuTemplate" then return ((o.wset and o.width) or 100) + 50, 32 end
    if o.kind ~= "FontString" then return (o.wset and o.width) or 0, (o.hset and o.height) or 0 end
    local textWidth, lines, lineHeight = mock.TextWidth(o.text, o.fontObject)
    local w = width or ((o.wset and o.width) or textWidth)
    if width == nil and not o.wset then return textWidth, lines * lineHeight end
    if o.wordWrap == false then return w, lineHeight end
    local total = 0
    for line in (tostring(o.text or "") .. "\n"):gmatch("([^\n]*)\n") do
        total = total + math.max(1, math.ceil(mock.TextWidth(line, o.fontObject) / math.max(1, w) - 0.001))
    end
    return w, total * lineHeight
end

rectOf = function(o)
    if forced[o] then return forced[o] end
    if cache[o] ~= nil then return cache[o] or nil end
    cache[o] = false
    if next(o.points) == nil then
        if o.scrollOwner then
            local s = rectOf(o.scrollOwner)
            if s then
                cache[o] = {l = s.l, t = s.t, r = s.l + (o.wset and o.width or s.r - s.l), b = s.t + (o.hset and o.height or 0)}
                return cache[o]
            end
        end
        return nil
    end
    local l, r, cx, t, b, cy
    for point, a in pairs(o.points) do
        local rel = a.rel
        if type(rel) == "string" then rel = _G[rel] end
        rel = rel or o.parent
        local R = rel and rectOf(rel)
        if not R then return nil end
        local fx, fy = factor(a.relPoint)
        local x = R.l + (R.r - R.l) * fx + a.x
        local y = R.t + (R.b - R.t) * fy - a.y
        local ox, oy = factor(point)
        if ox == 0 then l = x elseif ox == 1 then r = x else cx = x end
        if oy == 0 then t = y elseif oy == 1 then b = y else cy = y end
    end
    local stretchW = (l and r) and (r - l) or nil
    local w, h = natural(o, stretchW)
    w = stretchW or w
    local x0 = l or (r and r - w) or (cx and cx - w / 2) or 0
    if not stretchW then
        local _, h2 = natural(o, (o.wset and o.width) or nil)
        h = h2
    end
    if t and b then h = b - t end
    local y0 = t or (b and b - h) or (cy and cy - h / 2) or 0
    cache[o] = {l = x0, t = y0, r = x0 + w, b = y0 + h}
    return cache[o]
end

local function isUnder(o, root)
    while o do
        if o == root then return true end
        o = o.parent
    end
    return false
end

local function visible(o, root)
    while o and o ~= root do
        if o.shown == false then return false end
        o = o.parent
    end
    return true
end

local function boxed(f)
    if f.kind == "Button" or f.kind == "EditBox" then return true end
    for _, c in ipairs(mock.all) do
        if c.parent == f and c.kind == "Texture" and c.allPoints and c.colorTex then return true end
    end
    return false
end

local function kindOf(o)
    if o.kind == "FontString" then return (o.text and o.text ~= "") and "text" or nil end
    if o.kind == "Button" or o.kind == "CheckButton" or o.kind == "EditBox" then return "widget" end
    if o.template == "UIDropDownMenuTemplate" then return "widget" end
    if o.kind == "Texture" then
        if o.texture then return "icon" end
        -- small colour bars drawn as content (not backgrounds, borders or row accents)
        if o.colorTex and not o.allPoints and o.hset and o.height > 3 and o.height <= 20 and o.layer ~= "BACKGROUND" then return "bar" end
    end
    return nil
end

local function clip(rect, other)
    return {l = math.max(rect.l, other.l), t = math.max(rect.t, other.t), r = math.min(rect.r, other.r), b = math.min(rect.b, other.b)}
end

local function label(o)
    local text = o.text
    if type(text) == "table" then text = text.text end
    if (not text or text == "") and o.label then text = o.label.text end
    if (not text or text == "") and o.kind == "Texture" then text = o.colorTex and "bar" or "icon" end
    text = tostring(text or o.kind):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " / ")
    return (#text > 34 and text:sub(1, 34) .. "..." or text)
end

local function hasContent(button)
    for _, c in ipairs(mock.all) do
        if c.parent == button and ((c.kind == "FontString" and c.text and c.text ~= "") or (c.kind == "Texture" and c.texture)) then
            return true
        end
    end
    return false
end

--- All issues of one screen: root is the screen's frame, area its size.
local function check(root)
    cache = {}
    local elements, issues, seen, cut = {}, {}, {}, {}
    local function issue(text)
        if not seen[text] then seen[text] = true; issues[#issues + 1] = text end
    end
    for _, o in ipairs(mock.all) do
        local kind = o ~= root and isUnder(o, root) and visible(o, root) and kindOf(o)
        if kind then
            local rect = rectOf(o)
            -- InputBoxTemplate draws its border outside the frame
            if rect and o.template == "InputBoxTemplate" then rect = {l = rect.l - 6, t = rect.t, r = rect.r + 4, b = rect.b} end
            -- text that may not wrap and is wider than its space is cut off with "..." by the client
            if rect and kind == "text" and o.wordWrap == false then
                local need = mock.TextWidth(o.text, o.fontObject)
                if need > rect.r - rect.l + 1 then
                    cut[#cut + 1] = string.format("cut with '...' (%d px short): %s", math.floor(need - (rect.r - rect.l)), label(o))
                end
            end
            if rect and rect.r - rect.l > 0 and rect.b - rect.t > 0 then
                local e = {o = o, kind = kind, rect = rect, shownRect = rect}
                -- scroll viewports clip their content
                local p, scrolled = o.parent, false
                while p and p ~= root do
                    if p.scrollOwner then
                        local view = rectOf(p.scrollOwner)
                        if view then
                            if not scrolled and (rect.r > view.r + 2) and rect.t < view.b then
                                issue(string.format("cut off by scroll area: '%s' is %d px too wide", label(o), math.floor(rect.r - view.r)))
                            end
                            e.shownRect = clip(e.shownRect, view)
                            scrolled = true
                        end
                    end
                    p = p.parent
                end
                e.scrolled = scrolled
                if e.shownRect.r - e.shownRect.l > 1 and e.shownRect.b - e.shownRect.t > 1 then
                    elements[#elements + 1] = e
                    -- must stay inside the nearest panel, card or button
                    local c = o.parent
                    while c and c ~= root and (c.kind == "CheckButton" or not boxed(c)) do c = c.parent end
                    local box = c and rectOf(c)
                    if box and not scrolled then
                        local out = math.max(box.l - rect.l, rect.r - box.r, box.t - rect.t, rect.b - box.b)
                        if out > 2 then issue(string.format("spills out of its box by %d px: '%s'", math.floor(out), label(o))) end
                    end
                    -- a button's own caption must fit
                    if o.kind == "Button" and o.template == "UIPanelButtonTemplate" and o.text and o.text ~= "" then
                        local w = mock.TextWidth(o.text, "Normal")
                        if w > rect.r - rect.l - 8 then
                            issue(string.format("button caption too long by %d px: '%s'", math.floor(w - (rect.r - rect.l - 8)), label(o)))
                        end
                    end
                    -- the stretched push-button art must not be used as a list row with content on it
                    if o.kind == "Button" and o.template == "UIPanelButtonTemplate" and rect.b - rect.t > 30 and hasContent(o) then
                        issue(string.format("push-button template used as a tall row (%d px)", math.floor(rect.b - rect.t)))
                    end
                end
            end
        end
    end
    for _, o in ipairs(mock.all) do
        if o.template == "UIPanelScrollFrameTemplate" and isUnder(o, root) and visible(o, root) then
            local v = rectOf(o)
            if v then
                local bar = {kind = "Frame", parent = o.parent, text = "scroll bar", shown = true}
                local rect = {l = v.r + 3, t = v.t, r = v.r + 21, b = v.b}
                elements[#elements + 1] = {o = bar, kind = "widget", rect = rect, shownRect = rect, owner = o}
                local c = o.parent
                while c and c ~= root and not boxed(c) do c = c.parent end
                local box = c and rectOf(c)
                if box and rect.r - box.r > 2 then
                    issue(string.format("scroll bar sticks out of its panel by %d px", math.floor(rect.r - box.r)))
                end
            end
        end
    end
    for i = 1, #elements do
        for j = i + 1, #elements do
            local a, b = elements[i], elements[j]
            local inScroll = (a.owner and isUnder(b.o, a.owner)) or (b.owner and isUnder(a.o, b.owner))
            if not inScroll and not isUnder(a.o, b.o) and not isUnder(b.o, a.o) then
                local x = clip(a.shownRect, b.shownRect)
                if x.r - x.l > 2 and x.b - x.t > 2 then
                    issue(string.format("overlap %dx%d: %s '%s'  and  %s '%s'", math.floor(x.r - x.l), math.floor(x.b - x.t), a.kind, label(a.o), b.kind, label(b.o)))
                end
            end
        end
    end
    return issues, elements, cut
end

local function svg(path, w, h, elements)
    local out = {string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="Helvetica">', w, h, w, h),
        string.format('<rect width="%d" height="%d" fill="#0e0a08"/>', w, h)}
    local function rect(r, fill, stroke)
        out[#out + 1] = string.format('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="%s"/>',
            r.l, r.t, math.max(0, r.r - r.l), math.max(0, r.b - r.t), fill, stroke or "none")
    end
    for _, o in ipairs(mock.all) do
        if o.kind == "Frame" and isUnder(o, elements.root) and visible(o, elements.root) and rectOf(o) and boxed(o) then
            rect(rectOf(o), "#18120d", "#4a3820")
        end
    end
    for _, e in ipairs(elements) do
        local r = e.shownRect
        if e.kind == "widget" then
            rect(r, e.o.template == "UIPanelButtonTemplate" and "#5a1612" or "#241c14", "#8a6a30")
            if type(e.o.text) == "string" and e.o.text ~= "" then
                out[#out + 1] = string.format('<text x="%.1f" y="%.1f" font-size="11" fill="#ffd100" text-anchor="middle">%s</text>',
                    (r.l + r.r) / 2, (r.t + r.b) / 2 + 4, (label(e.o):gsub("&", "&amp;"):gsub("<", "&lt;")))
            end
        elseif e.kind == "icon" then rect(r, "#3d6b8a", "#9bd")
        elseif e.kind == "bar" then rect(r, "#c9a24a")
        else
            local size = tostring(e.o.fontObject):find("Huge") and 19 or (tostring(e.o.fontObject):find("Large") and 14
                or (tostring(e.o.fontObject):find("Small") and 10 or 12))
            local plain = tostring(e.o.text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            local n = 0
            local lines = {}
            local per = mock.TextWidth("x", e.o.fontObject)
            for line in (plain .. "\n"):gmatch("([^\n]*)\n") do
                local fits = math.max(1, math.floor((r.r - r.l) / per))
                if e.o.wordWrap ~= false and mock.TextWidth(line, e.o.fontObject) > r.r - r.l + 1 then
                    local current = ""
                    for word in line:gmatch("%S+") do
                        if current ~= "" and #current + #word + 1 > fits then lines[#lines + 1] = current; current = word
                        else current = current == "" and word or (current .. " " .. word) end
                    end
                    lines[#lines + 1] = current
                else
                    lines[#lines + 1] = line
                end
            end
            for _, line in ipairs(lines) do
                if line ~= "" then
                    local right = e.o.justifyH == "RIGHT"
                    out[#out + 1] = string.format('<text x="%.1f" y="%.1f" font-size="%d" fill="#ece3cc" text-anchor="%s" textLength="%.1f" lengthAdjust="spacingAndGlyphs">%s</text>',
                        right and r.r or r.l, r.t + size + n * (size + 2), size, right and "end" or "start",
                        math.min(r.r - r.l, (mock.TextWidth(line, e.o.fontObject))), (line:gsub("&", "&amp;"):gsub("<", "&lt;")))
                end
                n = n + 1
            end
        end
    end
    out[#out + 1] = "</svg>"
    local f = assert(io.open(path, "w"))
    f:write(table.concat(out, "\n"))
    f:close()
end

-- ------------------------------------------------------------------------------------- screens
local total, report, warnings, warned = 0, {}, {}, {}
local function screen(name, root, w, h)
    forced = {[root] = {l = 0, t = 0, r = w, b = h}, [UIParent] = {l = 0, t = 0, r = 1920, b = 1080}}
    local issues, elements, cut = check(root)
    local reported = {}
    for _, text in ipairs(cut) do
        if not reported[text] and not warned[text] then
            reported[text], warned[text] = true, true
            warnings[#warnings + 1] = "   " .. name .. ": " .. text
        end
    end
    elements.root = root
    local dir = os.getenv("GF_SVG")
    if dir then svg(dir .. "/" .. name .. ".svg", w, h, elements) end
    total = total + #issues
    if #issues > 0 then
        report[#report + 1] = string.format("== %s (%d)", name, #issues)
        for i, text in ipairs(issues) do
            if i <= tonumber(os.getenv("GF_MAX") or "12") then report[#report + 1] = "   " .. text end
        end
    end
end

GF.UI.Open("overview")
for id, page in pairs(GF.UI.pages) do assert(page, id) end
local order = {}
for id in pairs(GF.UI.pages) do order[#order + 1] = id end
table.sort(order)
local captions = {}
for id, button in pairs(GF.UI.nav) do
    local caption = button.label.text
    if captions[caption] then
        total = total + 1
        report[#report + 1] = string.format("== tabs\n   '%s' and '%s' are both labelled '%s'", captions[caption], id, caption)
    end
    captions[caption] = id
end
for _, id in ipairs(order) do
    GF.UI.SelectPage(id)
    if GF.UI.CraftingView and id == "crafting" and GF.UI.CraftingView.rowButtons[1] then GF.UI.CraftingView.rowButtons[1]:Click() end
    if id == "market" then GF.UI.MarketView.Select(3) end
    if id == "trade" then GF.UI.ResultsTable.SelectRow(1); GF.UI.BuyPane.Refresh() end
    GF.UI.Notify("test")
    if id == "options" then
        for _, tab in ipairs({"general", "scanning", "alerts", "advanced"}) do
            GF.UI.Options.SelectTab(tab)
            screen("options-" .. tab, GF.UI.root, 1098, 758)
        end
    else
        screen(id, GF.UI.root, 1098, 758)
    end
end

local ahFrame = CreateFrame("Frame", nil, UIParent)
ahFrame:SetSize(795, 443)
GF.UI.AHPanel.frame = nil
GF.UI.AHPanel.rows = {}
GF.UI.AHPanel.Create(ahFrame)
screen("ah-tab", ahFrame, 795, 443)

GF.UI.Onboarding.Show()
for step = 1, 7 do
    GF.UI.Onboarding.SaveStep(step)
    GF.UI.Onboarding.Render()
    screen("setup-" .. step, GF.UI.Onboarding.frame, 680, 560)
end
GF.UI.FarmHUD.Show()
screen("farm-hud", GF.UI.FarmHUD.frame, 260, 96)

print(table.concat(report, "\n"))
if #warnings > 0 then print("truncated (warning only):\n" .. table.concat(warnings, "\n")) end
print(string.format("layout: %d issues (%s)", total, GetLocale()))
os.exit(total == 0 and 0 or 1)
