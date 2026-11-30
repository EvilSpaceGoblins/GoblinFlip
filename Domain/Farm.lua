-- Farm sessions: pure logic with no WoW calls. A session records the bags at the start;
-- items gained are what the bags hold above that baseline (items spent or sold never count
-- as negative loot). Gold is the money change since the start. Prices and craft uses come
-- from a context, and a missing price is never zero.

local _, GF = ...

GF.Domain = GF.Domain or {}
local Farm = {}
GF.Domain.Farm = Farm

Farm.MAX_SESSIONS = 200

function Farm.Start(name, now, baselineCounts, money)
    return {
        name = (name and name ~= "") and name or "Farm",
        startedAt = now, endedAt = nil,
        baseline = baselineCounts or {}, startMoney = money or 0,
        items = {}, gold = 0,
    }
end

--- Applies the current bags and money to a running session.
function Farm.Update(session, counts, money)
    local items = {}
    for itemId, n in pairs(counts) do
        local gained = n - (session.baseline[itemId] or 0)
        if gained > 0 then items[itemId] = gained end
    end
    session.items = items
    session.gold = money - session.startMoney
end

function Farm.Elapsed(session, now)
    return math.max(0, (session.endedAt or now) - session.startedAt)
end

function Farm.PerHour(copper, seconds)
    if seconds < 1 then return 0 end
    return math.floor(copper * 3600 / seconds)
end

--- Values the loot at its best use. ctx: ahUnit(id), npcSell(id), ahCutPercent and
--- craftUnit(id) -> unitValue, recipeId, recipeName (or nil): what one unit is worth when
--- crafted into a product. Rows: {itemId, qty, rawUnit, rawValue, bestUnit, bestValue, use,
--- recipeId, recipeName}. Totals: gold, rawTotal, bestTotal, total (gold + best use).
--- ponytail: one looted item at a time; mixed loot feeding one recipe is not combined.
function Farm.Value(session, ctx)
    local PS = GF.Domain.PriceSource
    local rows, raw, best = {}, 0, 0
    for itemId, qty in pairs(session.items) do
        local ah = ctx.ahUnit(itemId)
        if ah then ah = PS.SellToAH(ah, ctx.ahCutPercent) end
        local npc = ctx.npcSell(itemId)
        local rawUnit = (ah or npc) and math.max(ah or 0, npc or 0) or nil
        local row = {itemId = itemId, qty = qty, rawUnit = rawUnit, rawValue = rawUnit and rawUnit * qty or nil,
            use = rawUnit and "sell" or "unpriced"}
        local craftUnit, recipeId, recipeName = ctx.craftUnit(itemId)
        if craftUnit and (not rawUnit or craftUnit > rawUnit) then
            row.use, row.recipeId, row.recipeName, row.bestUnit = "craft", recipeId, recipeName, craftUnit
        else
            row.bestUnit = rawUnit
        end
        row.bestValue = row.bestUnit and row.bestUnit * qty or nil
        raw = raw + (row.rawValue or 0)
        best = best + (row.bestValue or 0)
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if (a.bestValue or 0) ~= (b.bestValue or 0) then return (a.bestValue or 0) > (b.bestValue or 0) end
        return a.itemId < b.itemId
    end)
    return {rows = rows, gold = session.gold, rawTotal = raw, bestTotal = best, total = session.gold + best}
end

--- Closes a session and keeps its result for ranking. Returns false if already ended.
function Farm.Stop(db, session, valuation, now)
    if session.endedAt then return false end
    session.endedAt = now
    session.baseline = nil
    local seconds = Farm.Elapsed(session, now)
    -- keep the loot lines so a saved session can show what it dropped
    session.loot = {}
    for i, r in ipairs(valuation.rows or {}) do
        if i > 20 then break end
        session.loot[i] = {itemId = r.itemId, qty = r.qty, use = r.use, recipeName = r.recipeName, bestValue = r.bestValue}
    end
    session.result = {gold = valuation.gold, bestTotal = valuation.bestTotal, rawTotal = valuation.rawTotal,
        total = valuation.total, seconds = seconds, perHour = Farm.PerHour(valuation.total, seconds)}
    db.sessions = db.sessions or {}
    table.insert(db.sessions, 1, session)
    while #db.sessions > Farm.MAX_SESSIONS do table.remove(db.sessions) end
    return true
end

--- Sessions grouped by name: runs, hours and value per hour over all runs, best first.
function Farm.Rank(sessions)
    local by, out = {}, {}
    for _, s in ipairs(sessions or {}) do
        local r = s.result
        if r and r.seconds > 0 then
            local g = by[s.name]
            if not g then g = {name = s.name, runs = 0, seconds = 0, total = 0}; by[s.name] = g; out[#out + 1] = g end
            g.runs, g.seconds, g.total = g.runs + 1, g.seconds + r.seconds, g.total + r.total
        end
    end
    for _, g in ipairs(out) do g.perHour = Farm.PerHour(g.total, g.seconds) end
    table.sort(out, function(a, b)
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return a.name < b.name
    end)
    return out
end
