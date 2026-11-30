-- Books every change of your gold to a category. The category comes from what is open at the
-- moment the money changes: a merchant, the mailbox, the auction house, a trade, a quest
-- window, or a repair (RepairAllItems is observed, never called). Read-only.

local _, GF = ...

GF.FlowTracker = {ctx = {}, lastMoney = nil}
local T = GF.FlowTracker

local EVENTS = {
    MERCHANT_SHOW = {"merchant", true}, MERCHANT_CLOSED = {"merchant", false},
    MAIL_SHOW = {"mail", true}, MAIL_CLOSED = {"mail", false},
    TRADE_SHOW = {"trade", true}, TRADE_CLOSED = {"trade", false},
    QUEST_COMPLETE = {"quest", true}, QUEST_FINISHED = {"quest", false},
    AUCTION_HOUSE_SHOW = {"auction", true}, AUCTION_HOUSE_CLOSED = {"auction", false},
}

local function now() return _G.GetTime and _G.GetTime() or 0 end

--- Called on PLAYER_MONEY: books the change since the last known amount.
function T.OnMoney()
    local money = GF.Compat.GetMoney()
    local last = T.lastMoney
    T.lastMoney = money
    if not last or not GF.CharDB then return end
    local delta = money - last
    if delta == 0 then return end
    local ctx = {}
    for k, v in pairs(T.ctx) do ctx[k] = v end
    ctx.repair = T.repairAt ~= nil and now() - T.repairAt < 3
    ctx.auction = ctx.auction or (GF.App and GF.App:IsAuctionHouseOpen())
    local day = GF.Domain.Wealth.DayOf(_G.time and _G.time() or 0)
    GF.Domain.Flow.Add(GF.CharDB, GF.Settings.GetCharacterKey(), day, GF.Domain.Flow.Classify(delta, ctx), delta)
end

local frame = _G.CreateFrame and _G.CreateFrame("Frame")
if frame then
    for event in pairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    for _, event in ipairs({"PLAYER_MONEY", "PLAYER_LOGIN"}) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then T.lastMoney = GF.Compat.GetMoney(); return end
        if event == "PLAYER_MONEY" then
            if not pcall(T.OnMoney) then T.errors = (T.errors or 0) + 1 end
            return
        end
        local e = EVENTS[event]
        if e then T.ctx[e[1]] = e[2] end
    end)
end
if type(_G.hooksecurefunc) == "function" and type(_G.RepairAllItems) == "function" then
    pcall(_G.hooksecurefunc, "RepairAllItems", function() T.repairAt = now() end)
end
