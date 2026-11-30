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
