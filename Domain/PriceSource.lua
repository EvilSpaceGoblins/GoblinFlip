-- Price resolver: pure logic with no WoW calls and no GF.Settings access.
-- It turns scan listings into a per-item price snapshot, answers price lookups
-- over a user-ordered list of sources, and computes the AH-route value.

local _, GF = ...

GF.Domain = GF.Domain or {}
local PS = {}
GF.Domain.PriceSource = PS

PS.KNOWN = {scan = true, auctionator = true, tsm = true}
PS.OPTIONAL = {"auctionator", "tsm"}

--- Keeps known source names in the given order, drops unknown names and
--- duplicates, and falls back to {"scan"} when nothing usable remains.
function PS.NormalizeOrder(value)
    local order, seen = {}, {}
    if type(value) == "table" then
        for _, name in ipairs(value) do
            if PS.KNOWN[name] and not seen[name] then
                seen[name] = true
                order[#order + 1] = name
            end
        end
    end
    if #order == 0 then order[1] = "scan" end
    return order
end

--- The saved order plus every installed optional source that is not listed, appended last.
--- Our own scan stays the base; optional sources only fill gaps unless the user moves them up.
function PS.EffectiveOrder(saved, installed)
    local order = PS.NormalizeOrder(saved)
    local seen = {}
    for _, name in ipairs(order) do seen[name] = true end
    for _, name in ipairs(PS.OPTIONAL) do
        if installed and installed[name] and not seen[name] then order[#order + 1] = name end
    end
    return order
end

--- Minimum whole-copper unit buyout per item. Returns nil when no listing is usable,
--- so an empty scan never replaces a stored snapshot.
function PS.BuildSnapshot(listings, marketKey, observedAt)
    local items, count = {}, 0
    for _, listing in ipairs(listings or {}) do
        local itemId, unit = listing.itemId, listing.buyoutUnit
        if type(itemId) == "number" and type(unit) == "number" and unit > 0 then
            local copper = math.floor(unit)
            if not items[itemId] then
                count = count + 1
                items[itemId] = copper
            elseif copper < items[itemId] then
                items[itemId] = copper
            end
        end
    end
    if count == 0 then return nil end
    return {marketKey = marketKey, observedAt = observedAt, items = items}
end

--- Own-scan price for one item. Nil when the market differs, so a price from
--- another AH house or realm is never used. Age is reported, not hidden.
function PS.GetScanPrice(snapshot, marketKey, itemId, now)
    if type(snapshot) ~= "table" or snapshot.marketKey ~= marketKey then return nil end
    local copper = snapshot.items and snapshot.items[itemId]
    if not copper then return nil end
    return copper, math.max(0, (now or 0) - (snapshot.observedAt or 0))
end

--- Walks the order and returns the first price found, with its age and source name.
function PS.GetPrice(itemId, order, providers, now)
    for _, name in ipairs(order or {}) do
        local provider = providers and providers[name]
        if provider then
            local copper, age = provider(itemId, now)
            if copper then return copper, age, name end
        end
    end
    return nil
end

--- AH-route unit value after the cut. Integer arithmetic keeps whole percents exact.
function PS.SellToAH(unitCopper, ahCutPercent)
    return math.floor(unitCopper * (100 - ahCutPercent) / 100)
end

--- Stores a merchant buy price. Zero, negative and fractional copper are rejected:
--- a missing price is never stored as zero.
function PS.RecordMerchant(store, itemId, copper, now)
    if type(itemId) ~= "number" or type(copper) ~= "number" then return false end
    if copper <= 0 or copper % 1 ~= 0 then return false end
    store[itemId] = {copper, now}
    return true
end

--- Merchant buy price and the time it was seen, or nil.
function PS.MerchantPrice(store, itemId)
    local entry = store and store[itemId]
    if not entry then return nil end
    return entry[1], entry[2]
end

--- Returns a copy of the order with `name` moved by `delta` (-1 up, +1 down).
--- Moving past either end changes nothing. The input list is never modified.
function PS.MoveSource(order, name, delta)
    local copy = {}
    for index, value in ipairs(order or {}) do copy[index] = value end
    local from
    for index, value in ipairs(copy) do
        if value == name then from = index end
    end
    if not from then return copy end
    local to = from + delta
    if to < 1 or to > #copy then return copy end
    copy[from], copy[to] = copy[to], copy[from]
    return copy
end
