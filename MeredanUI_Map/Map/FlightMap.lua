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

-- Quest turn-ins (#203): finished quests in the log get a "?" where they are turned in, so you can
-- pick the right flight point. Blizzard's quest pins don't show on continent maps, so each zone's
-- quest positions (C_QuestLog.GetQuestsOnMap: a finished quest sits at its turn-in) are converted
-- to the flight map via world coordinates. Quests at the same spot share one pin.
local TURNIN_SIZE = 22
local TurnInProvider = CreateFromMixins(MapCanvasDataProviderMixin)

local function FinishedQuests()
    local done = {}
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID
            and (C_QuestLog.ReadyForTurnIn(info.questID) or C_QuestLog.IsComplete(info.questID)) then
            done[info.questID] = info.title or C_QuestLog.GetTitleForQuestID(info.questID) or ""
        end
    end
    return done
end

-- { x, y, titles } on the flight map
local function TurnInSpots(mapID)
    local done = FinishedQuests()
    if not next(done) then return {} end
    local spots, placed = {}, {}
    local zones = C_Map.GetMapChildrenInfo(mapID, Enum.UIMapType.Zone, true) or {}
    for _, zone in ipairs(zones) do
        for _, quest in ipairs(C_QuestLog.GetQuestsOnMap(zone.mapID) or {}) do
            local title = done[quest.questID]
            if title and not placed[quest.questID] and quest.x and quest.y then
                local continent, world = C_Map.GetWorldPosFromMapPos(zone.mapID, CreateVector2D(quest.x, quest.y))
                local _, pos
                if continent and world then _, pos = C_Map.GetMapPosFromWorldPos(continent, world, mapID) end
                local x, y
                if pos then x, y = pos:GetXY() end
                if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                    placed[quest.questID] = true
                    local spot
                    for _, other in ipairs(spots) do
                        if math.abs(other.x - x) < 0.004 and math.abs(other.y - y) < 0.004 then spot = other break end
                    end
                    if not spot then
                        spot = { x = x, y = y, titles = {} }
                        spots[#spots + 1] = spot
                    end
                    spot.titles[#spot.titles + 1] = title
                end
            end
        end
    end
    return spots
end

function TurnInProvider:RemoveAllData()
    for _, pin in ipairs(self.pins or {}) do pin:Hide() end
    self.used = 0
end

-- pins live in the canvas (zoom with it); counter-scaled to keep their size
function TurnInProvider:Place()
    local map = self:GetMap()
    local child = map:GetCanvas()
    local scale = map:GetCanvasScale()
    for i = 1, self.used or 0 do
        local pin = self.pins[i]
        pin:SetScale(1 / scale)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", child, "TOPLEFT", pin.x * child:GetWidth() * scale, -pin.y * child:GetHeight() * scale)
    end
end
function TurnInProvider:OnCanvasScaleChanged() self:Place() end
function TurnInProvider:OnCanvasSizeChanged() self:Place() end

function TurnInProvider:RefreshAllData()
    self:RemoveAllData()
    if not (ns.db and ns.db.flightTurnIns ~= false) then return end
    local map = self:GetMap()
    local mapID = map:GetMapID()
    if not mapID then return end
    self.pins = self.pins or {}
    -- below the flight points: their tooltip and click stay on top where both overlap
    local level = map:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_FLIGHT_POINT") - 1
    for _, spot in ipairs(TurnInSpots(mapID)) do
        self.used = self.used + 1
        local pin = self.pins[self.used]
        if not pin then
            pin = CreateFrame("Frame", nil, map:GetCanvas())
            pin:SetSize(TURNIN_SIZE, TURNIN_SIZE)
            pin.icon = pin:CreateTexture(nil, "ARTWORK")
            pin.icon:SetAllPoints()
            pin.icon:SetAtlas("questturnin")
            pin:EnableMouse(true)
            ns.SetScript(pin, "OnEnter", "OnEnter FlightMap.lua:TurnIn", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(L["Turn in here"], 1, 0.82, 0)
                for _, title in ipairs(self.titles) do GameTooltip:AddLine(title, 1, 1, 1, true) end
                GameTooltip:Show()
            end)
            ns.SetScript(pin, "OnLeave", "OnLeave FlightMap.lua:TurnIn", function() GameTooltip:Hide() end)
            self.pins[self.used] = pin
        end
        pin:SetFrameLevel(math.max(level, 1))
        pin.x, pin.y, pin.titles = spot.x, spot.y, spot.titles
        pin:Show()
    end
    self:Place()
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
    map:AddDataProvider(CreateFromMixins(TurnInProvider))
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
