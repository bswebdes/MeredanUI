-- Flight map (WoW Forever): own window instead of Blizzard's square TaxiFrame.
--
--   +- Flight map - Darnassus                                      [x] +
--   | +-------------- Continent (Blizzard's map art) ----------------+ |
--   | |   o flight points (Blizzard's pins from the modern map),     | |
--   | |     lines to reachable targets, route on hover               | |
--   | +--------------------------------------------------------------+ |
--   |                              Mouse wheel: zoom - Drag: move      |
--
-- Forever opens the old TaxiFrame at flight masters. Its OnHide calls CloseTaxiMap(), so it must not
-- be hidden while the taxi session should stay open: it is made invisible and tiny (alpha 0, scale)
-- with our window on top. Map area = Blizzard's MapCanvas (as in Map/WorldMap.lua); flight points =
-- FlightMap_FlightPathDataProviderMixin from Blizzard_FlightMap (pins call TakeTaxiNode themselves,
-- the flight timer bar depends on that). The modern FlightMapFrame is left untouched.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end -- Retail: Forever-only (own dungeon maps, reveal data, weapon masters, TaxiFrame)
local L = ns.L

local PAD = 18
local CANVAS_W, CANVAS_H = 1050, 700 -- max size; the window adapts to the map's aspect ratio
local EXTRA_ZOOM = { 1.5, 2.2, 3.2 } -- extra zoom steps (multiples of base size) when Blizzard provides none

local window, canvas, titleText, blizzardHidden

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.flightWindow ~= false and MapCanvasMixin and TaxiFrame
end

-- Map canvas ---------------------------------------------------------------------------------------

-- Some Forever continent maps have only one zoom level, so the mouse wheel would do nothing.
-- Add missing levels (same layer, scaled up).
local function CreateZoomLevels(self)
    MapCanvasScrollControllerMixin.CreateZoomLevels(self)
    local levels = self.zoomLevels
    local last = levels[#levels]
    for _, factor in ipairs(EXTRA_ZOOM) do
        local scale = self.baseScale * factor
        if scale > levels[#levels].scale + 0.01 then
            levels[#levels + 1] = { scale = scale, layerIndex = last.layerIndex }
        end
    end
end

-- Map ID: prefer the continent under the player (rectangular world map art); Blizzard's taxi map is
-- only a fallback - in Forever it is the old square image. First candidate with art and nodes wins.
local function PickMap()
    local candidates = {}
    local best = C_Map.GetBestMapForUnit("player")
    if best and MapUtil and MapUtil.GetMapParentInfo then
        local continent = MapUtil.GetMapParentInfo(best, Enum.UIMapType.Continent, true)
        if continent then candidates[#candidates + 1] = continent.mapID end
    end
    if GetTaxiMapID then candidates[#candidates + 1] = GetTaxiMapID() end
    for _, mapID in ipairs(candidates) do
        local layers = mapID and mapID > 0 and C_Map.GetMapArtLayers(mapID)
        local nodes = layers and #layers > 0 and C_TaxiMap.GetAllTaxiNodes(mapID)
        if nodes and #nodes > 0 then return mapID, nodes end
    end
    if DevLog then DevLog("FlightMap: keine Karte", candidates[1], candidates[2]) end
end

local function CreateCanvas(parent)
    local map = CreateFrame("Frame", "MeredanUIFlightCanvas", parent)
    map:SetPoint("CENTER")
    map:SetSize(CANVAS_W, CANVAS_H) -- Open() adapts the size to the map art's aspect ratio
    map.ScrollContainer = CreateFrame("ScrollFrame", nil, map, "MapCanvasFrameScrollContainerTemplate")
    map.ScrollContainer:ClearAllPoints()
    map.ScrollContainer:SetAllPoints(map)
    map.ScrollContainer.CreateZoomLevels = CreateZoomLevels
    map.BorderFrame = CreateFrame("Frame", nil, map)
    map.BorderFrame:SetAllPoints(map)
    map.BorderFrame:SetFrameLevel(map:GetFrameLevel() + 1500)
    map.BorderFrame:EnableMouse(false)
    Mixin(map, MapCanvasMixin)
    MapCanvasMixin.OnLoad(map)
    map:SetShouldNavigateOnClick(false) -- clicking a zone does not switch maps
    map:SetShouldZoomInOnClick(false)
    map:SetShouldPanOnClick(false)
    map:SetGlobalPinScale(1)
    -- flight points that try to set Blizzard's title/portrait (Bastion etc.) - no-op here
    function map:ResetTitleAndPortraitIcon() end
    function map:UpdateTitleAndPortraitIcon() end

    ns.SetScript(map, "OnEvent", "OnEvent FlightMap.lua:85", function(self, event, ...) MapCanvasMixin.OnEvent(self, event, ...) end)
    ns.SetOnUpdate(map, "OnUpdate FlightMap.lua:86", function(self, elapsed) MapCanvasMixin.OnUpdate(self, elapsed) end)
    ns.SetScript(map, "OnHide", "OnHide FlightMap.lua:87", function(self) MapCanvasMixin.OnHide(self) end)

    map:AddDataProvider(CreateFromMixins(FlightMap_FlightPathDataProviderMixin))
    local levels = map:GetPinFrameLevelsManager()
    levels:AddFrameLevel("PIN_FRAME_LEVEL_FLIGHT_POINT")
    levels:AddFrameLevel("PIN_FRAME_LEVEL_MAP_HIGHLIGHT")
    return map
end

-- Window -------------------------------------------------------------------------------------------

local function CreateWindow()
    local UI = ns.UI
    window = CreateFrame("Frame", "MeredanUIFlightMap", UIParent)
    window:SetSize(CANVAS_W + 2 * PAD, CANVAS_H + PAD + 44 + 40)
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:EnableMouse(true)
    window:SetClampedToScreen(true)
    window:SetPoint("CENTER", 0, 30)
    window:Hide()
    UI.Box(window, ns.STYLE.panelColor, true)
    ns.RuneFrame(window)
    tinsert(UISpecialFrames, "MeredanUIFlightMap")

    local head = CreateFrame("Frame", nil, window)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(PAD + 30)
    ns.MakeWindowDraggable(window, head)
    titleText = UI.Text(head, 16, "LEFT")
    titleText:SetPoint("TOPLEFT", PAD, -PAD - 4)
    local close = UI.IconButton(head, "Close", function() window:Hide() end, 26)
    close:SetPoint("TOPRIGHT", -PAD, -PAD + 2)

    local holder = CreateFrame("Frame", nil, window)
    window.holder = holder
    holder:SetPoint("TOPLEFT", PAD, -PAD - 44)
    holder:SetSize(CANVAS_W, CANVAS_H)
    ns.AddBorder(holder)
    holder:SetClipsChildren(true)
    canvas = CreateCanvas(holder)

    local hint = UI.Text(window, 12, "RIGHT", UI.MUTED)
    hint:SetPoint("BOTTOMRIGHT", -PAD, 14)
    hint:SetText(L["Mouse wheel: zoom · Drag: move"])

    ns.SetScript(window, "OnHide", "OnHide FlightMap.lua:134", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_CLOSE)
        -- closing the window closes the flight master (like Blizzard's TaxiFrame)
        if TaxiFrame:IsShown() then HideUIPanel(TaxiFrame) else CloseTaxiMap() end
    end)
end

-- Make Blizzard's TaxiFrame invisible or restore it
local function HideBlizzard(hide)
    if hide then
        TaxiFrame:SetAlpha(0)
        TaxiFrame:SetScale(0.001)
        TaxiFrame:EnableMouse(false)
        blizzardHidden = true
    elseif blizzardHidden then
        TaxiFrame:SetAlpha(1)
        TaxiFrame:SetScale(1)
        TaxiFrame:EnableMouse(true)
        blizzardHidden = nil
    end
end

local function Open()
    if not C_AddOns.IsAddOnLoaded("Blizzard_FlightMap") then C_AddOns.LoadAddOn("Blizzard_FlightMap") end
    if not FlightMap_FlightPathDataProviderMixin then return false end
    if FlightMap_FlightPointPinMixin and not FlightMap_FlightPointPinMixin.muiHooked then
        -- flight time in the tooltip of reachable nodes (Minimap/FlightTimer.lua); hook before the first pin
        FlightMap_FlightPointPinMixin.muiHooked = true
        ns.Hook("Hook FlightMap.lua:162", FlightMap_FlightPointPinMixin, "OnMouseEnter", function(pin)
            local data = pin.taxiNodeData
            if data and data.state == Enum.FlightPathState.Reachable and ns.AddFlightTimeLine then
                ns.AddFlightTimeLine(GameTooltip, data.slotIndex)
            end
        end)
    end
    local mapID, nodes = PickMap()
    if not mapID then return false end
    if not window then CreateWindow() end
    -- size canvas to the art's aspect ratio, centered (otherwise a narrower image sticks to the top left)
    local layer = C_Map.GetMapArtLayers(mapID)[1]
    local scale = math.min(CANVAS_W / layer.layerWidth, CANVAS_H / layer.layerHeight)
    -- window follows the map size (avoids an empty strip above a wide map)
    local w, h = math.floor(layer.layerWidth * scale), math.floor(layer.layerHeight * scale)
    canvas:SetSize(w, h)
    window.holder:SetSize(w, h)
    window:SetSize(w + 2 * PAD, h + PAD + 44 + 40)
    window:Show()
    canvas:SetMapID(mapID)
    MapCanvasMixin.OnShow(canvas)
    -- No initial zoom: zooming in pushed the map past its edge for flight points near the border.
    -- Show the whole map; the mouse wheel zooms.
    canvas:ResetZoom()
    local here
    for _, node in ipairs(nodes) do
        if node.state == Enum.FlightPathState.Current then here = node.name end
    end
    titleText:SetText((FLIGHT_MAP or L["Flight map"]) .. (here and ("  ·  " .. here:match("^([^,]+)")) or ""))
    PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
    return true
end

ns:On("PLAYER_LOGIN", "FlightMap.lua:195", function()
    if not Enabled() then return end
    ns.HookScript(TaxiFrame, "OnShow", "OnShow FlightMap.lua:197", function()
        if not Enabled() then return HideBlizzard(false) end
        -- if our window fails (no map found), Blizzard's window stays visible
        HideBlizzard(Open())
    end)
    ns.HookScript(TaxiFrame, "OnHide", "OnHide FlightMap.lua:202", function()
        HideBlizzard(false)
        if window and window:IsShown() then window:Hide() end
    end)
end)

ns:On("TAXIMAP_CLOSED", "FlightMap.lua:208", function()
    if window and window:IsShown() then window:Hide() end
end)
