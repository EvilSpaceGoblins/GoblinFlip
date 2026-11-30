-- Records wealth points at login, logout and (throttled) when gold changes.
-- Read-only: it only calls GetMoney through App:RecordWealth.

local _, GF = ...

GF.WealthTracker = {lastAt = 0}
local T = GF.WealthTracker
local THROTTLE = 300

local function record(force)
    local now = _G.GetTime and _G.GetTime() or 0
    if not force and now - T.lastAt < THROTTLE then return end
    T.lastAt = now
    if GF.App and GF.App.RecordWealth then GF.App:RecordWealth() end
end

local frame = _G.CreateFrame and _G.CreateFrame("Frame")
if frame then
    for _, event in ipairs({"PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_MONEY"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        -- login waits for the inventory scan; logout is the last chance to save today's point
        if not pcall(record, event == "PLAYER_LOGOUT") then T.errors = (T.errors or 0) + 1 end
    end)
end
