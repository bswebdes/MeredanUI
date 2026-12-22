local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.Screen then return end -- base without interface width

-- Interface width probe: with Wide or Narrow it records on its own (after login and every re-layout)
-- each visible frame that lies outside the interface width (ns.Screen), i.e. edge elements that still
-- hang on the real screen edge. Full-screen layers are looked into, not reported. Silent: the list
-- goes to MeredanUIDB.devWidth only. Does nothing at Standard.
-- Module mUI Dev only (off by default): players without it pay nothing.
do
    local TOLERANCE = 2 -- UI units: frames that only touch the edge do not count
    local MAX_DEPTH = 3

    local function Name(frame)
        local name = frame.GetDebugName and frame:GetDebugName() or frame:GetName()
        return (name and name ~= "") and name or tostring(frame)
    end

    -- some frames (nameplates, protected Blizzard frames) give secret values: skip those
    local function Secret(v) return issecretvalue and issecretvalue(v) end
    local function Visible(frame)
        if not frame:IsVisible() then return false end
        local alpha, left, width = frame:GetEffectiveAlpha(), frame:GetLeft(), frame:GetWidth()
        if Secret(alpha) or Secret(left) or Secret(width) or Secret(frame:GetRight()) then return false end
        return alpha > 0.05 and left ~= nil and width > 1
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

    local function Record()
        if not MeredanUIDB then return end
        if ns.SideInset() <= 0 then -- note why nothing was measured
            MeredanUIDB.devWidth = { skipped = "standard", stage = ns.InterfaceWidthStage(), time = date("%Y-%m-%d %H:%M"),
                width = UIParent:GetWidth(), height = UIParent:GetHeight(), scale = UIParent:GetScale(),
                saved = ns.root and ns.root.interfaceWidth or "nil", rootIsDB = ns.root == MeredanUIDB,
                narrowOk = ns.InterfaceWidthAvailable("narrow"), wideOk = ns.InterfaceWidthAvailable("wide") }
            return
        end
        local found, left, right = Probe()
        MeredanUIDB.devWidth = { stage = ns.InterfaceWidthStage(), left = left, right = right, frames = found,
            time = date("%Y-%m-%d %H:%M") }
    end
    -- a few seconds after placing (late frames, toasts, Blizzard's right column)
    local pending = false
    local function Later()
        if pending then return end
        pending = true
        ns.After("Timer Width.lua:widthprobe", 5, function()
            pending = false
            local ok, err = pcall(Record)
            if not ok and MeredanUIDB then MeredanUIDB.devWidth = { error = tostring(err), time = date("%Y-%m-%d %H:%M") } end
        end)
    end
    ns:On("PLAYER_ENTERING_WORLD", "Width.lua:widthprobe", Later)
    ns.Hook("Hook Width.lua:widthprobe", ns, "Relayout", Later)
end
