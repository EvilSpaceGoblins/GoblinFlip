-- Marks the running farm session dirty when bags or money change. The valuation itself
-- happens in App:GetFarmStatus, which the HUD and page call.

local _, GF = ...

local frame = _G.CreateFrame and _G.CreateFrame("Frame")
if frame then
    for _, event in ipairs({"BAG_UPDATE_DELAYED", "PLAYER_MONEY"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function()
        if GF.App then GF.App.farmDirty = true end
    end)
end
