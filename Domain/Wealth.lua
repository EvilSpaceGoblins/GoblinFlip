-- Wealth history: pure logic with no WoW calls. One point per character per UTC day under
-- db.characters[key].wealth = {{day, gold, items}, ...} (day = whole days since the epoch,
-- gold and items in copper). Moving gold between your own characters leaves the account
-- total unchanged, so it never shows up as income.

local _, GF = ...

GF.Domain = GF.Domain or {}
local Wealth = {}
GF.Domain.Wealth = Wealth

Wealth.MAX_DAYS = 365
local DAY = 86400

function Wealth.DayOf(now) return math.floor(now / DAY) end

--- Stores today's point for a character, replacing an earlier point of the same day.
--- A point needs a non-negative whole-copper gold amount; items defaults to 0.
function Wealth.Record(db, key, point, now)
    local gold, items = point.gold, point.items or 0
    if type(gold) ~= "number" or gold < 0 or gold % 1 ~= 0 then return false end
    if type(items) ~= "number" or items < 0 then return false end
    db.characters = db.characters or {}
    local entry = db.characters[key] or {}
    db.characters[key] = entry
    entry.wealth = entry.wealth or {}
    local list, day = entry.wealth, Wealth.DayOf(now)
    local last = list[#list]
    if last and last.day == day then
        last.gold, last.items = gold, math.floor(items)
    else
        list[#list + 1] = {day = day, gold = gold, items = math.floor(items)}
        while #list > Wealth.MAX_DAYS do table.remove(list, 1) end
    end
    return true
end

local function valueOn(list, day)
    -- last point at or before `day`; nil if the character had no data yet
    local found
    for _, p in ipairs(list) do
        if p.day <= day then found = p else break end
    end
    return found
end

--- Account totals for each of the last `days` days, oldest first: {day, gold, items, total}.
--- A character's last known value carries forward until its next point.
function Wealth.Series(db, days, now)
    local today = Wealth.DayOf(now)
    local out = {}
    for day = today - days + 1, today do
        local gold, items, any = 0, 0, false
        for _, entry in pairs(db and db.characters or {}) do
            local p = entry.wealth and valueOn(entry.wealth, day)
            if p then gold, items, any = gold + p.gold, items + p.items, true end
        end
        if any then out[#out + 1] = {day = day, gold = gold, items = items, total = gold + items} end
    end
    return out
end

--- Day-over-day change of the total. Each entry is {day, delta}; the first day has none.
function Wealth.Deltas(series)
    local out = {}
    for i = 2, #series do
        out[#out + 1] = {day = series[i].day, delta = series[i].total - series[i - 1].total}
    end
    return out
end

--- Average daily change, best day, worst day, and the longest run of positive days.
function Wealth.Summary(series)
    local deltas = Wealth.Deltas(series)
    local s = {days = #deltas, sum = 0, streak = 0}
    local run = 0
    for _, d in ipairs(deltas) do
        s.sum = s.sum + d.delta
        if not s.best or d.delta > s.best.delta then s.best = d end
        if not s.worst or d.delta < s.worst.delta then s.worst = d end
        run = d.delta > 0 and run + 1 or 0
        if run > s.streak then s.streak = run end
    end
    s.average = #deltas > 0 and math.floor(s.sum / #deltas) or 0
    return s
end

--- Latest point of every character, richest first: {key, gold, items, total, day}.
function Wealth.PerCharacter(db)
    local out = {}
    for key, entry in pairs(db and db.characters or {}) do
        local p = entry.wealth and entry.wealth[#entry.wealth]
        if p then out[#out + 1] = {key = key, gold = p.gold, items = p.items, total = p.gold + p.items, day = p.day} end
    end
    table.sort(out, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.key < b.key
    end)
    return out
end
