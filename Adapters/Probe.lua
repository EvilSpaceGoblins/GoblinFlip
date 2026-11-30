-- Read-only probe for the crafting work. It reports which profession, bank and
-- price APIs this client exposes. It prints presence and item counts only: no
-- character name, realm or saved data is read or written.

local _, GF = ...

GF.Probe = {}
local Probe = GF.Probe

-- Names to check, not confirmed APIs. Dotted names resolve through tables.
local API_NAMES = {
    "C_TradeSkillUI",
    "C_TradeSkillUI.GetRecipeSchematic",
    "C_TradeSkillUI.GetAllRecipeIDs",
    "GetProfessions",
    "GetProfessionInfo",
    "GetItemCount",
    "GetItemInfo",
    "GetMerchantItemInfo",
    "C_AuctionHouse",
    "C_Container",
    "C_Container.GetContainerNumSlots",
    "C_Container.GetContainerItemInfo",
    "GetContainerNumSlots",
    "GetInboxNumItems",
    "GetInboxItemLink",
    "C_Bank",
    "BANK_CONTAINER",
    "NUM_BANKBAGSLOTS",
    "REAGENTBANK_CONTAINER",
}

-- Price-addon globals to check. Add more only when the owner asks.
local PRICE_ADDON_GLOBALS = {"Auctionator", "TSM_API", "TUJMarketInfo"}

local function present(name)
    local value = _G
    for part in name:gmatch("[^%.]+") do
        if type(value) ~= "table" then return false end
        value = value[part]
    end
    return value ~= nil
end

function Probe.Run(itemId)
    local report = {apis = {}, priceAddons = {}}
    for _, name in ipairs(API_NAMES) do
        report.apis[name] = present(name)
    end
    for _, name in ipairs(PRICE_ADDON_GLOBALS) do
        report.priceAddons[name] = present(name)
    end
    if type(_G.GetProfessions) == "function" then
        local ok, value = pcall(function() return {GetProfessions()} end)
        if ok then report.professions = value else report.professionsError = tostring(value) end
    end
    if itemId and type(_G.GetItemCount) == "function" then
        local okNoBank, noBank = pcall(GetItemCount, itemId, false)
        local okWithBank, withBank = pcall(GetItemCount, itemId, true)
        if okNoBank and okWithBank then report.itemCounts = {noBank = noBank, withBank = withBank} end
    end
    if itemId and type(_G.GetItemInfo) == "function" then
        local ok, sellPrice = pcall(function() return select(11, GetItemInfo(itemId)) end)
        if ok then report.sellPrice = sellPrice end
    end
    return report
end

function Probe.Print(report)
    GF.Util.Print("|cffFFD700GoblinFlip probe|r")
    for _, name in ipairs(API_NAMES) do
        GF.Util.Print(string.format("  %s: %s", name, report.apis[name] and "present" or "missing"))
    end
    for _, name in ipairs(PRICE_ADDON_GLOBALS) do
        GF.Util.Print(string.format("  price addon %s: %s", name, report.priceAddons[name] and "present" or "missing"))
    end
    if report.professions then
        local parts = {}
        for i = 1, 6 do parts[i] = tostring(report.professions[i]) end
        GF.Util.Print("  GetProfessions returned: " .. table.concat(parts, ", "))
    elseif report.professionsError then
        GF.Util.Print("  GetProfessions error: " .. report.professionsError)
    else
        GF.Util.Print("  GetProfessions: unavailable")
    end
    if report.itemCounts then
        GF.Util.Print(string.format("  item count: %s without bank, %s with bank",
            tostring(report.itemCounts.noBank), tostring(report.itemCounts.withBank)))
    end
    if report.sellPrice then
        GF.Util.Print("  vendor sell price (copper): " .. tostring(report.sellPrice))
    end
end
