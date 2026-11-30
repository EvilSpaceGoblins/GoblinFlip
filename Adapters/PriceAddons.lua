-- Optional price addons. Each source is used only when its addon is installed and answers;
-- nothing depends on them and a failing call just returns nil. Both are read-only.
-- Auctionator: Auctionator.API.v1.GetAuctionPriceByItemID / GetAuctionAgeByItemID.
-- TSM: TSM_API.GetCustomPriceValue(source, "i:<id>"). The TSM call is unverified on this
-- client until /gf pricecheck shows a reading.

local _, GF = ...

GF.PriceAddons = {}
local PA = GF.PriceAddons
local CALLER = "GoblinFlip"

local function auctionatorApi()
    local a = _G.Auctionator
    local api = type(a) == "table" and a.API and a.API.v1
    if type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" then return api end
end

local function tsmApi()
    local t = _G.TSM_API
    if type(t) == "table" and type(t.GetCustomPriceValue) == "function" then return t end
end

function PA.Installed()
    return {auctionator = auctionatorApi() ~= nil, tsm = tsmApi() ~= nil}
end

--- Copper and age in seconds (nil when unknown), or nil.
function PA.Auctionator(itemId)
    local api = auctionatorApi()
    if not api then return nil end
    local ok, copper = pcall(api.GetAuctionPriceByItemID, CALLER, itemId)
    if not ok or type(copper) ~= "number" or copper <= 0 then return nil end
    local age
    if type(api.GetAuctionAgeByItemID) == "function" then
        local okAge, days = pcall(api.GetAuctionAgeByItemID, CALLER, itemId)
        if okAge and type(days) == "number" then age = days * 86400 end
    end
    return math.floor(copper), age
end

function PA.TSM(itemId)
    local api = tsmApi()
    if not api then return nil end
    local ok, copper = pcall(api.GetCustomPriceValue, "DBMarket", "i:" .. tostring(itemId))
    if not ok or type(copper) ~= "number" or copper <= 0 then return nil end
    return math.floor(copper)
end
