-- Gold flow by category: pure logic with no WoW calls. Every change of your gold is booked to
-- what you were doing at the time (see Adapters/Flow.lua). Stored per character and day under
-- db.characters[key].flow[day][category] = {income = copper, spend = copper}.

local _, GF = ...

GF.Domain = GF.Domain or {}
local Flow = {}
GF.Domain.Flow = Flow

Flow.CATEGORIES = {"auction", "vendor", "repairs", "mail", "quest", "trade", "loot"}
Flow.MAX_DAYS = 400

--- Which category a gold change belongs to. ctx flags: repair, merchant, mail, auction, quest, trade.
--- Repairs win over the merchant, anything unexplained is "loot" (income) or "other" (spending).
function Flow.Classify(delta, ctx)
    ctx = ctx or {}
    if delta < 0 and ctx.repair then return "repairs" end
    if ctx.merchant then return "vendor" end
    if ctx.auction then return "auction" end
    if ctx.mail then return "mail" end
    if ctx.trade then return "trade" end
    if ctx.quest then return "quest" end
    return delta > 0 and "loot" or "other"
end

--- Books a signed change (whole copper, not 0) to a category on a day.
function Flow.Add(db, key, day, category, delta)
    if type(delta) ~= "number" or delta == 0 or delta % 1 ~= 0 then return false end
    db.characters = db.characters or {}
    local entry = db.characters[key] or {}
    db.characters[key] = entry
    entry.flow = entry.flow or {}
    local slot = entry.flow[day] or {}
    entry.flow[day] = slot
    local bucket = slot[category] or {income = 0, spend = 0}
    slot[category] = bucket
    if delta > 0 then bucket.income = bucket.income + delta else bucket.spend = bucket.spend - delta end
    -- drop days older than the window
    local cutoff = day - Flow.MAX_DAYS
    for d in pairs(entry.flow) do if d < cutoff then entry.flow[d] = nil end end
    return true
end

--- Totals over all characters for days fromDay..toDay.
--- Returns {income, spend, net, byCategory = {[cat] = {income, spend}}, topSource, topSpend}
--- where topSource / topSpend are {category, amount} or nil.
function Flow.Summary(db, fromDay, toDay)
    local s = {income = 0, spend = 0, byCategory = {}}
    for _, entry in pairs(db and db.characters or {}) do
        for day, slot in pairs(entry.flow or {}) do
            if day >= fromDay and day <= toDay then
                for category, b in pairs(slot) do
                    local t = s.byCategory[category] or {income = 0, spend = 0}
                    s.byCategory[category] = t
                    t.income, t.spend = t.income + b.income, t.spend + b.spend
                    s.income, s.spend = s.income + b.income, s.spend + b.spend
                end
            end
        end
    end
    s.net = s.income - s.spend
    for category, t in pairs(s.byCategory) do
        if t.income > 0 and (not s.topSource or t.income > s.topSource.amount) then
            s.topSource = {category = category, amount = t.income}
        end
        if t.spend > 0 and (not s.topSpend or t.spend > s.topSpend.amount) then
            s.topSpend = {category = category, amount = t.spend}
        end
    end
    return s
end
