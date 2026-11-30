-- Character overview and account link: pure logic with no WoW calls. Works on
-- db.characters[key] = {recipes, inventory = {source = {counts, at}}, wealth = {{day,gold,items}}}.

local _, GF = ...

GF.Domain = GF.Domain or {}
local Chars = {}
GF.Domain.Characters = Chars

local SOURCES = {bags = true, bank = true, mail = true}

--- One row per character, richest first. lastSeen is the newest of any data point (epoch s).
function Chars.Summary(db)
    local rows = {}
    for key, entry in pairs(db and db.characters or {}) do
        local row = {key = key, linked = entry.linked == true, gold = 0, items = 0, recipes = 0, ages = {}}
        local last = entry.wealth and entry.wealth[#entry.wealth]
        if last then row.gold, row.items = last.gold, last.items; row.lastSeen = last.day * 86400 end
        for _ in pairs(entry.recipes or {}) do row.recipes = row.recipes + 1 end
        for source, snap in pairs(entry.inventory or {}) do
            row.ages[source] = snap.at
            if snap.at and (not row.lastSeen or snap.at > row.lastSeen) then row.lastSeen = snap.at end
        end
        row.total = row.gold + row.items
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.key < b.key
    end)
    return rows
end

--- Removes a character's data. Returns false if it does not exist.
function Chars.Forget(db, key)
    if not (db and db.characters and db.characters[key]) then return false end
    db.characters[key] = nil
    return true
end

local function checksum(text)
    local sum = 0
    for i = 1, #text do sum = (sum * 31 + text:byte(i)) % 1000003 end
    return sum
end

local function validKey(key) return type(key) == "string" and #key > 0 and #key <= 80 and not key:find("[|~;,:]") end

--- Text for the other account: "GF1~C|key~W|d,g,i;...~I|src|at|id:n,...~K|checksum".
--- Recipes are not included, only wealth history and inventory.
function Chars.Export(db)
    local parts = {"GF1"}
    local keys = {}
    for key in pairs(db and db.characters or {}) do if validKey(key) then keys[#keys + 1] = key end end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local entry = db.characters[key]
        parts[#parts + 1] = "C|" .. key
        local w = {}
        for _, p in ipairs(entry.wealth or {}) do w[#w + 1] = string.format("%d,%d,%d", p.day, p.gold, p.items) end
        if #w > 0 then parts[#parts + 1] = "W|" .. table.concat(w, ";") end
        for _, source in ipairs({"bags", "bank", "mail"}) do
            local snap = entry.inventory and entry.inventory[source]
            if snap then
                local items, ids = {}, {}
                for id in pairs(snap.counts) do ids[#ids + 1] = id end
                table.sort(ids)
                for _, id in ipairs(ids) do items[#items + 1] = string.format("%d:%d", id, snap.counts[id]) end
                parts[#parts + 1] = string.format("I|%s|%d|%s", source, snap.at or 0, table.concat(items, ","))
            end
        end
    end
    local body = table.concat(parts, "~")
    return body .. "~K|" .. checksum(body)
end

local function whole(text)
    local n = tonumber(text)
    if n and n >= 0 and n % 1 == 0 then return n end
end

--- Parses export text without touching the database. Returns chars or nil, reason.
local function parse(text)
    if type(text) ~= "string" then return nil, "empty" end
    text = text:gsub("%s+", "")
    local body, sum = text:match("^(.*)~K|(%d+)$")
    if not body or whole(sum) ~= checksum(body) then return nil, "checksum" end
    local fields = {}
    for field in (body .. "~"):gmatch("([^~]*)~") do fields[#fields + 1] = field end
    if fields[1] ~= "GF1" then return nil, "version" end
    local chars, current = {}, nil
    for i = 2, #fields do
        local kind, rest = fields[i]:match("^(%a)|(.*)$")
        if kind == "C" then
            if not validKey(rest) then return nil, "key" end
            current = {key = rest, wealth = {}, inventory = {}}
            chars[#chars + 1] = current
        elseif not current then
            return nil, "order"
        elseif kind == "W" then
            for day, gold, items in rest:gmatch("(%d+),(%d+),(%d+);?") do
                current.wealth[#current.wealth + 1] = {day = whole(day), gold = whole(gold), items = whole(items)}
            end
        elseif kind == "I" then
            local source, at, list = rest:match("^(%a+)|(%d+)|(.*)$")
            if not SOURCES[source or ""] then return nil, "source" end
            local counts = {}
            for id, n in list:gmatch("(%d+):(%d+),?") do
                if tonumber(n) > 0 then counts[tonumber(id)] = tonumber(n) end
            end
            current.inventory[source] = {counts = counts, at = whole(at)}
        else
            return nil, "field"
        end
    end
    return chars
end

--- Merges export text into db. A known character keeps its own data; only wealth days it
--- lacks and inventory sources that are newer are taken. Returns {added, updated} or false, reason.
function Chars.Import(db, text)
    local chars, reason = parse(text)
    if not chars then return false, reason end
    db.characters = db.characters or {}
    local added, updated = 0, 0
    for _, c in ipairs(chars) do
        local entry = db.characters[c.key]
        if not entry then
            entry = {linked = true, wealth = c.wealth, inventory = c.inventory}
            db.characters[c.key] = entry
            added = added + 1
        else
            local changed = false
            entry.wealth = entry.wealth or {}
            local have = {}
            for _, p in ipairs(entry.wealth) do have[p.day] = true end
            for _, p in ipairs(c.wealth) do
                if not have[p.day] then entry.wealth[#entry.wealth + 1] = p; changed = true end
            end
            table.sort(entry.wealth, function(a, b) return a.day < b.day end)
            entry.inventory = entry.inventory or {}
            for source, snap in pairs(c.inventory) do
                local mine = entry.inventory[source]
                if not mine or (mine.at or 0) < (snap.at or 0) then entry.inventory[source] = snap; changed = true end
            end
            if changed then updated = updated + 1 end
        end
    end
    return {added = added, updated = updated}
end
