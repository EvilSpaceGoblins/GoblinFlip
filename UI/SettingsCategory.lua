-- Entry in ESC > Options > AddOns. A small canvas panel: buttons into our own window and
-- one toggle. The full settings stay on the Settings page. Every Blizzard call is guarded;
-- the Settings API shape on this client is unverified until tested in game.

local _, GF = ...

GF.UI = GF.UI or {}
local SC = {}
GF.UI.SettingsCategory = SC
local W = GF.UI.Widgets

function SC.Register()
    if SC.registered or not _G.CreateFrame then return end
    local panel = CreateFrame("Frame", "GoblinFlipSettingsPanel")
    panel.name = "GoblinFlip"
    SC.panel = panel

    local title = W.CreateFontString(panel, "GoblinFlip " .. (GF.version or ""), "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    local sub = W.CreateFontString(panel, GF.L["Every copper counts."], "GameFontHighlight")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)

    local open = W.CreateButton(panel, GF.L["Open GoblinFlip"], 180, 26)
    open:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -20)
    open:SetScript("OnClick", function() GF.UI.Open("dashboard") end)
    local settings = W.CreateButton(panel, GF.L["Open settings"], 180, 26)
    settings:SetPoint("LEFT", open, "RIGHT", 12, 0)
    settings:SetScript("OnClick", function() GF.UI.Open("options") end)

    local tip = W.CreateCheckButton(panel, GF.L["Show flip info in item tooltips"])
    tip:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -16)
    tip:SetScript("OnClick", function(self) GF.UI.SetSetting("showFlipTooltip", self:GetChecked() and true or false) end)
    panel:SetScript("OnShow", function()
        local ok, value = pcall(GF.Settings.Get, "showFlipTooltip")
        tip:SetChecked(ok and value == true)
    end)

    local S = _G.Settings
    if type(S) == "table" and S.RegisterCanvasLayoutCategory and S.RegisterAddOnCategory then
        local ok, category = pcall(S.RegisterCanvasLayoutCategory, panel, "GoblinFlip")
        if ok and category then
            pcall(S.RegisterAddOnCategory, category)
            SC.categoryId = category.GetID and category:GetID() or category.ID
            SC.registered = true
        end
    elseif type(_G.InterfaceOptions_AddCategory) == "function" then
        SC.registered = pcall(_G.InterfaceOptions_AddCategory, panel)
    end
end

--- Opens ESC > Options > AddOns > GoblinFlip, or returns false when it is not registered.
function SC.Open()
    local S = _G.Settings
    if SC.registered and SC.categoryId and type(S) == "table" and S.OpenToCategory then
        return pcall(S.OpenToCategory, SC.categoryId)
    elseif SC.registered and type(_G.InterfaceOptionsFrame_OpenToCategory) == "function" then
        return pcall(_G.InterfaceOptionsFrame_OpenToCategory, SC.panel)
    end
    return false
end
