-- Interface width probe (module mUI Dev): /mui width lists every visible frame that lies outside
-- the interface width (ns.Screen, Core/Style.lua) - edge elements that still hang on the real screen
-- edge. Full-screen layers are looked into, not reported. The list also goes to
-- MeredanUIDB.devWidth, so it can be read after a reload.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded and ns.Screen) then return end -- older mUI base (half update): stay asleep

local TOLERANCE = 2 -- UI units: frames that only touch the edge do not count
local MAX_DEPTH = 3

local function Name(frame)
    local name = frame.GetDebugName and frame:GetDebugName() or frame:GetName()
    return (name and name ~= "") and name or tostring(frame)
end

local function Visible(frame)
    return frame:IsVisible() and frame:GetEffectiveAlpha() > 0.05 and frame:GetLeft() and frame:GetWidth() > 1
end

local function Probe()
    local found = {}
    local screenLeft, screenRight = ns.Screen:GetLeft(), ns.Screen:GetRight()
    local fullWidth = UIParent:GetWidth() * 0.9
    local function Check(frame, depth)
        if frame:IsForbidden() or not Visible(frame) then return end
        local left, right = frame:GetLeft(), frame:GetRight()
        if frame:GetWidth() >= fullWidth then -- a full-screen layer: look at what it holds
            if depth < MAX_DEPTH then
                for _, child in ipairs({ frame:GetChildren() }) do Check(child, depth + 1) end
            end
            return
        end
        if left < screenLeft - TOLERANCE or right > screenRight + TOLERANCE then
            found[#found + 1] = ("%s  (%d .. %d)"):format(Name(frame), left, right)
        end
    end
    for _, child in ipairs({ UIParent:GetChildren() }) do Check(child, 0) end
    table.sort(found)
    return found, screenLeft, screenRight
end

ns.AddCommand("width", nil, function()
    if ns.SideInset() <= 0 then
        return ns.Print("Interface width is Standard here: nothing to measure. Pick Wide or Narrow first.")
    end
    local found, left, right = Probe()
    ns.Print(("Interface %s: %d .. %d, %d frame(s) outside"):format(ns.InterfaceWidthStage(), left, right, #found))
    for _, line in ipairs(found) do ns.Print("  " .. line) end
    if MeredanUIDB then
        MeredanUIDB.devWidth = { stage = ns.InterfaceWidthStage(), left = left, right = right, frames = found, time = date("%Y-%m-%d %H:%M") }
    end
end, true)
