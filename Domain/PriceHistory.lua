-- Price history: pure logic with no WoW calls. One store per market:
--   store = {scanAt = t, items = {[itemId] = entry}}
--   entry = {h = "day:price:qty;..."  closed days, oldest first
--            d = day, s = "p,p,..."   today's scan prices, q = quantity at the last scan
--            m = cheapest unit price, mq = how many at that price, at = time of that scan}
-- Strings, not tables, because a full auction house is 10k+ items and SavedVariables load slowly.
-- A "day price" is the median of that day's scans; a scan price is the quantity-weighted lower
-- quartile, so one silly listing in either direction does not move it.

local _, GF = ...

GF.Domain = GF.Domain or {}
local PH = {}
GF.Domain.PriceHistory = PH

PH.KEEP_DAYS = 30
PH.MARKET_DAYS = 14
PH.MAX_SAMPLES = 8
local DAY = 86400

function PH.DayOf(now) return math.floor(now / DAY) end

local function median(list)
    local n = #list
    if n == 0 then return nil end
    table.sort(list)
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return math.floor((list[n / 2] + list[n / 2 + 1]) / 2)
end

--- Per item from normalized listings: {price, qty, min, minQty}.
function PH.ScanPrices(listings)
    local groups = {}
    for _, listing in ipairs(listings or {}) do
        local id, unit, qty = listing.itemId, listing.buyoutUnit, listing.quantity or 1
        if type(id) == "number" and type(unit) == "number" and unit >= 1 and type(qty) == "number" and qty >= 1 then
            local g = groups[id]
            if not g then g = {}; groups[id] = g end
            g[#g + 1] = {math.floor(unit), math.floor(qty)}
        end
    end
    local out = {}
    for id, g in pairs(groups) do
        table.sort(g, function(a, b) return a[1] < b[1] end)
        local total, minQty = 0, 0
        for _, l in ipairs(g) do
            total = total + l[2]
            if l[1] == g[1][1] then minQty = minQty + l[2] end
        end
        local target, seen, price = total * 0.25, 0, g[#g][1]
        for _, l in ipairs(g) do
            seen = seen + l[2]
            if seen >= target then price = l[1]; break end
        end
        out[id] = {price = price, qty = total, min = g[1][1], minQty = minQty}
    end
    return out
end

local function samples(entry)
    local list = {}
    for v in (entry.s or ""):gmatch("%d+") do list[#list + 1] = tonumber(v) end
    return list
end

--- Closed days of an entry newer than the retention window, plus today if it has samples.
function PH.Points(entry, today)
    local points = {}
    for dayText, price, qty in (entry.h or ""):gmatch("(%d+):(%d+):(%d+)") do
        local day = tonumber(dayText)
        if day > today - PH.KEEP_DAYS then points[#points + 1] = {day = day, price = tonumber(price), qty = tonumber(qty)} end
    end
    if entry.d and entry.d > today - PH.KEEP_DAYS then
        local price = median(samples(entry))
        if price then points[#points + 1] = {day = entry.d, price = price, qty = entry.q or 0} end
    end
    return points
end

local function close(entry, today)
    local parts = {}
    for _, p in ipairs(PH.Points(entry, today)) do
        parts[#parts + 1] = string.format("%d:%d:%d", p.day, p.price, p.qty)
    end
    entry.h = table.concat(parts, ";")
    entry.s = nil
end

--- Adds one scan. Items not seen keep their history; items with nothing left in the window are dropped.
function PH.Record(store, scan, now)
    local today = PH.DayOf(now)
    store.items = store.items or {}
    local newDay = store.day ~= today
    for id, v in pairs(scan) do
        local e = store.items[id]
        if not e then e = {}; store.items[id] = e end
        if e.d and e.d ~= today then close(e, today) end
        e.d = today
        local s = e.s and (e.s .. "," .. string.format("%d", v.price)) or string.format("%d", v.price)
        while select(2, s:gsub(",", ",")) >= PH.MAX_SAMPLES do s = s:gsub("^%d+,", "", 1) end
        e.s, e.q, e.m, e.mq, e.at = s, v.qty, v.min, v.minQty, now
    end
    if newDay then
        for id, e in pairs(store.items) do
            if not e.d or e.d <= today - PH.KEEP_DAYS then store.items[id] = nil end
        end
        store.day = today
    end
    store.scanAt = now
end

--- {points, days, price (newest day), market (median of 14 days), usual (median of 30), change7 (%)}
--- or nil when there is no data in the window.
function PH.Stats(entry, today)
    if not entry then return nil end
    local points = PH.Points(entry, today)
    if #points == 0 then return nil end
    local recent, all = {}, {}
    for _, p in ipairs(points) do
        all[#all + 1] = p.price
        if p.day > today - PH.MARKET_DAYS then recent[#recent + 1] = p.price end
    end
    local last = points[#points]
    local before
    for _, p in ipairs(points) do
        if p.day <= last.day - 7 then before = p.price end
    end
    return {points = points, days = #points, price = last.price, market = median(recent), usual = median(all),
        change7 = before and (last.price - before) * 100 / before or nil}
end

--- Deals among items seen in the latest scan.
--- opts: cut (%), minProfit (copper), minMargin (%), minDays, rarePct (% below usual), rareDays.
--- flips: buy the cheapest listing, resell at the 14-day market value after the cut.
--- rares: cheapest listing far below the 30-day usual price.
--- Both lists are sorted by profit; profit is per unit.
function PH.Deals(store, today, opts)
    local flips, rares = {}, {}
    for id, e in pairs(store and store.items or {}) do
        if e.at and e.at == store.scanAt and e.m then
            local s = PH.Stats(e, today)
            if s and s.market and s.days >= opts.minDays then
                local function deal(reference)
                    local resale = math.floor(reference * (100 - opts.cut) / 100)
                    local profit = resale - e.m
                    return {itemId = id, buy = e.m, qty = e.mq or 1, reference = reference, resale = resale,
                        profit = profit, margin = profit * 100 / e.m, days = s.days, change7 = s.change7}
                end
                local flip = deal(s.market)
                if flip.profit >= opts.minProfit and flip.margin >= opts.minMargin then flips[#flips + 1] = flip end
                if s.days >= opts.rareDays and e.m <= s.usual * (100 - opts.rarePct) / 100 then
                    local rare = deal(s.usual)
                    if rare.profit >= opts.minProfit then rares[#rares + 1] = rare end
                end
            end
        end
    end
    local function byProfit(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.itemId < b.itemId
    end
    table.sort(flips, byProfit)
    table.sort(rares, byProfit)
    return flips, rares
end

--- Alerts that fire now. alerts = {[itemId] = {below = copper, above = copper}} against the
--- cheapest listing of the latest scan. Returns {{itemId, kind, price, limit}}.
function PH.CheckAlerts(store, alerts)
    local fired = {}
    for id, a in pairs(alerts or {}) do
        local e = store and store.items and store.items[id]
        if e and e.at == store.scanAt and e.m then
            if a.below and e.m <= a.below then fired[#fired + 1] = {itemId = id, kind = "below", price = e.m, limit = a.below} end
            if a.above and e.m >= a.above then fired[#fired + 1] = {itemId = id, kind = "above", price = e.m, limit = a.above} end
        end
    end
    table.sort(fired, function(a, b) return a.itemId < b.itemId end)
    return fired
end
