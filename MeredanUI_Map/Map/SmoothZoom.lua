-- Smooth zoom for mUI's world map canvas (Map/WorldMap.lua): Blizzard's wheel jumps between a few
-- fixed zoom levels and re-lays every pin on each frame of the ease. Here each wheel tick multiplies
-- the scale, the point under the cursor stays put, ticks in a row add up, and the ease runs on
-- log scale. Pins and layers get their re-scale once, when the zoom has settled (WorldMap.lua skips
-- them while map.muiZoomAnimating). Only our own canvas, never WorldMapFrame.
local ns = MeredanUI_NS
if not (ns and ns.ModuleLoaded) then return end

local STEP = 1.25        -- scale factor per wheel tick
local DURATION = 0.2     -- seconds the ease takes after the last tick

local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function ns.AttachSmoothZoom(map)
    local sc = map.ScrollContainer
    if not (sc and sc.InstantPanAndZoom and sc.CalculateScrollExtentsAtScale) then return end
    local driver = CreateFrame("Frame", nil, map)
    local anim -- { from, goal, start, px, py, ox, oy }

    -- center (normalized) that keeps map point px, py under the cursor offset ox, oy at scale s
    local function Center(s)
        local w, h = sc.Child:GetWidth(), sc.Child:GetHeight()
        local x, y = anim.px - anim.ox / (s * w), anim.py - anim.oy / (s * h)
        local minX, maxX, minY, maxY = sc:CalculateScrollExtentsAtScale(s)
        return Clamp(x, minX, maxX), Clamp(y, minY, maxY)
    end

    local function Finish()
        driver:SetScript("OnUpdate", nil)
        map.muiZoomAnimating = nil
        if not anim then return end
        local x, y = Center(anim.goal)
        local goal = anim.goal
        anim = nil
        sc:InstantPanAndZoom(goal, x, y, true) -- the full re-scale of pins and layers, once
        map:OnCanvasPanChanged()
    end

    local Step = ns.PerfProbe("Map: smooth zoom", function()
        if not anim or not map:IsVisible() or sc:IsPanning() then return Finish() end
        local t = (GetTime() - anim.start) / DURATION
        if t >= 1 then return Finish() end
        local e = 1 - (1 - t) ^ 3
        local s = math.exp(math.log(anim.from) + (math.log(anim.goal) - math.log(anim.from)) * e)
        local x, y = Center(s)
        map.muiZoomAnimating = true
        sc:InstantPanAndZoom(s, x, y, true)
    end)

    ns.SetScript(sc, "OnMouseWheel", "OnMouseWheel SmoothZoom.lua", function(self, delta)
        if not (self.zoomLevels and self.Child:GetWidth() > 0) then return end
        local s = self:GetCanvasScale()
        local lo, hi = self:GetScaleForMinZoom(), self:GetScaleForMaxZoom()
        local goal = Clamp((anim and anim.goal or s) * STEP ^ delta, lo, hi)
        if math.abs(goal - s) < 1e-4 and not anim then return end
        -- the map point under the cursor, at the current scale and scroll
        local cx, cy = self:GetCursorPosition()
        local left, top = self:GetLeft(), self:GetTop()
        if not (left and top) then return end
        local ox = cx - (left + self:GetWidth() / 2)
        local oy = (top - cy) - self:GetHeight() / 2
        local w, h = self.Child:GetWidth(), self.Child:GetHeight()
        local px = self:GetNormalizedHorizontalScroll() + ox / (s * w)
        local py = self:GetNormalizedVerticalScroll() + oy / (s * h)
        anim = { from = s, goal = goal, start = GetTime(), px = px, py = py, ox = ox, oy = oy }
        driver:SetScript("OnUpdate", Step)
    end)

    -- map closed or changed mid-zoom: drop the ease (the new map sets its own zoom)
    ns.HookScript(map, "OnHide", "OnHide SmoothZoom.lua", function()
        anim = nil
        map.muiZoomAnimating = nil
        driver:SetScript("OnUpdate", nil)
    end)
    ns.Hook("Hook SmoothZoom.lua", map, "OnMapChanged", function()
        anim = nil
        map.muiZoomAnimating = nil
        driver:SetScript("OnUpdate", nil)
    end)
end
