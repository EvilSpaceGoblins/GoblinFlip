-- Shared look: one palette and a few surface builders (flat panels, borders, nav buttons, chips).
-- Only plain textures and fonts are used, so it works on any client without backdrop templates.
-- Behaviour widgets (close button, edit boxes, scroll frames, dropdowns) keep Blizzard templates.

local _, GF = ...

GF.UI = GF.UI or {}
local Theme = {}
GF.UI.Theme = Theme

Theme.c = {
    bg = {0.055, 0.040, 0.030, 0.98},
    panel = {0.095, 0.072, 0.052, 0.95},
    panelRaised = {0.125, 0.095, 0.066, 0.95},
    border = {0.42, 0.31, 0.14, 1},
    borderSoft = {0.24, 0.18, 0.10, 1},
    accent = {0.96, 0.76, 0.32, 1},
    accentDim = {0.96, 0.76, 0.32, 0.16},
    hover = {1, 0.9, 0.7, 0.07},
    text = {0.93, 0.89, 0.80},
    muted = {0.62, 0.55, 0.44},
}

-- Inline colour codes for text.
Theme.colors = {
    good = "|cff55ee55", bad = "|cffee5555", warn = "|cffee9944", muted = "|cffa08c70", accent = "|cfff5c252",
    text = "|cffece3cc", reset = "|r",
}
Theme.PAD = 10

--- Wraps text in a colour code from Theme.colors.
function Theme.Paint(color, text) return Theme.colors[color] .. tostring(text) .. Theme.colors.reset end

local function rgba(tex, c) tex:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end

--- Solid background filling a frame. Returns the texture.
function Theme.Fill(frame, color, layer)
    local tex = frame:CreateTexture(nil, layer or "BACKGROUND")
    tex:SetAllPoints()
    rgba(tex, color)
    return tex
end

