-- Price checker: pure logic with no WoW calls. It judges the price readings of one item
-- (one per source, in priority order) and flags data that should not be trusted blindly.
-- It never changes a price; it only reports. A missing price is never treated as zero.

local _, GF = ...

GF.Domain = GF.Domain or {}
local PC = {}
GF.Domain.PriceCheck = PC

PC.STALE_SECONDS = 2 * 86400
PC.DISAGREE_RATIO = 1.5

--- readings: {{source, copper, age}} in priority order, copper > 0. vendor: unit sell price or nil.
--- Returns {price, source, age, sources, flags}. flags: none, stale, disagree (sources differ by
--- more than DISAGREE_RATIO), belowVendor (AH price under the vendor price: a flip or bad data).
function PC.Evaluate(readings, vendor, opts)
    opts = opts or {}
    local stale, ratio = opts.staleSeconds or PC.STALE_SECONDS, opts.disagreeRatio or PC.DISAGREE_RATIO
    local good, lo, hi = {}, nil, nil
    for _, r in ipairs(readings or {}) do
        if type(r.copper) == "number" and r.copper > 0 then
            good[#good + 1] = r
            lo = (not lo or r.copper < lo) and r.copper or lo
            hi = (not hi or r.copper > hi) and r.copper or hi
        end
    end
    local result = {sources = #good, flags = {}}
    if #good == 0 then
        result.flags.none = true
        return result
    end
    local first = good[1]
    result.price, result.source, result.age = first.copper, first.source, first.age
    if first.age and first.age > stale then result.flags.stale = true end
    if #good > 1 and hi / lo > ratio then result.flags.disagree = true end
    if vendor and vendor > 0 and first.copper < vendor then result.flags.belowVendor = true end
    return result
end

--- Summary of many evaluations: {total, priced, none, stale, disagree, belowVendor, worst}.
--- worst lists up to `limit` items with a disagree or belowVendor flag, biggest spread first.
function PC.Summarize(entries, limit)
    local s = {total = 0, priced = 0, none = 0, stale = 0, disagree = 0, belowVendor = 0, worst = {}}
    for _, e in ipairs(entries) do
        s.total = s.total + 1
        local f = e.result.flags
        if f.none then s.none = s.none + 1 else s.priced = s.priced + 1 end
        if f.stale then s.stale = s.stale + 1 end
        if f.disagree then s.disagree = s.disagree + 1 end
        if f.belowVendor then s.belowVendor = s.belowVendor + 1 end
        if f.disagree or f.belowVendor then s.worst[#s.worst + 1] = e end
    end
    table.sort(s.worst, function(a, b)
        if (a.spread or 0) ~= (b.spread or 0) then return (a.spread or 0) > (b.spread or 0) end
        return a.itemId < b.itemId
    end)
    for i = (limit or 5) + 1, #s.worst do s.worst[i] = nil end
    return s
end
