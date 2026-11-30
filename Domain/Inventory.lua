-- Account inventory: pure logic with no WoW calls. Snapshots live under
-- db.characters[charKey].inventory[source] = {counts = {[itemId] = n}, at = time}
-- with source "bags", "bank" or "mail". A source is only replaced when its
-- container was actually seen, so a closed bank keeps its last known contents.

local _, GF = ...

GF.Domain = GF.Domain or {}
local Inv = {}
GF.Domain.Inventory = Inv

Inv.SOURCES = {"bags", "bank", "mail"}

--- Replaces one source of one character. Non-positive and non-integer counts are dropped.
function Inv.Set(db, charKey, source, counts, now)
    db.characters = db.characters or {}
    local entry = db.characters[charKey] or {}
    db.characters[charKey] = entry
    entry.inventory = entry.inventory or {}
    local clean = {}
    for itemId, n in pairs(counts or {}) do
        if type(itemId) == "number" and type(n) == "number" and n > 0 and n % 1 == 0 then
            clean[itemId] = n
        end
    end
    entry.inventory[source] = {counts = clean, at = now}
end

--- itemId -> {total, byChar = {[charKey] = {bags=, bank=, mail=}}} over every character.
function Inv.Totals(db)
    local totals = {}
    for charKey, entry in pairs(db and db.characters or {}) do
        for source, snap in pairs(entry.inventory or {}) do
            for itemId, n in pairs(snap.counts or {}) do
                local t = totals[itemId]
                if not t then t = {total = 0, byChar = {}}; totals[itemId] = t end
                t.total = t.total + n
                local c = t.byChar[charKey]
                if not c then c = {}; t.byChar[charKey] = c end
                c[source] = (c[source] or 0) + n
            end
        end
    end
    return totals
end

--- Where to take `qty` of an item from when `crafterKey` crafts: its own bags, bank and
--- mail first, then other characters (sorted by key). Returns {{charKey, source, qty}}.
function Inv.Allocate(totals, itemId, qty, crafterKey)
    local t = totals[itemId]
    local out = {}
    if not t or qty <= 0 then return out end
    local keys = {}
    for key in pairs(t.byChar) do
        if key ~= crafterKey then keys[#keys + 1] = key end
    end
    table.sort(keys)
    if t.byChar[crafterKey] then table.insert(keys, 1, crafterKey) end
    for _, key in ipairs(keys) do
        for _, source in ipairs(Inv.SOURCES) do
            local have = t.byChar[key][source] or 0
            local take = math.min(have, qty)
            if take > 0 then
                out[#out + 1] = {charKey = key, source = source, qty = take}
                qty = qty - take
            end
        end
        if qty == 0 then break end
    end
    return out
end

--- Everything owned on the account worth selling, best value first. ctx supplies
--- ahUnit(itemId), npcSell(itemId) and ahCutPercent; a missing price is never zero.
function Inv.SellList(totals, ctx)
    local PS = GF.Domain.PriceSource
    local rows = {}
    for itemId, t in pairs(totals) do
        local ah = ctx.ahUnit(itemId)
        if ah then ah = PS.SellToAH(ah, ctx.ahCutPercent) end
        local npc = ctx.npcSell(itemId)
        local unit, route
        if ah and npc then
            unit, route = math.max(ah, npc), ah >= npc and "AH" or "NPC"
        elseif ah then
            unit, route = ah, "AH"
        elseif npc then
            unit, route = npc, "NPC"
        end
        if unit and unit > 0 then
            rows[#rows + 1] = {itemId = itemId, qty = t.total, unit = unit, value = unit * t.total,
                route = route, byChar = t.byChar}
        end
    end
    table.sort(rows, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.itemId < b.itemId
    end)
    return rows
end