--- One-pixel border drawn with four textures just inside the frame.
function Theme.Border(frame, color)
    color = color or Theme.c.border
    local function line(p1, p2, w, h)
        local t = frame:CreateTexture(nil, "BORDER")
        rgba(t, color)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    line("TOPLEFT", "TOPRIGHT", nil, 1)
    line("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    line("TOPLEFT", "BOTTOMLEFT", 1, nil)
    line("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
end

--- Panel look for an existing frame: raised background and a soft border.
function Theme.Panel(frame)
    Theme.Fill(frame, Theme.c.panel)
    Theme.Border(frame, Theme.c.borderSoft)
    return frame
end

--- A bordered panel with a small muted title. f.title is the title; f.body is a wrapped text area.
function Theme.Card(parent, x, y, w, h, title)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    f:SetPoint("TOPLEFT", x, y)
    Theme.Fill(f, Theme.c.panel)
    Theme.Border(f)
    f.title = GF.UI.Widgets.CreateFontString(f, title or "", "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", Theme.PAD, -8)
    f.title:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    f.body = GF.UI.Widgets.CreateFontString(f, "", "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", Theme.PAD, -28)
    f.body:SetPoint("BOTTOMRIGHT", -Theme.PAD, 8)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    return f
end

--- A card with a large value line (f.value) and a small line under it (f.sub).
function Theme.Tile(parent, x, y, w, h, title)
    local f = Theme.Card(parent, x, y, w, h, title)
    f.value = GF.UI.Widgets.CreateFontString(f, "", "GameFontNormalHuge")
    f.value:SetPoint("TOPLEFT", Theme.PAD, -26)
    f.value:SetTextColor(Theme.c.text[1], Theme.c.text[2], Theme.c.text[3])
    f.sub = GF.UI.Widgets.CreateFontString(f, "", "GameFontHighlightSmall")
    f.sub:SetPoint("TOPLEFT", Theme.PAD, -56)
    f.sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    return f
end

--- Marks a nav button or chip active (gold accent) or not.
function Theme.SetActive(button, active)
    button.active = active == true
    if button.accentBar then button.accentBar:SetShown(button.active) end
    if button.activeBg then button.activeBg:SetShown(button.active) end
    local c = button.active and Theme.c.accent or Theme.c.text
    button.label:SetTextColor(c[1], c[2], c[3])
end

local function flatButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.hover = b:CreateTexture(nil, "BACKGROUND")
    b.hover:SetAllPoints()
    rgba(b.hover, Theme.c.hover)
    b.hover:Hide()
    b.activeBg = b:CreateTexture(nil, "BACKGROUND")
    b.activeBg:SetAllPoints()
    rgba(b.activeBg, Theme.c.accentDim)
    b.activeBg:Hide()
    b.label = GF.UI.Widgets.CreateFontString(b, text, "GameFontHighlight")
    b:SetScript("OnEnter", function(self) self.hover:Show() end)
    b:SetScript("OnLeave", function(self) self.hover:Hide() end)
    b.SetLabel = function(self, t) self.label:SetText(t) end
    return b
end

--- Left navigation entry: label on the left, gold bar on the left edge when active.
function Theme.NavButton(parent, text, w, h)
    local b = flatButton(parent, text, w, h)
    b.label:SetPoint("LEFT", 18, 0)
    b.accentBar = b:CreateTexture(nil, "ARTWORK")
    rgba(b.accentBar, Theme.c.accent)
    b.accentBar:SetWidth(3)
    b.accentBar:SetPoint("TOPLEFT")
    b.accentBar:SetPoint("BOTTOMLEFT")
    b.accentBar:Hide()
    return b
end

--- Small centred toggle such as the 7d / 30d range chips.
function Theme.Chip(parent, text, w, h)
    local b = flatButton(parent, text, w, h or 22)
    b.label:SetPoint("CENTER")
    Theme.Border(b)
    return b
end

--- Sunset banner built from coloured slices (no art files): dark at the edges, a warm glow
--- toward the right, brighter at the bottom. Returns the banner frame.
function Theme.Banner(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    local slices = 44
    local sw = w / slices
    for i = 1, slices do
        local x = (i - 0.5) / slices
        local glow = math.exp(-((x - 0.66) / 0.24) ^ 2)
        local top = f:CreateTexture(nil, "BACKGROUND")
        top:SetPoint("TOPLEFT", (i - 1) * sw, 0)
        top:SetSize(sw + 0.5, h * 0.5)
        top:SetColorTexture(0.07 + 0.30 * glow, 0.05 + 0.13 * glow, 0.04 + 0.05 * glow, 1)
        local bottom = f:CreateTexture(nil, "BACKGROUND")
        bottom:SetPoint("BOTTOMLEFT", (i - 1) * sw, 0)
        bottom:SetSize(sw + 0.5, h * 0.5)
        bottom:SetColorTexture(0.09 + 0.62 * glow, 0.06 + 0.30 * glow, 0.04 + 0.10 * glow, 1)
    end
    return f
end

--- A section heading: gold text with a thin line running to the right edge of `width`.
function Theme.Heading(parent, text, x, y, width)
    local fs = GF.UI.Widgets.CreateFontString(parent, text, "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    local line = parent:CreateTexture(nil, "ARTWORK")
    rgba(line, Theme.c.borderSoft)
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 10, 0)
    line:SetPoint("RIGHT", parent, "LEFT", x + width, 0)
    return fs
end

--- Top tab: icon, label, gold underline and tint when active.
function Theme.TabButton(parent, text, icon, w, h)
    local b = flatButton(parent, text, w, h)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.icon:SetPoint("LEFT", 12, 0)
    b.icon:SetTexture(icon)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    Theme.Border(b, Theme.c.borderSoft)
    b.accentBar = b:CreateTexture(nil, "OVERLAY")
    rgba(b.accentBar, Theme.c.accent)
    b.accentBar:SetHeight(3)
    b.accentBar:SetPoint("BOTTOMLEFT")
    b.accentBar:SetPoint("BOTTOMRIGHT")
    b.accentBar:Hide()
    return b
end
