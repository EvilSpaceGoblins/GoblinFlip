-- Shared look: colours and one card builder, so pages stay consistent.

local _, GF = ...

GF.UI = GF.UI or {}
local Theme = {}
GF.UI.Theme = Theme

Theme.colors = {
    cardBg = {0.08, 0.08, 0.10, 0.75},
    good = "|cff55ee55", bad = "|cffee5555", warn = "|cffee9944", muted = "|cff9a9a9a", reset = "|r",
}
Theme.PAD = 8

--- Wraps text in a colour code from Theme.colors.
function Theme.Paint(color, text) return Theme.colors[color] .. text .. Theme.colors.reset end

--- A titled dark panel at x, y (from the parent's top-left). Returns the frame; f.title and
--- f.body (a wrapped text area under the title) are ready to use.
function Theme.Card(parent, x, y, w, h, title)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    f:SetPoint("TOPLEFT", x, y)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    local c = Theme.colors.cardBg
    bg:SetColorTexture(c[1], c[2], c[3], c[4])
    f.title = GF.UI.Widgets.CreateFontString(f, title, "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", Theme.PAD, -6)
    f.body = GF.UI.Widgets.CreateFontString(f, "", "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", Theme.PAD, -24)
    f.body:SetPoint("BOTTOMRIGHT", -Theme.PAD, 6)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    return f
end
