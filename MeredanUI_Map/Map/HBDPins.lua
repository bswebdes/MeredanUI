-- Other addons' world map icons on mUI's map. Many addons (RestedXP, and others) draw their world map
-- icons through the shared library HereBeDragons-Pins-2.0, whose data provider sits on Blizzard's
-- WorldMapFrame. mUI replaces that map with its own canvas (Map/WorldMap.lua), so the icons landed
-- on a map nobody opens. Same move as Questie's own copy (Quests/QuestieBridge.lua): the provider goes
-- onto our canvas, with a pin pool of the library's own pin mixin. Nothing of the library is changed.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local TEMPLATE = "HereBeDragonsPinsTemplate" -- the library's pool name on WorldMapFrame
local canvas

local function Pins()
    return LibStub and LibStub("HereBeDragons-Pins-2.0", true)
end

local function Move()
    local pins = Pins()
    if not (canvas and pins) then return end
    local provider, pinMixin = pins.worldmapProvider, pins.worldmapProviderPin
    if not (provider and pinMixin and type(provider.GetMap) == "function") then return end
    if provider:GetMap() == canvas then return end
    -- the library computes positions from the provider's map: never hand over a canvas without one
    if not canvas:GetMapID() then
        local mapID = MapUtil and MapUtil.GetDisplayableMapForPlayer and MapUtil.GetDisplayableMapForPlayer()
        if not mapID then return end
        canvas:SetMapID(mapID)
    end
    if not canvas.pinPools[TEMPLATE] then
        local function create()
            local frame = CreateFrame("Frame", nil, canvas:GetCanvas())
            frame:SetSize(1, 1)
            return Mixin(frame, pinMixin)
        end
        local function reset(_, pin)
            pin:Hide()
            pin:ClearAllPoints()
            pin:OnReleased()
            pin.pinTemplate = nil
            pin.owningMap = nil
        end
        local pool = CreateUnsecuredRegionPoolInstance(TEMPLATE, create, reset)
        pool.parent = canvas:GetCanvas()
        canvas.pinPools[TEMPLATE] = pool
    end
    local ok, err = pcall(function()
        local old = provider:GetMap()
        if old then old:RemoveDataProvider(provider) end
        canvas:AddDataProvider(provider)
        provider.forceUpdate = true
        provider:RefreshAllData()
    end)
    if not ok and DevLog then DevLog("MeredanUI", "HereBeDragons map: " .. tostring(err)) end
end

-- Map/WorldMap.lua: once its canvas exists; again whenever the map opens (an addon may load later)
function ns.AttachHBDPins(map)
    canvas = map
    Move()
    if not map.muiHBDHooked then
        map.muiHBDHooked = true
        ns.HookScript(map, "OnShow", "OnShow HBDPins.lua:61", function()
            Move()
            -- developer log only (DevLog is never in a release): is the provider here, how many icons?
            if DevLog then
                local pins = Pins()
                local count = 0
                for _ in pairs(pins and pins.worldmapPins or {}) do count = count + 1 end
                DevLog("MeredanUI", ("HBD map: provider on mUI map %s, icons %d, minimap %d"):format(
                    tostring(pins and pins.worldmapProvider and pins.worldmapProvider:GetMap() == canvas), count,
                    (function() local n = 0 for _ in pairs(pins and pins.minimapPins or {}) do n = n + 1 end return n end)()))
            end
        end)
    end
end
