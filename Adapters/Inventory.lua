-- Reads this character's bags, bank and mailbox into the account inventory.
-- Read-only: nothing is moved, taken or sent. Every WoW call is guarded and the
-- container API shape is unverified until the in-game probe confirms it.
-- Bank and mail are only rewritten while their window is open.

local _, GF = ...

GF.Inventory = {bankOpen = false}
local Inv = GF.Inventory

local function num(name, default) return type(_G[name]) == "number" and _G[name] or default end

local function slotCount(bag)
    local c = _G.C_Container
    local fn = (c and c.GetContainerNumSlots) or _G.GetContainerNumSlots
    if type(fn) ~= "function" then return 0 end
    local ok, n = pcall(fn, bag)
    return (ok and type(n) == "number") and n or 0
end

--- itemId, count of one slot, or nil.
local function slotItem(bag, slot)
    local c = _G.C_Container
    if c and c.GetContainerItemInfo then
        local ok, info = pcall(c.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" and info.itemID then return info.itemID, info.stackCount or 1 end
        return nil
    end
    if type(_G.GetContainerItemInfo) == "function" then
        local ok, _, count, _, _, _, _, link = pcall(_G.GetContainerItemInfo, bag, slot)
        local id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then return id, count or 1 end
    end
end

local function scanBags(list)
    local counts = {}
    for _, bag in ipairs(list) do
        for slot = 1, slotCount(bag) do
            local id, n = slotItem(bag, slot)
            if id then counts[id] = (counts[id] or 0) + n end
        end
    end
    return counts
end

local function bagList()
    local list = {}
    for bag = 0, num("NUM_TOTAL_EQUIPPED_BAG_SLOTS", num("NUM_BAG_SLOTS", 4)) do list[#list + 1] = bag end
    return list
end

local function bankList()
    local first = num("NUM_TOTAL_EQUIPPED_BAG_SLOTS", num("NUM_BAG_SLOTS", 4)) + 1
    local list = {num("BANK_CONTAINER", -1)}
    for bag = first, first + num("NUM_BANKBAGSLOTS", 7) - 1 do list[#list + 1] = bag end
    if _G.REAGENTBANK_CONTAINER then list[#list + 1] = _G.REAGENTBANK_CONTAINER end
    return list
end

local function mailCounts()
    local counts = {}
    if type(_G.GetInboxNumItems) ~= "function" or type(_G.GetInboxItemLink) ~= "function" then return counts end
    local okN, n = pcall(_G.GetInboxNumItems)
    if not okN or type(n) ~= "number" then return counts end
    for i = 1, n do
        for a = 1, num("ATTACHMENTS_MAX_RECEIVE", 16) do
            local okL, link = pcall(_G.GetInboxItemLink, i, a)
            local id = okL and type(link) == "string" and tonumber(link:match("item:(%d+)"))
            if id then
                local qty = 1
                if type(_G.GetInboxItem) == "function" then
                    local ok, _, _, c, d = pcall(_G.GetInboxItem, i, a)
                    if ok then qty = (type(d) == "number" and d) or (type(c) == "number" and c) or 1 end
                end
                counts[id] = (counts[id] or 0) + qty
            end
        end
    end
    return counts
end

--- Counts of everything in this character's bags right now.
function Inv.BagCounts() return scanBags(bagList()) end

function Inv.Scan(source)
    if not GF.CharDB then return end
    local counts
    if source == "bags" then counts = scanBags(bagList())
    elseif source == "bank" then counts = scanBags(bankList())
    elseif source == "mail" then counts = mailCounts()
    else return end
    GF.Domain.Inventory.Set(GF.CharDB, GF.Settings.GetCharacterKey(), source, counts, _G.time and _G.time() or 0)
end

--- Bank window state: scan on open, mark closed afterwards.
function Inv.SetBankOpen(open)
    Inv.bankOpen = open
    if open then Inv.Scan("bank") end
end

local BANKER = _G.Enum and _G.Enum.PlayerInteractionType and _G.Enum.PlayerInteractionType.Banker

local function onEvent(_, event, arg)
    if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_LOGIN" then
        Inv.Scan("bags")
        if Inv.bankOpen then Inv.Scan("bank") end
    elseif event == "BANKFRAME_OPENED" then Inv.SetBankOpen(true)
    elseif event == "BANKFRAME_CLOSED" then Inv.SetBankOpen(false)
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and BANKER and arg == BANKER then Inv.SetBankOpen(true)
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and BANKER and arg == BANKER then Inv.SetBankOpen(false)
    elseif event == "MAIL_INBOX_UPDATE" then Inv.Scan("mail")
    end
end

local frame = _G.CreateFrame and _G.CreateFrame("Frame")
if frame then
    for _, event in ipairs({"PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "MAIL_INBOX_UPDATE"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(...)
        if not pcall(onEvent, ...) then Inv.errors = (Inv.errors or 0) + 1 end
    end)
end
