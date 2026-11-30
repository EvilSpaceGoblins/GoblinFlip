local _, GF = ...
local Window = {}
GF.UI.Standalone = Window
function Window.Create()
    if Window.frame then return Window.frame end
    local UI, Theme = GF.UI, GF.UI.Theme
    local f = CreateFrame("Frame", "GoblinFlipStandalone", UIParent)
    Window.frame = f
    f:SetSize(UI.DESIGN_W, UI.DESIGN_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    Theme.Fill(f, Theme.c.bg)
    Theme.Border(f, Theme.c.border)
    local inner = CreateFrame("Frame", nil, f)
    inner:SetPoint("TOPLEFT", 3, -3)
    inner:SetPoint("BOTTOMRIGHT", -3, 3)
    Theme.Border(inner, Theme.c.borderSoft)
    -- kept for compatibility with code that expects the Blizzard frame fields
    f.TitleText = GF.UI.Widgets.CreateFontString(f, "", "GameFontNormal")
    f.TitleText:Hide()
    f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.CloseButton:SetPoint("TOPRIGHT", -8, -10)
    f.CloseButton:SetFrameLevel(200)
    f:Hide()
    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 1, -1)
    content:SetPoint("BOTTOMRIGHT", -1, 1)
    Window.content = content
    f:SetScript("OnShow", function()
        f:SetScale(math.min(1, (UIParent:GetWidth() - 30) / UI.DESIGN_W, (UIParent:GetHeight() - 30) / UI.DESIGN_H))
        GF.UI.Mount(content)
    end)
    f.CloseButton:SetScript("OnClick", function() f:Hide() end)
    UISpecialFrames = UISpecialFrames or {}
    table.insert(UISpecialFrames, "GoblinFlipStandalone")
    return f
end
function Window.Show()
    Window.Create():Show()
    GF.UI.Mount(Window.content)
end
function Window.Hide() if Window.frame then Window.frame:Hide() end end
function Window.IsVisible() return Window.frame and Window.frame:IsShown() or false end
function Window.Toggle() if Window.IsVisible() then Window.Hide() else Window.Show() end end
function Window.GetFrame() return Window.frame end
