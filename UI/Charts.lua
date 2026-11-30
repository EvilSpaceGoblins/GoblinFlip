-- Bar charts on plain textures. Layout is pure so it can be tested without a client.

local _, GF = ...

GF.UI = GF.UI or {}
local Charts = {}
GF.UI.Charts = Charts

--- Rectangles for a bar chart inside width x height. Bars rise from the baseline: the bottom
--- when every value is >= 0, otherwise the zero line. Returns {{x, y, w, h, positive}} where
--- y is the bar's bottom edge measured up from the frame bottom and h is always >= 1.
function Charts.Layout(values, width, height)
    local n = #values
    if n == 0 then return {} end
    local lo, hi = 0, 0
    for _, v in ipairs(values) do
        if v < lo then lo = v end
        if v > hi then hi = v end
    end
    local range = hi - lo
    if range == 0 then range = 1 end
    local zeroY = (-lo / range) * height
    local gap = n > 40 and 0 or 1
    local barW = math.max(1, width / n - gap)
    local out = {}
    for i, v in ipairs(values) do
        local h = math.max(1, math.abs(v) / range * height)
        out[i] = {x = (i - 1) * (width / n), w = barW, h = h,
            y = v >= 0 and zeroY or zeroY - h, positive = v >= 0}
    end
    return out
end

--- Draws values into a frame, reusing textures. Green is up, red is down.
function Charts.Draw(frame, values)
    frame.bars = frame.bars or {}
    local rects = Charts.Layout(values, frame:GetWidth(), frame:GetHeight())
    for i, r in ipairs(rects) do
        local tex = frame.bars[i]
        if not tex then
            tex = frame:CreateTexture(nil, "ARTWORK")
            frame.bars[i] = tex
        end
        tex:ClearAllPoints()
        tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", r.x, r.y)
        tex:SetSize(r.w, r.h)
        if r.positive then tex:SetColorTexture(0.30, 0.75, 0.35, 0.9) else tex:SetColorTexture(0.85, 0.30, 0.25, 0.9) end
        tex:Show()
    end
    for i = #rects + 1, #frame.bars do frame.bars[i]:Hide() end
end

--- Calendar heatmap cells for the last `weeks` weeks ending at endDay (whole days since the
--- epoch). deltas = {[day] = change}. Columns are weeks, rows Monday (0) to Sunday (6); the first
--- column starts on a Monday. level is -3..3 by size relative to the largest change shown, 0 for
--- no change, nil for a day without data.
function Charts.Heatmap(deltas, endDay, weeks)
    local endRow = (endDay + 3) % 7              -- day 0 (1970-01-01) was a Thursday
    local firstDay = endDay - endRow - (weeks - 1) * 7
    local maxAbs = 0
    for day = firstDay, endDay do
        local d = deltas[day]
        if d and math.abs(d) > maxAbs then maxAbs = math.abs(d) end
    end
    local cells = {}
    for day = firstDay, endDay do
        local i = day - firstDay
        local d = deltas[day]
        local level
        if d ~= nil then
            level = (d == 0 or maxAbs == 0) and 0 or math.ceil(3 * math.abs(d) / maxAbs)
            if d < 0 then level = -level end
        end
        cells[#cells + 1] = {col = math.floor(i / 7), row = i % 7, day = day, delta = d, level = level}
    end
    return cells
end

--- Widths of horizontal bars scaled to the largest value; every bar with a value is >= 1 wide.
function Charts.HBars(values, maxWidth)
    local hi = 0
    for _, v in ipairs(values) do if v > hi then hi = v end end
    local out = {}
    for i, v in ipairs(values) do
        out[i] = (hi > 0 and v > 0) and math.max(1, math.floor(v / hi * maxWidth)) or 0
    end
    return out
end

local HEAT = {
    [-3] = {0.80, 0.25, 0.22}, [-2] = {0.62, 0.22, 0.22}, [-1] = {0.42, 0.20, 0.22},
    [0] = {0.20, 0.21, 0.25},
    [1] = {0.20, 0.42, 0.26}, [2] = {0.26, 0.60, 0.33}, [3] = {0.36, 0.80, 0.42},
}
local CELL, GAP = 14, 2

--- Draws heatmap cells into a frame (one small frame each, so hovering shows the day).
function Charts.DrawHeatmap(frame, cells, formatMoney)
    frame.cells = frame.cells or {}
    for i, cell in ipairs(cells) do
        local f = frame.cells[i]
        if not f then
            f = CreateFrame("Frame", nil, frame)
            f:SetSize(CELL, CELL)
            f.tex = f:CreateTexture(nil, "ARTWORK")
            f.tex:SetAllPoints()
            f:EnableMouse(true)
            f:SetScript("OnEnter", function(self)
                if not self.info or not _G.GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(_G.date and date("%Y-%m-%d", self.info.day * 86400) or tostring(self.info.day))
                GameTooltip:AddLine(self.info.delta and formatMoney(self.info.delta) or "-")
                GameTooltip:Show()
            end)
            f:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
            frame.cells[i] = f
        end
        f.info = cell
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", frame, "TOPLEFT", cell.col * (CELL + GAP), -cell.row * (CELL + GAP))
        local c = cell.level and HEAT[cell.level] or {0.11, 0.12, 0.15}
        f.tex:SetColorTexture(c[1], c[2], c[3], 1)
        f:Show()
    end
    for i = #cells + 1, #frame.cells do frame.cells[i]:Hide() end
end
