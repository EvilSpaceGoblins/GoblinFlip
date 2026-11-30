-- Small movable farm HUD: elapsed time, gold per hour, value per hour and the best use of
-- the top loot item. Numbers come from App:GetFarmStatus(); this file only renders.

local _, GF = ...

GF.UI = GF.UI or {}
local HUD, W = {}, GF.UI.Widgets
GF.UI.FarmHUD = HUD

local function money(copper) return GF.Util.FormatMoney(copper) end

local function clock(seconds)
    seconds = math.floor(seconds)
    return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

local function itemName(itemId)
    local ok, name = pcall(function() return select(1, GetItemInfo(itemId)) end)
    return (ok and type(name) == "string") and name or ("#" .. tostring(itemId))
end

--- HUD lines from a farm status; separate so tests need no client.
function HUD.Format(status)
    if not status then return {GF.L["No farm session is running."], "", "", ""} end
    local v = status.value
    local top = v.rows[1]
    local best = GF.L["No loot yet."]
    if top then
        best = string.format("%s x%d: %s", itemName(top.itemId), top.qty,
            top.use == "craft" and (GF.L["craft"] .. " " .. (top.recipeName or "")) or GF.L["sell"])
    end
    return {
        string.format("%s   %s", status.session.name, clock(status.seconds)),
        string.format("%s: %s / h", GF.L["Gold"], money(status.goldPerHour)),
        string.format("%s: %s / h", GF.L["Total value"], money(status.perHour)),
        best,
    }
end

function HUD.Refresh()
    if not HUD.frame or not HUD.frame:IsShown() then return end
    local lines = HUD.Format(GF.App:GetFarmStatus())
    for i, fs in ipairs(HUD.lines) do fs:SetText(lines[i] or "") end
end

function HUD.Create()
    if HUD.frame then return HUD.frame end
    local f = CreateFrame("Frame", "GoblinFlipFarmHUD", UIParent)
    HUD.frame = f
    f:SetSize(260, 96)
    f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local ok, point, _, relPoint, x, y = pcall(self.GetPoint, self)
        if ok and point then GF.App:FarmDB().hudPos = {point = point, relPoint = relPoint, x = x, y = y} end
    end)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.8)
    HUD.lines = {}
    for i = 1, 4 do
        local fs = W.CreateFontString(f, "", i == 1 and "GameFontNormal" or "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 8, -6 - (i - 1) * 16)
        fs:SetPoint("TOPRIGHT", -8, -6 - (i - 1) * 16)
        fs:SetJustifyH("LEFT")
        HUD.lines[i] = fs
    end
    local stop = W.CreateButton(f, GF.L["Stop"], 60, 18)
    stop:SetPoint("BOTTOMRIGHT", -6, 6)
    stop:SetScript("OnClick", function() GF.UI.Action(GF.App.FarmStop, GF.App) end)
    f:SetScript("OnUpdate", function(self, elapsed)
        self.t = (self.t or 0) + elapsed
        if self.t >= 1 then self.t = 0; pcall(HUD.Refresh) end
    end)
    local pos = GF.App:FarmDB().hudPos
    if pos then
        f:ClearAllPoints()
        pcall(f.SetPoint, f, pos.point, UIParent, pos.relPoint, pos.x, pos.y)
    end
    f:Hide()
    return f
end

function HUD.Show() HUD.Create():Show(); HUD.Refresh() end
function HUD.Hide() if HUD.frame then HUD.frame:Hide() end end
function HUD.Toggle() if HUD.frame and HUD.frame:IsShown() then HUD.Hide() else HUD.Show() end end
