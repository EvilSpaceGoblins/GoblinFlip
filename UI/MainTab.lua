local _, GF = ...
local Tab = {tabId = "GoblinFlipMainTab"}
GF.UI.MainTab = Tab
function Tab.Create()
    if Tab.attached then return Tab.frame end
    local lib = LibStub:GetLibrary("LibAHTab-1-0", true)
    if not lib or not AuctionHouseFrame or not AuctionHouseFrame.Tabs or #AuctionHouseFrame.Tabs == 0 then return end
    local frame = Tab.frame or CreateFrame("Frame", "GoblinFlipMainTabFrame", AuctionHouseFrame)
    Tab.frame = frame
    frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 0, -60)
    frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -5, 35)
    frame:Hide()
    frame:SetScript("OnShow", function() GF.UI.Mount(frame) end)
    local ok, err = pcall(lib.CreateTab, lib, Tab.tabId, frame, "GoblinFlip", "GoblinFlip")
    if not ok then GF.Util.Print("AH tab: " .. tostring(err)); return end
    Tab.attached = true
    Tab.CreateButton()
    return frame
end

--- Scan button on the auction house frame itself, visible on every AH tab. Hover shows how
--- old the latest data is.
function Tab.CreateButton()
    if Tab.button or not AuctionHouseFrame then return end
    local b = CreateFrame("Button", "GoblinFlipAHScanButton", AuctionHouseFrame, "UIPanelButtonTemplate")
    b:SetSize(120, 22)
    b:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -30, -3)
    b:SetText(GF.L["GoblinFlip scan"])
    b:SetScript("OnClick", function() GF.UI.Action(GF.App.RequestScan, GF.App) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        local at = GF.App.lastScanAt
        local age = (at and at > 0) and string.format(GF.L["Latest data: %d min old"], math.floor((GF.App:Now() - at) / 60))
            or GF.L["No scan yet"]
        GameTooltip:SetText(age)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Tab.button = b
    -- The frame's own show and hide are the most reliable open and close signals.
    if AuctionHouseFrame.HookScript then
        AuctionHouseFrame:HookScript("OnShow", function() GF.App.ahOpen = true; GF.UI.Notify("ah_state") end)
        AuctionHouseFrame:HookScript("OnHide", function() GF.App.ahOpen = false; GF.UI.Notify("ah_state") end)
    end
end

function Tab.RefreshButton(open, running)
    if Tab.button then Tab.button:SetEnabled(open and not running) end
end
function Tab.Show()
    if not Tab.Create() then return GF.UI.Standalone.Show() end
    LibStub:GetLibrary("LibAHTab-1-0"):SetSelected(Tab.tabId)
end
function Tab.IsCreated() return Tab.attached == true end
function Tab.GetFrame() return Tab.frame end
GF.UI.AttachToAuctionHouse = Tab.Create
