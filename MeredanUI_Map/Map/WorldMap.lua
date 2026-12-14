-- World map & quest log (WoW Forever): own window instead of Blizzard's WorldMapFrame.
--
--   +- Map  World > Kalimdor v > Teldrassil v                 [Display v] [Pin] [x] +
--   | +--------------- Blizzard's map art --------------+ [Search quest log]  9/40  |
--   | |  with all markers (quests, flight points,      | TELDRASSIL                 |
--   | |  player arrow, zone names, map pin ...)        | | ! [9] Crown of Earth [x] |
--   | | 53.6, 54.2 - Mouse 48.1, 61.0                  | |   Tourmaline Phial 0/1   |
--   | +------------------------------------------------+ ...                        |
--   | Teldrassil - Level 1-11            Ctrl+click: map pin - Right-click: up      |
--
-- The map area is Blizzard's MapCanvas (like the battlefield map): ScrollContainer first, then
-- MapCanvasMixin, forward events. Data providers from Blizzard_SharedMapDataProviders.
-- WorldMapFrame stays untouched (ContentTracking and QuestMapFrame depend on it). Opened via override
-- bindings (M, L), the quest log micro button and Blizzard's global opener functions.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Map") -- module MeredanUI_Map
local L = ns.L

-- Height chosen so the map area is exactly 3:2 like Blizzard's map art (850 x 567, no top/bottom gap):
-- width 1240 - 2*18 - 340 - 14 = 850; height 567 + 18 + 44 (header) + 40 (footer) = 669
local WIDTH, HEIGHT, PAD = 1240, 669, 18
local LOG_W = 340
local ROW_GAP = 2
-- small map (setting mapCompact): map art only (3:2), above the chat; fades while moving (mapFadeMoving)
local COMPACT_W, COMPACT_H = 600, 400
local COMPACT_MIN, COMPACT_MAX = 360, 1100 -- small map width range for the resize grip (keeps 3:2)
local function CompactSize()
    local w = math.max(COMPACT_MIN, math.min(COMPACT_MAX, ns.db.mapCompactWidth or COMPACT_W))
    return w, math.floor(w * COMPACT_H / COMPACT_W + 0.5)
end
local FADE_ALPHA, FADE_SPEED = 0.6, 4

local head, holder, logPane, compactBar, compactButton, windowRune, obstacle, compactGrip
local window, canvas, crumbs, coords, footer, logList, logSearch, logCount, pinButton, options, optionsButton
local rows, headers, collapsedZones = {}, {}, {}
local expandedQuest
local scrollToQuest -- tracker click: list scrolls to this quest once
local listTracked   -- focus came from our own list (no scroll; the click handles expand/collapse)
local pinMode = false
local pendingLog

local function Enabled()
    return (ns.IS_FOREVER or ns.IS_RETAIL) and ns.ModuleOn("mapWindow") and MapCanvasMixin and WorldMapFrame
end

-- Map canvas ---------------------------------------------------------------------------------------

-- Zoom measurement (#128): every zoom step re-lays all layers. Each layer's scale/pan/size handler
-- and the scroll container's own update are timed while /mui perf runs, named after the layer.
local function ProbeLayer(provider, name)
    for _, method in ipairs({ "OnCanvasScaleChanged", "OnCanvasPanChanged", "OnCanvasSizeChanged" }) do
        if type(provider[method]) == "function" then
            provider[method] = ns.PerfProbe("Zoom: " .. name .. " " .. method:gsub("OnCanvas", ""):gsub("Changed", ""),
                provider[method])
        end
    end
end

-- mixin -> short layer name, from one pass over the globals (not one per layer)
local mixinNames
local function MixinName(mixin)
    if not mixinNames then
        mixinNames = {}
        for key, value in pairs(_G) do
            if type(key) == "string" and type(value) == "table" and key:find("DataProviderMixin$") then
                mixinNames[value] = key:gsub("DataProviderMixin$", "")
            end
        end
    end
    return mixinNames[mixin]
end

local function AddProviders(map)
    local function Add(mixin, setup)
        if not mixin then return end
        local provider = CreateFromMixins(mixin)
        if setup then setup(provider) end
        local name = MixinName(mixin)
        -- Blizzard's layers run on our canvas, so the game books their work on mUI: each layer's
        -- refresh is timed (stutter recorder, /mui perf). Wrapped before adding: OnAdded may refresh.
        if name and type(provider.RefreshAllData) == "function" then
            provider.RefreshAllData = ns.PerfProbe("Map layer: " .. name, provider.RefreshAllData)
        end
        map:AddDataProvider(provider)
        if name then ProbeLayer(provider, name) end
        return provider
    end
    Add(MapExplorationDataProviderMixin)
    Add(MapHighlightDataProviderMixin)
    Add(FogOfWarDataProviderMixin)
    Add(QuestBlobDataProviderMixin)
    Add(QuestOfferDataProviderMixin)
    -- rare/treasure pins follow the player through a ticker that runs every frame while the map shows
    Add(VignetteDataProviderMixin, function(p)
        p.UpdatePinPositions = ns.PerfProbe("Map layer: Vignette positions", VignetteDataProviderMixin.UpdatePinPositions)
    end)
    Add(QuestDataProviderMixin)
    Add(GossipDataProviderMixin)
    Add(FlightPointDataProviderMixin)
    Add(PetTamerDataProviderMixin)
    Add(DigSiteDataProviderMixin)
    Add(DungeonEntranceDataProviderMixin)
    Add(MapLinkDataProviderMixin)
    Add(SelectableGraveyardDataProviderMixin)
    Add(AreaPOIDataProviderMixin)
    Add(AreaPOIEventDataProviderMixin)
    Add(DeathMapDataProviderMixin)
    Add(VehicleDataProviderMixin)
    Add(BattlefieldFlagDataProviderMixin)
    -- Shift-click on the waypoint pin also copies the /way command to the clipboard; CopyToClipboard
    -- is protected and our canvas runs tainted, so on our map the pin only links into chat
    Add(WaypointLocationDataProviderMixin, function(p)
        local function OnMouseClickAction(pin, button)
            if IsModifiedClick("CHATLINK") then
                ChatFrameUtil.InsertLink(C_Map.GetUserWaypointHyperlink())
                PlaySound(SOUNDKIT.UI_MAP_WAYPOINT_CHAT_SHARE)
            else
                WaypointLocationPinMixin.OnMouseClickAction(pin, button)
            end
        end
        function p:RefreshAllData(...)
            WaypointLocationDataProviderMixin.RefreshAllData(self, ...)
            if self.pin then self.pin.OnMouseClickAction = OnMouseClickAction end
        end
    end)
    Add(SuperTrackWaypointDataProviderMixin)
    map.areaLabelProvider = Add(AreaLabelDataProviderMixin, function(p) p:SetOffsetY(-10) end) -- offset must be set before adding
    Add(GroupMembersDataProviderMixin)
    -- Retail: the rest of Blizzard's world map layers (Blizzard_WorldMap.lua, AddDataProviders), so
    -- nothing the original map shows is missing (world quests, delves, invasions, tracked content ...)
    if ns.IS_RETAIL then
        for _, mixin in ipairs({ ScenarioDataProviderMixin, ContentTrackingDataProviderMixin, InvasionDataProviderMixin,
            GarrisonPlotDataProviderMixin, DelveEntranceDataProviderMixin, BannerDataProvider,
            ContributionCollectorDataProviderMixin, QuestSessionDataProviderMixin, DragonridingRaceDataProviderMixin,
            NeighborhoodMapDataProviderMixin, EncounterJournalDataProviderMixin }) do
            Add(mixin)
        end
        Add(WorldMap_WorldQuestDataProviderMixin, function(p)
            p:SetMatchWorldMapFilters(true)
            p:SetUsesSpellEffect(true)
            p:SetCheckBounties(true)
        end)
    end

    -- layer order as in Blizzard's world map (Blizzard_WorldMap.lua)
    local levels = map:GetPinFrameLevelsManager()
    local retail = ns.IS_RETAIL and {
        "PIN_FRAME_LEVEL_MAP_EXPLORATION", "PIN_FRAME_LEVEL_EVENT_OVERLAY", "PIN_FRAME_LEVEL_GARRISON_PLOT",
        "PIN_FRAME_LEVEL_FOG_OF_WAR", "PIN_FRAME_LEVEL_QUEST_BLOB", "PIN_FRAME_LEVEL_SCENARIO_BLOB",
        "PIN_FRAME_LEVEL_MAP_HIGHLIGHT", "PIN_FRAME_LEVEL_DIG_SITE", "PIN_FRAME_LEVEL_DUNGEON_ENTRANCE",
        "PIN_FRAME_LEVEL_DELVE_ENTRANCE", "PIN_FRAME_LEVEL_FLIGHT_POINT", "PIN_FRAME_LEVEL_NEIGHBORHOOD_MAP_OBJECTS",
        "PIN_FRAME_LEVEL_INVASION", "PIN_FRAME_LEVEL_PET_TAMER", "PIN_FRAME_LEVEL_SELECTABLE_GRAVEYARD",
        "PIN_FRAME_LEVEL_DRAGONRIDING_RACE", "PIN_FRAME_LEVEL_AREA_POI", "PIN_FRAME_LEVEL_GOSSIP",
        "PIN_FRAME_LEVEL_MAP_LINK", "PIN_FRAME_LEVEL_ENCOUNTER", "PIN_FRAME_LEVEL_CONTRIBUTION_COLLECTOR",
        { "PIN_FRAME_LEVEL_VIGNETTE", 200 },
        { "PIN_FRAME_LEVEL_QUEST_OFFER", QuestOfferDataProviderMixin and QuestOfferDataProviderMixin.PIN_LEVEL_RANGE },
        "PIN_FRAME_LEVEL_SCENARIO", "PIN_FRAME_LEVEL_BONUS_OBJECTIVE", { "PIN_FRAME_LEVEL_WORLD_QUEST", 500 },
        "PIN_FRAME_LEVEL_AREA_POI_EVENT", "PIN_FRAME_LEVEL_QUEST_PING", "PIN_FRAME_LEVEL_TRACKED_CONTENT",
        { "PIN_FRAME_LEVEL_ACTIVE_QUEST", C_QuestLog.GetMaxNumQuests() },
        "PIN_FRAME_LEVEL_SUPER_TRACKED_CONTENT", "PIN_FRAME_LEVEL_SUPER_TRACKED_QUEST",
        "PIN_FRAME_LEVEL_VEHICLE_BELOW_GROUP_MEMBER", "PIN_FRAME_LEVEL_BATTLEFIELD_FLAG",
        "PIN_FRAME_LEVEL_WAYPOINT_LOCATION", "PIN_FRAME_LEVEL_GROUP_MEMBER",
        "PIN_FRAME_LEVEL_VEHICLE_ABOVE_GROUP_MEMBER", "PIN_FRAME_LEVEL_CORPSE", "PIN_FRAME_LEVEL_AREA_POI_BANNER" }
    for _, entry in ipairs(retail or {
        "PIN_FRAME_LEVEL_MAP_EXPLORATION", "PIN_FRAME_LEVEL_EVENT_OVERLAY", "PIN_FRAME_LEVEL_FOG_OF_WAR",
        "PIN_FRAME_LEVEL_QUEST_BLOB", "PIN_FRAME_LEVEL_SCENARIO_BLOB", "PIN_FRAME_LEVEL_MAP_HIGHLIGHT",
        "PIN_FRAME_LEVEL_DIG_SITE", "PIN_FRAME_LEVEL_DUNGEON_ENTRANCE", "PIN_FRAME_LEVEL_FLIGHT_POINT",
        "PIN_FRAME_LEVEL_INVASION", "PIN_FRAME_LEVEL_PET_TAMER", "PIN_FRAME_LEVEL_SELECTABLE_GRAVEYARD",
        "PIN_FRAME_LEVEL_AREA_POI", "PIN_FRAME_LEVEL_GOSSIP", "PIN_FRAME_LEVEL_MAP_LINK",
        { "PIN_FRAME_LEVEL_VIGNETTE", 200 },
        { "PIN_FRAME_LEVEL_QUEST_OFFER", QuestOfferDataProviderMixin and QuestOfferDataProviderMixin.PIN_LEVEL_RANGE },
        "PIN_FRAME_LEVEL_SCENARIO", "PIN_FRAME_LEVEL_AREA_POI_EVENT", "PIN_FRAME_LEVEL_QUEST_PING",
        "PIN_FRAME_LEVEL_TRACKED_CONTENT", { "PIN_FRAME_LEVEL_ACTIVE_QUEST", C_QuestLog.GetMaxNumQuests() },
        "PIN_FRAME_LEVEL_SUPER_TRACKED_CONTENT", "PIN_FRAME_LEVEL_SUPER_TRACKED_QUEST",
        "PIN_FRAME_LEVEL_VEHICLE_BELOW_GROUP_MEMBER", "PIN_FRAME_LEVEL_BATTLEFIELD_FLAG",
        "PIN_FRAME_LEVEL_WAYPOINT_LOCATION", "PIN_FRAME_LEVEL_GROUP_MEMBER",
        "PIN_FRAME_LEVEL_VEHICLE_ABOVE_GROUP_MEMBER", "PIN_FRAME_LEVEL_CORPSE" }) do
        if type(entry) == "table" then levels:AddFrameLevel(entry[1], entry[2]) else levels:AddFrameLevel(entry) end
    end
end

local OnMapChanged -- defined below (breadcrumbs, footer, quest log)
local ApplyMode, SetCompact -- defined below (small map)

-- Toggle buttons in the map's top left corner, one below the other (pin button first): Questie and
-- other addons' layers (RareScanner, MeredanUI_RareScanner/Map/RareScannerMap.lua).
-- def = { icon = texture, title = text, isOn = fn, toggle = fn, menu = fn|nil, menuHint = text|nil }
local lastMapButton, mapHolder
local pendingMapButtons = {}
local function BuildMapButton(def)
    local UI = ns.UI
    local button = CreateFrame("Button", nil, mapHolder)
    button:SetSize(26, 26)
    button:SetPoint("TOP", lastMapButton, "BOTTOM", 0, -6)
    button:SetFrameLevel(9000)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    UI.Bevel(button)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")
    icon:SetTexture(def.icon)
    local active = ns.AddBorder(button, true, 2)
    for _, e in ipairs(active) do e:SetVertexColor(unpack(UI.ACCENT)) end
    local function Update()
        local on = def.isOn()
        for _, e in ipairs(active) do e:SetShown(on) end
        icon:SetDesaturated(not on)
    end
    local function Tooltip(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(def.title, 1, 1, 1)
        GameTooltip:AddLine((def.isOn() and L["Click: hide %s icons"] or L["Click: show %s icons"]):format(def.title), 0.56, 0.8, 0.71)
        if def.menu and def.menuHint then GameTooltip:AddLine(def.menuHint, 0.56, 0.8, 0.71) end
        GameTooltip:Show()
    end
    ns.SetScript(button, "OnClick", "OnClick WorldMap.lua:185", function(self, mouse)
        if mouse == "RightButton" and def.menu then
            def.menu(self)
        else
            def.toggle()
            Update()
            Tooltip(self)
        end
    end)
    ns.SetScript(button, "OnEnter", "OnEnter WorldMap.lua:194", function(self) self.muiBevel("hover") Tooltip(self) end)
    ns.SetScript(button, "OnLeave", "OnLeave WorldMap.lua:195", function(self) self.muiBevel("normal") GameTooltip:Hide() end)
    ns.SetScript(button, "OnShow", "OnShow WorldMap.lua:196", Update)
    Update()
    lastMapButton = button
    return button
end
function ns.AddMapButton(def)
    if mapHolder then return BuildMapButton(def) end
    pendingMapButtons[#pendingMapButtons + 1] = def -- the map isn't built yet: added when it is
end

local function CreateCanvas(parent)
    local map = CreateFrame("Frame", "MeredanUIMapCanvas", parent)
    map:SetAllPoints(parent)
    -- ScrollContainer must exist before MapCanvasMixin.OnLoad (its GetCanvas needs it)
    map.ScrollContainer = CreateFrame("ScrollFrame", nil, map, "MapCanvasFrameScrollContainerTemplate")
    map.ScrollContainer:ClearAllPoints()
    map.ScrollContainer:SetAllPoints(map)
    -- BorderFrame: Blizzard's lock layer above the map (EvaluateLockReasons accesses it)
    map.BorderFrame = CreateFrame("Frame", nil, map)
    map.BorderFrame:SetAllPoints(map)
    map.BorderFrame:SetFrameLevel(map:GetFrameLevel() + 1500)
    map.BorderFrame:EnableMouse(false)
    Mixin(map, MapCanvasMixin)
    MapCanvasMixin.OnLoad(map)
    -- AcquirePin calls pin:SetPassThroughButtons (and POI pins SetPropagateMouseClicks), which is blocked for addon code in combat (map opened
    -- in a fight -> ADDON_ACTION_BLOCKED). Patch every pin our canvas creates: skip it in combat (only
    -- costs right-click passthrough on pins acquired mid-fight). Pools are hooked on creation, before
    -- the first Acquire.
    setmetatable(map.pinPools, { __newindex = function(pools, template, pool)
        local acquire = pool.Acquire
        pool.Acquire = function(p, ...)
            local pin, isNew = acquire(p, ...)
            if isNew then
                local check = pin.CheckMouseButtonPassthrough
                pin.CheckMouseButtonPassthrough = function(self, ...)
                    if InCombatLockdown() then return end
                    return check(self, ...)
                end
                -- same for super-trackable POI pins: SetPropagateMouseClicks is protected in combat
                local propagate = pin.UpdateMousePropagation
                if propagate then
                    pin.UpdateMousePropagation = function(self, ...)
                        if InCombatLockdown() then return end
                        return propagate(self, ...)
                    end
                end
            end
            return pin, isNew
        end
        rawset(pools, template, pool)
    end })
    -- only accept maps with art (quests in instances etc. yield maps without layers, which breaks
    -- Blizzard's zoom levels)
    local setMapID = map.SetMapID
    function map:SetMapID(mapID)
        local layers = mapID and mapID > 0 and C_Map.GetMapArtLayers(mapID)
        if not (layers and #layers > 0) then return end
        setMapID(self, mapID)
    end
    map:SetShouldNavigateOnClick(true)
    map:SetShouldZoomInOnClick(false)
    map:SetShouldPanOnClick(false)
    map:SetGlobalPinScale(1)
    -- right-click: one level up, but not beyond World (Forever ends there; Retail goes up to Cosmic)
    local top = ns.IS_RETAIL and Enum.UIMapType.Cosmic or Enum.UIMapType.World
    function map:NavigateToParentMap()
        local info = C_Map.GetMapInfo(self:GetMapID())
        if info and info.mapType and info.mapType > top and (info.parentMapID or 0) > 0 then
            self:SetMapID(info.parentMapID)
        end
    end
    function map:OnMapChanged()
        MapCanvasMixin.OnMapChanged(self)
        if ns.DungeonMapView then ns.DungeonMapView.Hide() end
        C_QuestLog.SetMapForQuestPOIs(self:GetMapID())
        if self.RefreshReveal then self:RefreshReveal() end
        if self.RefreshOverlays then self.RefreshOverlays() end -- Retail map buttons (Map/RetailPanes.lua)
        if OnMapChanged then OnMapChanged() end
    end
    -- one probe per event: the stutter recorder then names the event that made a layer refresh
    local eventProbes = {}
    ns.SetScript(map, "OnEvent", "OnEvent WorldMap.lua:275", function(self, event, ...)
        local probe = eventProbes[event]
        if not probe then
            probe = ns.PerfProbe("Map event: " .. event, MapCanvasMixin.OnEvent)
            eventProbes[event] = probe
        end
        probe(self, event, ...)
    end)
    ns.SetOnUpdate(map, "OnUpdate WorldMap.lua:283", ns.PerfProbe("Map: canvas update", function(self, elapsed) MapCanvasMixin.OnUpdate(self, elapsed) end))
    -- zoom runs in the scroll container (interpolates the scale every frame) and in the canvas'
    -- scale handler (all pins and layers): both timed while /mui perf runs (#128)
    -- Blizzard's zoom eases in by 15 % per frame: ~25-30 frames per wheel step, and every one of
    -- them rescales all pins (20-60 ms with Questie/RXP pins, measured). 45 % per frame still reads
    -- smooth and is done in ~8 frames. Our own canvas (MeredanUIMapCanvas), not Blizzard's map.
    map.ScrollContainer.normalizedZoomLerpAmount = 0.45
    local scrollUpdate = map.ScrollContainer:GetScript("OnUpdate")
    if scrollUpdate then map.ScrollContainer:SetScript("OnUpdate", ns.PerfProbe("Zoom: scroll container", scrollUpdate)) end
    map.OnCanvasScaleChanged = ns.PerfProbe("Zoom: canvas scale (all pins)", MapCanvasMixin.OnCanvasScaleChanged)
    -- one level deeper (#128): each pin group timed on its own while zooming, the detail layers too,
    -- and the largest number of pins per group goes to the DevLog when the map closes
    map.AdjustDetailLayerAlpha = ns.PerfProbe("Zoom: detail layers", MapCanvasMixin.AdjustDetailLayerAlpha)
    local runners, most = {}, {}
    local function Runner(key)
        local name = type(key) == "string" and key or tostring(key)
        runners[key] = runners[key] or ns.PerfProbe("Zoom pins: " .. name, function(pool, methodName, ...)
            local count = 0
            for pin in pool:EnumerateActive() do
                count = count + 1
                local method = pin[methodName]
                if method then method(pin, ...) end
            end
            if count > (most[name] or 0) then most[name] = count end
        end)
        return runners[key]
    end
    map.CallMethodOnPinsAndDataProviders = function(self, methodName, ...)
        if methodName ~= "OnCanvasScaleChanged" then
            return MapCanvasMixin.CallMethodOnPinsAndDataProviders(self, methodName, ...)
        end
        -- smooth zoom (Map/SmoothZoom.lua) running: pins and layers grow with the canvas, their
        -- re-scale comes once when it settles
        if self.muiZoomAnimating then return end
        self:CallMethodOnDataProviders(methodName, ...)
        -- while the zoom eases in (~8 frames per wheel step) the pins grow and shrink with the canvas;
        -- their own re-scale runs once, on the last step (Blizzard sets currentScale = targetScale
        -- there). Half the cost of every zoom frame (measured 07.12.2026).
        local sc = self.ScrollContainer
        if sc and sc.currentScale and sc.targetScale and sc.currentScale ~= sc.targetScale then return end
        for key, pool in pairs(self.pinPools) do
            -- Questie's icons: fixed size, anchored on the canvas, so zooming moves and scales them
            -- along by itself. Blizzard's per-pin re-scale on every zoom step cost ~100 ms per step
            -- with Questie's many icons (measured, #128); they get their scale when they appear.
            if not (type(key) == "string" and key:find("Questie", 1, true)) then
                pcall(Runner(key), pool, methodName, ...)
            end
        end
    end
    ns.HookScript(map, "OnHide", "OnHide WorldMap.lua:332", function()
        if not DevLog then return end
        for name, count in pairs(most) do DevLog("Map pins", name, count) end
    end)
    ns.SetScript(map, "OnShow", "OnShow WorldMap.lua:336", function(self)
        local wanted = self.wantedMap
        self.wantedMap = nil
        if wanted then self:SetMapID(wanted) end
        if not wanted or self:GetMapID() ~= wanted then self:SetMapID(MapUtil.GetDisplayableMapForPlayer()) end
        MapCanvasMixin.OnShow(self)
    end)
    ns.SetScript(map, "OnHide", "OnHide WorldMap.lua:343", function(self) MapCanvasMixin.OnHide(self) end)
    AddProviders(map)
    -- reveal whole map, levels on zone names (Map/MapExtras.lua)
    if ns.AttachMapExtras then ns.AttachMapExtras(map, map.areaLabelProvider) end
    if ns.AttachWeaponMasters then ns.AttachWeaponMasters(map) end -- #51, Map/WeaponMasters.lua
    if ns.AttachPluginPins then ns.AttachPluginPins(map) end -- MeredanUI_API.AddMapPin, Map/PluginPins.lua
    if ns.AttachSmoothZoom then ns.AttachSmoothZoom(map) end -- stepless wheel zoom, Map/SmoothZoom.lua
    if ns.AttachRetailOverlays then ns.AttachRetailOverlays(map) end -- Retail: Blizzard's map buttons
    return map
end

-- Breadcrumbs --------------------------------------------------------------------------------------

local function Crumbs()
    local UI = ns.UI
    for _, b in ipairs(crumbs.buttons) do b:Hide() end
    for _, s in pairs(crumbs.seps) do s:Hide() end
    local chain = {}
    local mapID = canvas:GetMapID()
    local info = mapID and C_Map.GetMapInfo(mapID)
    while info do
        if info.name and info.name ~= "" then table.insert(chain, 1, info) end
        if info.mapType <= Enum.UIMapType.World or (info.parentMapID or 0) == 0 then break end
        info = C_Map.GetMapInfo(info.parentMapID)
    end
    local prev
    for i, entry in ipairs(chain) do
        local button = crumbs.buttons[i]
        if not button then
            button = CreateFrame("Button", nil, crumbs)
            button:SetHeight(22)
            button.text = UI.Text(button, 13, "LEFT")
            button.text:SetPoint("LEFT")
            button.chevron = UI.Icon(button, "ChevronDown", 10, UI.MUTED)
            button.chevron:SetPoint("LEFT", button.text, "RIGHT", 4, 0)
            ns.SetScript(button, "OnClick", "OnClick WorldMap.lua:377", function(self)
                if self.isLast and self.siblings and #self.siblings > 1 then
                    UI.OpenList(self, self.siblings, canvas:GetMapID(), function(value) canvas:SetMapID(value) end)
                elseif not self.isLast then
                    canvas:SetMapID(self.mapID)
                elseif self.siblings then
                    UI.OpenList(self, self.siblings, canvas:GetMapID(), function(value) canvas:SetMapID(value) end)
                end
            end)
            ns.SetScript(button, "OnEnter", "OnEnter WorldMap.lua:386", function(self) self.text:SetTextColor(unpack(UI.TEXT)) end)
            ns.SetScript(button, "OnLeave", "OnLeave WorldMap.lua:387", function(self) self.text:SetTextColor(unpack(self.isLast and UI.ACCENT or UI.MUTED)) end)
            crumbs.buttons[i] = button
        end
        button.mapID, button.isLast = entry.mapID, i == #chain
        button.text:SetText(entry.name)
        button.text:SetTextColor(unpack(button.isLast and UI.ACCENT or UI.MUTED))
        -- dropdown of neighboring zones (and floors) on the last crumb
        button.siblings = nil
        if button.isLast then
            local list = {}
            local groupID = C_Map.GetMapGroupID(entry.mapID)
            if groupID then
                for _, member in ipairs(C_Map.GetMapGroupMembersInfo(groupID) or {}) do
                    list[#list + 1] = { value = member.mapID, label = member.name }
                end
            elseif (entry.parentMapID or 0) > 0 then
                for _, child in ipairs(C_Map.GetMapChildrenInfo(entry.parentMapID) or {}) do
                    if C_Map.IsMapValidForNavBarDropdown(child.mapID) then list[#list + 1] = { value = child.mapID, label = child.name } end
                end
                table.sort(list, function(a, b) return a.label < b.label end)
            end
            button.siblings = #list > 1 and list or nil
        end
        button.chevron:SetShown(button.isLast and button.siblings ~= nil)
        button:SetWidth(button.text:GetUnboundedStringWidth() + (button.chevron:IsShown() and 16 or 0))
        button:ClearAllPoints()
        if prev then
            local sep = crumbs.seps[i]
            if not sep then
                -- slim arrow instead of ">"
                sep = UI.Icon(crumbs, "ChevronDown", 9, { 0.42, 0.42, 0.42 })
                sep:SetRotation(math.pi / 2)
                crumbs.seps[i] = sep
            end
            sep:ClearAllPoints()
            sep:SetPoint("LEFT", prev, "RIGHT", 10, 0)
            sep:Show()
            button:SetPoint("LEFT", sep, "RIGHT", 10, 0)
        else
            button:SetPoint("LEFT", 0, 0)
        end
        button:Show()
        prev = button
    end
end

-- Quest log ---------------------------------------------------------------------------------------

local function Header(i)
    if headers[i] then return headers[i] end
    local UI = ns.UI
    local header = CreateFrame("Button", nil, logList.child)
    header:SetHeight(28)
    UI.Card(header)
    header.text = UI.Heading(header, 13, "LEFT")
    header.text:SetPoint("LEFT", 8, 0)
    header.sign = UI.Text(header, 14, "RIGHT", UI.MUTED)
    header.sign:SetPoint("RIGHT", -8, 0)
    ns.SetScript(header, "OnClick", "OnClick WorldMap.lua:445", function(self)
        collapsedZones[self.key] = not collapsedZones[self.key] or nil
        window.RefreshLog()
    end)
    headers[i] = header
    return header
end

local function QuestMenu(row)
    local UI = ns.UI
    local questID, title = row.questID, row.questTitle
    local items = {}
    local watched = C_QuestLog.GetQuestWatchType(questID) ~= nil
    items[#items + 1] = { value = "track", label = watched and L["Stop tracking"] or L["Track"] }
    if C_QuestLog.IsPushableQuest(questID) and IsInGroup() then items[#items + 1] = { value = "share", label = L["Share"] } end
    if C_QuestLog.CanAbandonQuest(questID) then items[#items + 1] = { value = "abandon", label = "|cffff6060" .. L["Abandon"] .. "|r" } end
    UI.OpenList(row, items, nil, function(value)
        if value == "track" then
            if watched then C_QuestLog.RemoveQuestWatch(questID) else C_QuestLog.AddQuestWatch(questID) end
        elseif value == "share" then
            -- Addons may not push quests in combat (ADDON_ACTION_BLOCKED, #148)
            if InCombatLockdown() then
                UIErrorsFrame:AddExternalErrorMessage(ERR_NOT_IN_COMBAT)
            else
                QuestLogPushQuest(C_QuestLog.GetLogIndexForQuestID(questID))
            end
        elseif value == "abandon" then
            C_QuestLog.SetSelectedQuest(questID)
            C_QuestLog.SetAbandonQuest()
            StaticPopup_Show("ABANDON_QUEST", title)
        end
    end)
end

-- Rewards of the expanded quest (like our quest frame: cards in two columns) ------------------------
local REWARD_H, REWARD_GAP = 46, 6
local rewardBox, rewardCards, rewardHeaders = nil, {}, {}

local function QualityColor(quality)
    if quality then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        if r then return r, g, b end
    end
    return 1, 1, 1
end

local function RewardCard(i)
    if rewardCards[i] then return rewardCards[i] end
    local UI = ns.UI
    local card = CreateFrame("Button", nil, rewardBox)
    card:SetHeight(REWARD_H)
    card.bg = UI.Box(card, { 1, 1, 1, 0.04 })
    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(34, 34)
    holder:SetPoint("LEFT", 6, 0)
    ns.AddSlotBackground(holder)
    card.border = ns.AddItemFrame(holder, nil, 2)
    card.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, card.icon, nil, 2)
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.count = ns.CreateText(holder, 11, "RIGHT", "OUTLINE")
    card.count:SetPoint("BOTTOMRIGHT", -2, 2)
    card.name = UI.Text(card, 12, "LEFT")
    card.name:SetPoint("LEFT", holder, "RIGHT", 8, 0)
    card.name:SetPoint("RIGHT", -6, 0)
    card.name:SetWordWrap(true)
    card.name:SetMaxLines(2)
    ns.SetScript(card, "OnEnter", "OnEnter WorldMap.lua:512", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0.08)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetQuestLogItem(self.kind, self.index, self.questID)
        ns.ShowItemCompare(GameTooltip)
        GameTooltip:Show()
        self.UpdateTooltip = self:GetScript("OnEnter") -- refresh while Shift is pressed over the card
    end)
    ns.SetScript(card, "OnLeave", "OnLeave WorldMap.lua:520", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0.04)
        GameTooltip:Hide()
    end)
    ns.SetScript(card, "OnClick", "OnClick WorldMap.lua:524", function(self)
        local link = GetQuestLogItemLink(self.kind, self.index, self.questID)
        if link then HandleModifiedItemClick(link) end
    end)
    rewardCards[i] = card
    return card
end

-- fills rewards below `anchor` in `row`, returns the height (0 = none)
local function FillRewards(row, anchor, questID, width)
    local UI = ns.UI
    if not rewardBox then
        rewardBox = CreateFrame("Frame", nil, row)
        rewardBox.extra = UI.Text(rewardBox, 12, "LEFT")
    end
    rewardBox:SetParent(row)
    rewardBox:ClearAllPoints()
    rewardBox:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12)
    rewardBox:SetWidth(width)
    local groups = {}
    local function Items(kind, num, getter)
        local list = {}
        for i = 1, num do
            local name, texture, count, quality, isUsable = getter(i, questID)
            if name then list[#list + 1] = { kind = kind, index = i, name = name, texture = texture, count = count, quality = quality, usable = isUsable } end
        end
        return list
    end
    local choices = Items("choice", GetNumQuestLogChoices(questID) or 0, GetQuestLogChoiceInfo)
    if #choices > 0 then groups[#groups + 1] = { title = #choices > 1 and L["Choose a reward"] or L["You receive"], items = choices } end
    local rewards = Items("reward", GetNumQuestLogRewards(questID) or 0, GetQuestLogRewardInfo)
    if #rewards > 0 then groups[#groups + 1] = { title = #choices > 0 and L["You also receive"] or L["You receive"], items = rewards } end

    local y, n = 0, 0
    local cardW = (width - REWARD_GAP) / 2
    for gi, group in ipairs(groups) do
        local header = rewardHeaders[gi]
        if not header then
            header = UI.Heading(rewardBox, 12, "LEFT")
            rewardHeaders[gi] = header
        end
        header:SetText(group.title)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", 0, -y)
        header:Show()
        y = y + header:GetStringHeight() + 6
        for i, item in ipairs(group.items) do
            n = n + 1
            local card = RewardCard(n)
            card.kind, card.index, card.questID = item.kind, item.index, questID
            card.icon:SetTexture(item.texture)
            card.icon:SetVertexColor(1, item.usable == false and 0.25 or 1, item.usable == false and 0.25 or 1)
            card.count:SetText(item.count and item.count > 1 and item.count or "")
            local r, g, b = QualityColor(item.quality)
            card.name:SetText(item.name)
            card.name:SetTextColor(r, g, b)
            if item.quality and item.quality >= Enum.ItemQuality.Uncommon then ns.PaintItemEdges(card.border, r, g, b, 1) else ns.PaintItemEdges(card.border) end
            card:SetWidth(cardW)
            card:ClearAllPoints()
            local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
            card:SetPoint("TOPLEFT", col * (cardW + REWARD_GAP), -(y + line * (REWARD_H + REWARD_GAP)))
            card:Show()
        end
        local lines = math.ceil(#group.items / 2)
        y = y + lines * REWARD_H + math.max(lines - 1, 0) * REWARD_GAP + 10
    end
    for i = #groups + 1, #rewardHeaders do rewardHeaders[i]:Hide() end
    for i = n + 1, #rewardCards do rewardCards[i]:Hide() end

    -- XP and money
    local extras = {}
    local xp = GetQuestLogRewardXP(questID)
    if xp and xp > 0 then extras[#extras + 1] = L["%d XP"]:format(xp) end
    local money = GetQuestLogRewardMoney(questID)
    if money and money > 0 then extras[#extras + 1] = GetMoneyString(money, true) end
    if #extras > 0 then
        rewardBox.extra:SetText("|cff8ecbb4" .. (#groups > 0 and L["Also"] or L["You receive"]) .. "|r   " .. table.concat(extras, "    "))
        rewardBox.extra:ClearAllPoints()
        rewardBox.extra:SetPoint("TOPLEFT", 0, -y)
        rewardBox.extra:Show()
        y = y + rewardBox.extra:GetStringHeight() + 4
    else
        rewardBox.extra:Hide()
    end
    if y == 0 then rewardBox:Hide() return 0 end
    rewardBox:SetHeight(y)
    rewardBox:Show()
    return 12 + y
end

-- Buttons of the expanded quest: share, abandon (icons like Blizzard, text in tooltip)
local questActions

local function ActionButton(parent, icon, color, label, onClick)
    local UI = ns.UI
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(22, 22)
    UI.Bevel(button)
    button.icon = UI.Icon(button, icon, 14, color)
    button.icon:SetPoint("CENTER")
    button.color = color
    button:SetMotionScriptsWhileDisabled(true)
    ns.SetScript(button, "OnClick", "OnClick WorldMap.lua:626", onClick)
    ns.SetScript(button, "OnEnter", "OnEnter WorldMap.lua:627", function(self)
        self.muiBevel("hover")
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(label, self.color[1], self.color[2], self.color[3])
        if not self:IsEnabled() and self.why then GameTooltip:AddLine(self.why, 0.6, 0.6, 0.6, true) end
        GameTooltip:Show()
    end)
    ns.SetScript(button, "OnLeave", "OnLeave WorldMap.lua:634", function(self)
        self.muiBevel("normal")
        GameTooltip:Hide()
    end)
    return button
end

local function SetActionEnabled(button, on, why)
    button:SetEnabled(on)
    button.why = why
    if on then button.icon:SetVertexColor(unpack(button.color)) else button.icon:SetVertexColor(0.35, 0.35, 0.35) end
end

-- places the buttons below `anchor` in `row`, returns the height
local function FillActions(row, anchor, questID)
    if not questActions then
        questActions = CreateFrame("Frame", nil, row)
        questActions:SetSize(50, 22)
        questActions.abandon = ActionButton(questActions, "Close", { 0.9, 0.25, 0.25 }, ABANDON_QUEST_ABBREV or L["Abandon"], function()
            local id = questActions.questID
            C_QuestLog.SetSelectedQuest(id)
            C_QuestLog.SetAbandonQuest()
            StaticPopup_Show("ABANDON_QUEST", C_QuestLog.GetTitleForQuestID(id) or "")
        end)
        questActions.abandon:SetPoint("RIGHT")
        questActions.share = ActionButton(questActions, "Friends", ns.UI.TEXT, SHARE_QUEST_ABBREV or L["Share"], function()
            if InCombatLockdown() then -- blocked for addons in combat (#148)
                UIErrorsFrame:AddExternalErrorMessage(ERR_NOT_IN_COMBAT)
                return
            end
            QuestLogPushQuest(C_QuestLog.GetLogIndexForQuestID(questActions.questID))
        end)
        questActions.share:SetPoint("RIGHT", questActions.abandon, "LEFT", -6, 0)
        if ns.IS_RETAIL then
            -- like Blizzard's path button on the quest details page: the map shows the next waypoint
            questActions.way = ActionButton(questActions, "Navigation", { 1, 0.82, 0 }, QUEST_WAYPOINT_ROUTE or L["Show the way"], function()
                local id = questActions.questID
                C_SuperTrack.SetSuperTrackedQuestID(id)
                local mapID = C_QuestLog.GetNextWaypoint and C_QuestLog.GetNextWaypoint(id)
                if mapID and mapID > 0 then canvas:SetMapID(mapID) end
                EventRegistry:TriggerEvent("MapCanvas.PingQuestID", id)
            end)
            questActions.way:SetPoint("RIGHT", questActions.share, "LEFT", -6, 0)
            questActions:SetWidth(78)
        end
    end
    questActions.questID = questID
    questActions:SetParent(row)
    questActions:ClearAllPoints()
    questActions:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -10)
    SetActionEnabled(questActions.abandon, C_QuestLog.CanAbandonQuest(questID), nil)
    local pushable = C_QuestLog.IsPushableQuest(questID)
    SetActionEnabled(questActions.share, pushable and IsInGroup(),
        not pushable and L["This quest can't be shared."] or L["You're not in a group."])
    questActions:Show()
    return 10 + 22
end

local function Row(i)
    if rows[i] then return rows[i] end
    local UI = ns.UI
    local row = CreateFrame("Button", nil, logList.child)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.strip = row:CreateTexture(nil, "ARTWORK")
    row.strip:SetPoint("TOPLEFT")
    row.strip:SetPoint("BOTTOMLEFT")
    row.strip:SetWidth(2)
    -- ready to turn in: subtle green background
    row.ready = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.ready:SetAllPoints()
    row.ready:SetColorTexture(0.56, 0.8, 0.71, 0.07)
    row.ready:Hide()
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.04)
    row.hover:Hide()
    row.sign = UI.Text(row, 15, "CENTER")
    row.sign:SetPoint("TOPLEFT", 6, -6)
    row.sign:SetWidth(18)
    row.title = UI.Text(row, 13, "LEFT")
    row.title:SetPoint("TOPLEFT", 30, -7)
    row.title:SetPoint("RIGHT", -28, 0)
    row.title:SetWordWrap(false)
    row.goals = UI.Text(row, 12, "LEFT", UI.MUTED)
    row.goals:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -4)
    row.goals:SetPoint("RIGHT", -28, 0)
    row.goals:SetWordWrap(true)
    row.goals:SetSpacing(3)
    row.desc = UI.Text(row, 12, "LEFT", { 0.79, 0.78, 0.75 })
    row.desc:SetPoint("TOPLEFT", row.goals, "BOTTOMLEFT", 0, -6)
    row.desc:SetPoint("RIGHT", -28, 0)
    row.desc:SetWordWrap(true)
    row.desc:SetSpacing(2)
    -- track checkbox
    row.track = CreateFrame("Button", nil, row)
    row.track:SetSize(14, 14)
    row.track:SetPoint("TOPRIGHT", -6, -8)
    UI.CheckBg(row.track)
    row.tick = UI.CheckFill(row.track) -- filled box when on, like the settings
    if ns.IS_RETAIL then
        -- done on another character of the account (Blizzard: AccountCompletedNotice)
        row.account = CreateFrame("Frame", nil, row)
        row.account:SetSize(16, 16)
        row.account:SetPoint("RIGHT", row.track, "LEFT", -6, 0)
        UI.Icon(row.account, "Check", 12, UI.ACCENT):SetPoint("CENTER")
        row.account:EnableMouse(true)
        ns.SetScript(row.account, "OnEnter", "OnEnter WorldMap.lua:Account", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(ACCOUNT_COMPLETED_QUEST_NOTICE or L["Already done on your account"], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        ns.SetScript(row.account, "OnLeave", "OnLeave WorldMap.lua:Account", function() GameTooltip:Hide() end)
        row.title:SetPoint("RIGHT", -46, 0)
    end
    ns.SetScript(row.track, "OnClick", "OnClick WorldMap.lua:721", function()
        if C_QuestLog.GetQuestWatchType(row.questID) then C_QuestLog.RemoveQuestWatch(row.questID) else C_QuestLog.AddQuestWatch(row.questID) end
    end)
    ns.SetScript(row, "OnEnter", "OnEnter WorldMap.lua:724", function(self) self.hover:Show() end)
    ns.SetScript(row, "OnLeave", "OnLeave WorldMap.lua:725", function(self) self.hover:SetShown(self.questID == expandedQuest) end) -- expanded quest keeps its gray highlight
    ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:726", function(self, button)
        if IsModifiedClick("CHATLINK") then
            local link = GetQuestLink(self.questID)
            if link and ChatFrameUtil and ChatFrameUtil.InsertLink then ChatFrameUtil.InsertLink(link) end
            return
        end
        if button == "RightButton" then return QuestMenu(self) end
        -- click: map to the quest, set focus, expand/collapse text
        expandedQuest = expandedQuest ~= self.questID and self.questID or nil
        listTracked = self.questID
        C_SuperTrack.SetSuperTrackedQuestID(self.questID)
        local mapID = GetQuestUiMapID and GetQuestUiMapID(self.questID)
        if mapID and mapID > 0 then canvas:SetMapID(mapID) end
        EventRegistry:TriggerEvent("MapCanvas.PingQuestID", self.questID)
        window.RefreshLog()
    end)
    rows[i] = row
    return row
end

-- Filter (icon next to the search; text only in the menu) ------------------------------------------
local QUEST_FILTERS = {
    { key = "thisMap", label = "Only this map" },
    { key = "hideGray", label = "Hide gray quests" },
    { key = "readyFirst", label = "Ready to turn in first" },
    { key = "trackedOnly", label = "Only tracked" },
    { key = "hideGroup", label = "Hide group and dungeon quests" },
}
local filterButton, filterMenu
local UpdateCleanButton -- quest log cleanup (below)
local trackAll, visibleQuests = nil, {}

local function Filters()
    ns.db.mapQuestFilters = ns.db.mapQuestFilters or {}
    return ns.db.mapQuestFilters
end

local function AnyFilter()
    for _, entry in ipairs(QUEST_FILTERS) do
        if Filters()[entry.key] then return true end
    end
    return false
end

-- is the quest on the shown map (or one of its child maps)?
local function OnShownMap(questID, zoneName)
    local shown = canvas:GetMapID()
    local mapID = GetQuestUiMapID and GetQuestUiMapID(questID)
    if mapID and mapID > 0 then
        for _ = 1, 10 do
            if mapID == shown then return true end
            local info = C_Map.GetMapInfo(mapID)
            mapID = info and info.parentMapID
            if not mapID or mapID == 0 then break end
        end
        return false
    end
    -- no map point: compare the zone header with the map name
    local info = C_Map.GetMapInfo(shown)
    return info ~= nil and info.name == zoneName
end

local function PassesFilters(info, zoneName, complete)
    local f = Filters()
    if f.trackedOnly and C_QuestLog.GetQuestWatchType(info.questID) == nil then return false end
    if f.hideGray and not complete then
        local difficulty = C_PlayerInfo.GetContentDifficultyQuestForPlayer and C_PlayerInfo.GetContentDifficultyQuestForPlayer(info.questID)
        if Enum.RelativeContentDifficulty and difficulty == Enum.RelativeContentDifficulty.Trivial then return false end
    end
    if f.hideGroup and ns.IsGroupQuest(info) then return false end
    if f.thisMap and not OnShownMap(info.questID, zoneName) then return false end
    return true
end

local function LayoutLog()
    if not (window and window:IsShown()) then return end
    local query = strtrim(logSearch:GetText() or ""):lower()
    local width = logList:GetWidth()
    local y, r, h = 0, 0, 0
    local zone, zoneKey
    local numQuests = 0
    local superTracked = C_SuperTrack.GetSuperTrackedQuestID()
    local anyExpanded = false
    local targetY
    -- collect zones with their (filtered) quests
    local zones, current = {}, nil
    local readyFirst = Filters().readyFirst
    for index = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(index)
        if info and info.isHeader then
            current = { info = info, quests = {} }
            zones[#zones + 1] = current
        elseif info and not info.isHidden and not info.isTask and info.questID and info.questID > 0 then
            numQuests = numQuests + 1
            if not current then
                current = { info = { title = "", isHeader = true }, quests = {} }
                zones[#zones + 1] = current
            end
            -- searched quest: expand its zone so it is visible
            if info.questID == scrollToQuest then collapsedZones[current.info.title] = nil end
            local complete = C_QuestLog.IsComplete(info.questID) or C_QuestLog.ReadyForTurnIn(info.questID)
            local matches = query == "" or (info.title or ""):lower():find(query, 1, true)
            if matches and PassesFilters(info, current.info.title, complete) then
                current.quests[#current.quests + 1] = { info = info, complete = complete, order = #current.quests }
            end
        end
    end
    local entries = {}
    wipe(visibleQuests)
    for _, z in ipairs(zones) do
        for _, q in ipairs(z.quests) do visibleQuests[#visibleQuests + 1] = q.info.questID end
        if #z.quests > 0 then
            if readyFirst then
                table.sort(z.quests, function(a, b)
                    if a.complete ~= b.complete then return a.complete end
                    return a.order < b.order
                end)
            end
            entries[#entries + 1] = z.info
            for _, q in ipairs(z.quests) do entries[#entries + 1] = q.info end
        end
    end

    for _, info in ipairs(entries) do
        if info.isHeader then
            zone, zoneKey = info.title, info.title
            if query == "" and zone ~= "" and ns.IS_RETAIL and info.campaignID and info.campaignID > 0 and ns.CampaignHeader then
                -- Retail campaign: card with chapter progress and "Story" (Map/RetailPanes.lua)
                local card = ns.CampaignHeader(logList.child, info.campaignID, function()
                    collapsedZones[zoneKey] = not collapsedZones[zoneKey] or nil
                    window.RefreshLog()
                end)
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", 0, -y - (y > 0 and 6 or 0))
                card:SetWidth(width)
                card:Show()
                y = y + card:GetHeight() + (y > 0 and 6 or 0) + ROW_GAP
            elseif query == "" and zone ~= "" then
                h = h + 1
                local header = Header(h)
                header.key = zoneKey
                header.text:SetText(zone)
                header.sign:SetText(collapsedZones[zoneKey] and "+" or "−")
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", 0, -y - (y > 0 and 6 or 0))
                header:SetWidth(width)
                header:Show()
                y = y + 28 + (y > 0 and 6 or 0) + ROW_GAP
            end
        else
            if query ~= "" or not collapsedZones[zoneKey] then
                r = r + 1
                local row = Row(r)
                row.questID, row.questTitle = info.questID, info.title
                local complete = C_QuestLog.IsComplete(info.questID) or C_QuestLog.ReadyForTurnIn(info.questID)
                local color = ns.QuestColor(info.questID)
                row.strip:SetColorTexture(color.r, color.g, color.b, 1)
                row.sign:SetText(complete and "?" or "!")
                row.ready:SetShown(complete)
                -- sign and level like the tracker (difficulty color, "+" for elite)
                row.sign:SetTextColor(unpack(complete and { 1, 0.82, 0 } or { color.r, color.g, color.b }))
                if ns.IS_RETAIL then
                    -- Retail quest types like Blizzard's icons: campaign, important, meta, recurring, legendary
                    local kind = not complete and ns.RetailQuestKind and ns.RetailQuestKind(info.questID)
                    if kind then
                        row.sign:SetText(kind.sign)
                        row.sign:SetTextColor(unpack(kind.color))
                    end
                    local onAccount = C_QuestLog.IsQuestFlaggedCompletedOnAccount and C_QuestLog.IsQuestFlaggedCompletedOnAccount(info.questID)
                    row.account:SetShown(onAccount and true or false)
                end
                row.title:SetText(ns.QuestLevelText(info, color) .. (info.title or ""))
                row.title:SetTextColor(color.r, color.g, color.b)
                if info.questID == superTracked then row.title:SetTextColor(1, 1, 1) end
                -- objectives
                local lines = {}
                for _, obj in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
                    if obj.text and obj.text ~= "" then
                        lines[#lines + 1] = (obj.finished and "|cff8ecbb4" or "") .. obj.text .. (obj.finished and "|r" or "")
                    end
                end
                if #lines == 0 and complete then lines[1] = "|cff8ecbb4" .. (QUEST_WATCH_QUEST_READY or L["Ready to turn in"]) .. "|r" end
                row.goals:SetWidth(width - 58)
                row.goals:SetText(table.concat(lines, "\n"))
                -- expanded: quest text
                local expanded = expandedQuest == info.questID
                row.desc:SetShown(expanded)
                row.hover:SetShown(expanded or row:IsMouseOver())
                local rewardsH = 0
                if expanded then
                    C_QuestLog.SetSelectedQuest(info.questID)
                    local text = GetQuestLogQuestText()
                    row.desc:SetWidth(width - 58)
                    row.desc:SetText(text or "")
                    rewardsH = FillRewards(row, row.desc, info.questID, width - 58)
                    rewardsH = rewardsH + FillActions(row, rewardsH > 0 and rewardBox or row.desc, info.questID)
                    anyExpanded = true
                end
                row.tick:SetShown(C_QuestLog.GetQuestWatchType(info.questID) ~= nil)
                local height = 7 + row.title:GetStringHeight() + 4 + (#lines > 0 and row.goals:GetStringHeight() or 0)
                    + (expanded and (6 + row.desc:GetStringHeight() + rewardsH) or 0) + 8
                row:SetHeight(height)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetWidth(width)
                row:Show()
                if info.questID == scrollToQuest then targetY = y end
                y = y + height + ROW_GAP
            end
        end
    end
    if rewardBox and not anyExpanded then rewardBox:Hide() end
    if questActions and not anyExpanded then questActions:Hide() end
    for i = r + 1, #rows do rows[i]:Hide() end
    for i = h + 1, #headers do headers[i]:Hide() end
    if ns.CampaignHeaderDone then ns.CampaignHeaderDone() end -- hides cards not used this pass
    logList:SetContentHeight(y)
    if targetY then logList:ScrollTo(targetY - 6) end
    scrollToQuest = nil
    if trackAll then trackAll.Update() end
    UpdateCleanButton()
    logCount:SetText("|cffe8e6de" .. numQuests .. "|r/" .. C_QuestLog.GetMaxNumQuestsCanAccept()) -- numbers only, text in tooltip
end

LayoutLog = ns.PerfProbe("Map: quest log layout", LayoutLog) -- named for the stutter recorder (opening the map)

local function RefreshLog()
    if pendingLog then return end
    pendingLog = true
    ns.After("Timer WorldMap.lua:933", 0, function()
        pendingLog = nil
        LayoutLog()
    end)
end
RefreshLog = ns.PerfProbe("Map: quest log refresh", RefreshLog)

-- Header, footer, coordinates ---------------------------------------------------------------------

OnMapChanged = ns.PerfProbe("Map: map changed", function()
    if not (window and window:IsShown()) then return end
    Crumbs()
    if ns.DungeonPanel then ns.DungeonPanel.Refresh() end
    local dungeon = ns.DungeonMapView and ns.DungeonMapView.CurrentName()
    if dungeon then
        footer:SetText(dungeon)
        return
    end
    if Filters().thisMap then RefreshLog() end
    local mapID = canvas:GetMapID()
    local info = C_Map.GetMapInfo(mapID)
    local text = info and info.name or ""
    local low, high
    if ns.ZoneLevels then low, high = ns.ZoneLevels(mapID) end -- Forever: own table (Map/MapExtras.lua)
    if low and high and high > 0 then
        text = text .. "  ·  " .. (low == high and L["Level %d"]:format(low) or L["Level %d–%d"]:format(low, high))
    end
    footer:SetText(text)
end)

local function UpdateCoords()
    local mapID = canvas:GetMapID()
    local position = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    local text = ""
    if position then
        local x, y = position:GetXY()
        if x and not issecretvalue(x) and (x > 0 or y > 0) then text = ("%.1f, %.1f"):format(x * 100, y * 100) end
    end
    if canvas:IsCanvasMouseFocus() then
        local mx, my = canvas:GetNormalizedCursorPosition()
        if mx and mx >= 0 and mx <= 1 and my >= 0 and my <= 1 then
            text = text .. (text ~= "" and "  " or "") .. "|cff99978f" .. L["Mouse"] .. " " .. ("%.1f, %.1f"):format(mx * 100, my * 100) .. "|r"
        end
    end
    coords.text:SetText(text)
    coords:SetShown(text ~= "")
    coords:SetWidth(coords.text:GetUnboundedStringWidth() + 20)
end

local function SetPinMode(on)
    pinMode = on
    canvas:TriggerEvent("WaypointLocationToggleUpdate", on)
    for _, e in ipairs(pinButton.active) do e:SetShown(on) end
end

local CVAR_OPTIONS = {
    -- short labels (long ones overflowed)
    { cvar = "questPOI", label = "Quest objectives" },
    { cvar = "showDungeonEntrancesOnMap", label = "Dungeon entrances" },
    { db = "mapReveal", label = "Whole map" },          -- Map/MapExtras.lua: reveal whole map
    { db = "mapZoneLevels", label = "Level and faction" }, -- Map/MapExtras.lua: on zone names
    { db = "mapFadeMoving", label = "Fade while moving" },
}

local function CreateOptions()
    local UI = ns.UI
    options = CreateFrame("Frame", nil, window)
    options:SetSize(240, #CVAR_OPTIONS * 28 + 12)
    options:SetPoint("TOPRIGHT", optionsButton, "BOTTOMRIGHT", 0, -4)
    options:SetFrameStrata("DIALOG")
    UI.Box(options, ns.STYLE.panelColor, true)
    ns.RuneFrame(options, { small = true })
    options:Hide()
    local widest = 0
    for i, entry in ipairs(CVAR_OPTIONS) do
        local row = CreateFrame("Button", nil, options)
        row:SetHeight(28)
        row:SetPoint("TOPLEFT", 0, -6 - (i - 1) * 28)
        row:SetPoint("RIGHT", options, "RIGHT")
        local hover = row:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        local box = CreateFrame("Frame", nil, row)
        box:SetSize(14, 14)
        box:SetPoint("LEFT", 12, 0)
        UI.CheckBg(box)
        local tick = UI.CheckFill(box) -- filled box when on, like the settings
        local text = UI.Text(row, 13, "LEFT")
        text:SetPoint("LEFT", box, "RIGHT", 10, 0)
        text:SetText(L[entry.label])
        widest = math.max(widest, text:GetUnboundedStringWidth())
        local function IsOn()
            if entry.db then return ns.db[entry.db] ~= false end
            return GetCVarBool(entry.cvar)
        end
        row.Update = function() tick:SetShown(IsOn()) end
        ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:1029", function()
            if entry.db then
                ns.db[entry.db] = not IsOn()
                if canvas.RefreshReveal then canvas:RefreshReveal() end
            else
                SetCVar(entry.cvar, GetCVarBool(entry.cvar) and "0" or "1")
            end
            row.Update()
            canvas:RefreshAllDataProviders()
        end)
        options[i] = row
    end
    options:SetWidth(math.max(160, math.ceil(widest) + 60)) -- never narrower than the text
    options:RegisterEvent("GLOBAL_MOUSE_DOWN")
    ns.SetScript(options, "OnEvent", "OnEvent WorldMap.lua:1043", function(self)
        if self:IsShown() and not self:IsMouseOver() and not optionsButton:IsMouseOver() then self:Hide() end
    end)
end

local function UpdateFilterButton()
    local on = AnyFilter()
    filterButton.icon:SetVertexColor(unpack(on and ns.UI.ACCENT or ns.UI.TEXT))
end

local function CreateFilterMenu()
    local UI = ns.UI
    filterMenu = CreateFrame("Frame", nil, window)
    filterMenu:SetPoint("TOPRIGHT", filterButton, "BOTTOMRIGHT", 0, -4)
    filterMenu:SetFrameStrata("DIALOG")
    UI.Box(filterMenu, ns.STYLE.panelColor, true)
    ns.RuneFrame(filterMenu, { small = true })
    filterMenu:Hide()
    local widest = 0
    for i, entry in ipairs(QUEST_FILTERS) do
        local row = CreateFrame("Button", nil, filterMenu)
        row:SetHeight(28)
        row:SetPoint("TOPLEFT", 0, -6 - (i - 1) * 28)
        row:SetPoint("RIGHT", filterMenu, "RIGHT")
        local hover = row:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        local box = CreateFrame("Frame", nil, row)
        box:SetSize(14, 14)
        box:SetPoint("LEFT", 12, 0)
        UI.CheckBg(box)
        local tick = UI.CheckFill(box) -- filled box when on, like the settings
        local text = UI.Text(row, 13, "LEFT")
        text:SetPoint("LEFT", box, "RIGHT", 10, 0)
        text:SetText(L[entry.label])
        widest = math.max(widest, text:GetUnboundedStringWidth())
        row.Update = function() tick:SetShown(Filters()[entry.key] == true) end
        ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:1080", function()
            Filters()[entry.key] = not Filters()[entry.key] or nil
            row.Update()
            UpdateFilterButton()
            RefreshLog()
        end)
        filterMenu[i] = row
    end
    filterMenu:SetSize(math.ceil(widest) + 60, #QUEST_FILTERS * 28 + 12)
    filterMenu:RegisterEvent("GLOBAL_MOUSE_DOWN")
    ns.SetScript(filterMenu, "OnEvent", "OnEvent WorldMap.lua:1090", function(self)
        if self:IsShown() and not self:IsMouseOver() and not filterButton:IsMouseOver() then self:Hide() end
    end)
end

-- Quest log cleanup: lists gray quests (trivial for the player, not finished, abandonable) with a
-- check box each; abandons the checked ones after a confirmation. AbandonQuest is not protected;
-- the quests go one after another with a short pause so the server keeps up.
local cleanButton, cleanPanel
local CLEAN_ROW, CLEAN_MAX_ROWS = 26, 12

local function GrayQuests()
    local list = {}
    local trivial = Enum.RelativeContentDifficulty and Enum.RelativeContentDifficulty.Trivial
    if not (trivial and C_PlayerInfo.GetContentDifficultyQuestForPlayer) then return list end
    for index = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(index)
        local id = info and not info.isHeader and not info.isHidden and info.questID
        if id and id > 0 and not (C_QuestLog.IsComplete(id) or C_QuestLog.ReadyForTurnIn(id))
            and C_QuestLog.CanAbandonQuest(id)
            and C_PlayerInfo.GetContentDifficultyQuestForPlayer(id) == trivial then
            list[#list + 1] = { id = id, title = info.title or "", level = info.level }
        end
    end
    return list
end

function UpdateCleanButton()
    if not cleanButton then return end
    local any = #GrayQuests() > 0
    cleanButton:SetAlpha(any and 1 or 0.35)
end

local function AbandonQueue(ids)
    local i = 0
    local function Next()
        i = i + 1
        local id = ids[i]
        if not id then return RefreshLog() end
        if C_QuestLog.GetLogIndexForQuestID(id) then
            C_QuestLog.SetSelectedQuest(id)
            C_QuestLog.SetAbandonQuest()
            C_QuestLog.AbandonQuest()
        end
        ns.After("Timer WorldMap.lua:1134", 0.25, Next)
    end
    Next()
end

StaticPopupDialogs["MEREDANUI_ABANDON_GRAY"] = {
    text = L["Abandon %d gray quests?"],
    button1 = YES, button2 = NO,
    OnAccept = function(_, ids) AbandonQueue(ids) end,
    showAlert = 1, timeout = 0, hideOnEscape = 1,
}

local function FillCleanPanel()
    local UI = ns.UI
    local quests = GrayQuests()
    local p = cleanPanel
    p.checked = p.checked or {}
    for _, row in ipairs(p.rows) do row:Hide() end
    local shown = math.min(#quests, CLEAN_MAX_ROWS)
    local width = 300
    for i, q in ipairs(quests) do
        local row = p.rows[i]
        if not row then
            row = CreateFrame("Button", nil, p.list.child)
            row:SetHeight(CLEAN_ROW)
            local hover = row:CreateTexture(nil, "HIGHLIGHT")
            hover:SetAllPoints()
            hover:SetColorTexture(1, 1, 1, 0.06)
            row.box = CreateFrame("Frame", nil, row)
            row.box:SetSize(14, 14)
            row.box:SetPoint("LEFT", 8, 0)
            UI.CheckBg(row.box)
            row.tick = UI.CheckFill(row.box) -- filled box when on, like the settings
            row.text = UI.Text(row, 13, "LEFT", { 0.62, 0.62, 0.62 })
            row.text:SetPoint("LEFT", row.box, "RIGHT", 10, 0)
            row.text:SetPoint("RIGHT", -8, 0)
            row.text:SetWordWrap(false)
            ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:1171", function(self)
                p.checked[self.questID] = not p.checked[self.questID]
                self.tick:SetShown(p.checked[self.questID])
                p.Update()
            end)
            p.rows[i] = row
        end
        row.questID = q.id
        if p.checked[q.id] == nil then p.checked[q.id] = true end
        row.tick:SetShown(p.checked[q.id])
        row.text:SetText(q.level and ("[" .. q.level .. "] " .. q.title) or q.title)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1) * CLEAN_ROW)
        row:SetWidth(width - 24)
        row:Show()
    end
    p.quests = quests
    p.empty:SetShown(#quests == 0)
    p.list.child:SetSize(width - 24, math.max(1, #quests * CLEAN_ROW))
    p.list:SetHeight(math.max(CLEAN_ROW, shown * CLEAN_ROW))
    p:SetSize(width, 44 + math.max(CLEAN_ROW, shown * CLEAN_ROW) + 48)
    p.Update()
end

local function CreateCleanPanel()
    local UI = ns.UI
    local p = CreateFrame("Frame", nil, window)
    cleanPanel = p
    p.rows = {}
    p:SetPoint("TOPRIGHT", cleanButton, "BOTTOMRIGHT", 0, -4)
    p:SetFrameStrata("DIALOG")
    UI.Box(p, ns.STYLE.panelColor, true)
    ns.RuneFrame(p, { small = true })
    p:Hide()
    local title = UI.Heading(p, 13, "LEFT")
    title:SetPoint("TOPLEFT", 12, -14)
    title:SetText(L["Gray quests"])
    p.list = UI.ScrollArea(p)
    p.list:SetPoint("TOPLEFT", 4, -40)
    p.list:SetPoint("RIGHT", -8, 0)
    p.empty = UI.Text(p, 13, "LEFT", UI.MUTED)
    p.empty:SetPoint("TOPLEFT", 12, -46)
    p.empty:SetText(L["No gray quests in your log."])
    p.abandon = UI.Button(p, "", function()
        local ids = {}
        for _, q in ipairs(p.quests or {}) do
            if p.checked[q.id] then ids[#ids + 1] = q.id end
        end
        if #ids == 0 then return end
        p:Hide()
        StaticPopup_Show("MEREDANUI_ABANDON_GRAY", #ids, nil, ids)
    end, 200)
    p.abandon:SetPoint("BOTTOM", 0, 12)
    p.Update = function()
        local n = 0
        for _, q in ipairs(p.quests or {}) do if p.checked[q.id] then n = n + 1 end end
        p.abandon.Text:SetText(L["Abandon"] .. (n > 0 and (" (" .. n .. ")") or ""))
        p.abandon:SetEnabled(n > 0)
        p.abandon:SetAlpha(n > 0 and 1 or 0.5)
        p.abandon:SetShown(#(p.quests or {}) > 0)
    end
    p:RegisterEvent("GLOBAL_MOUSE_DOWN")
    ns.SetScript(p, "OnEvent", "OnEvent WorldMap.lua:1233", function(self)
        if self:IsShown() and not self:IsMouseOver() and not cleanButton:IsMouseOver() then self:Hide() end
    end)
end

-- Large window (map + quest log, centred) or small map (map art only, left above the chat)
function ApplyMode()
    local compact = ns.db.mapCompact == true
    head:SetShown(not compact)
    logPane:SetShown(not compact)
    windowRune:SetShown(not compact)
    compactBar:SetShown(compact)
    compactGrip:SetShown(compact)
    obstacle:SetShown(compact)
    options:Hide()
    if filterMenu then filterMenu:Hide() end
    if cleanPanel then cleanPanel:Hide() end
    holder:ClearAllPoints()
    window:ClearAllPoints()
    -- no outer frame on the small map: clamp to the map itself (RuneFrame widened it by the frame reach)
    local reach = compact and 0 or ns.WindowFrameReach()
    window:SetClampRectInsets(-reach, reach, reach, -reach)
    if compact then
        window:SetSize(CompactSize())
        holder:SetAllPoints(window)
        -- same bottom line as the windows above the chat; no outer frame, so flush with the chat's edge
        window:SetPoint("BOTTOMLEFT", ChatFrame1, "TOPLEFT", 0, ns.Snap(90))
    else
        window:SetSize(WIDTH, HEIGHT)
        holder:SetPoint("TOPLEFT", PAD, -PAD - 44)
        holder:SetPoint("BOTTOMRIGHT", -PAD - LOG_W - 14, 40)
        window:SetPoint("CENTER", 0, 30)
    end
    if not window:IsShown() then return end
    if not compact then LayoutLog() end
    -- new size: rebuild zoom levels next frame (after layout) and show the whole map
    ns.After("Timer WorldMap.lua:1269", 0, function()
        if window:IsShown() and canvas:GetMapID() then
            canvas.ScrollContainer:CreateZoomLevels()
            canvas:ResetZoom()
        end
    end)
    if ns.RelayoutWindows then ns.After("Timer WorldMap.lua:1275", 0, ns.RelayoutWindows) end
end

function SetCompact(on)
    ns.db.mapCompact = on
    GameTooltip:Hide()
    ApplyMode()
end

local function CreateWindow()
    local UI = ns.UI
    window = CreateFrame("Frame", "MeredanUIWorldMap", UIParent)
    window:SetSize(WIDTH, HEIGHT)
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:EnableMouse(true)
    window:SetClampedToScreen(true)
    window:SetPoint("CENTER", 0, 30)
    window:Hide()
    UI.Box(window, ns.STYLE.panelColor, true)
    windowRune = ns.RuneFrame(window)
    tinsert(UISpecialFrames, "MeredanUIWorldMap")
    window.RefreshLog = RefreshLog
    ns.layoutFrames.worldmap = window

    -- header (drag handle)
    head = CreateFrame("Frame", nil, window)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(PAD + 30)
    ns.MakeWindowDraggable(window, head)
    local titleText = UI.Text(head, 16, "LEFT")
    titleText:SetPoint("TOPLEFT", PAD, -PAD - 4)
    titleText:SetText(WORLD_MAP or L["Map"])
    crumbs = CreateFrame("Frame", nil, head)
    crumbs:SetPoint("LEFT", titleText, "RIGHT", 22, 0)
    crumbs:SetSize(600, 22)
    crumbs.buttons, crumbs.seps = {}, {}
    local close = UI.IconButton(head, "Close", function() window:Hide() end, 26)
    close:SetPoint("TOPRIGHT", -PAD, -PAD + 2)
    -- Map pin mode: on = clicking the map places the pin (otherwise Ctrl+click).
    -- The button sits on the map, top left; CreateWindow sets position and level after the map holder.
    pinButton = CreateFrame("Button", nil, head)
    pinButton:SetSize(26, 26)
    UI.Bevel(pinButton)
    local pinIcon = pinButton:CreateTexture(nil, "ARTWORK")
    pinIcon:SetSize(18, 18)
    pinIcon:SetPoint("CENTER")
    pinIcon:SetAtlas("Waypoint-MapPin-Untracked")
    ns.SetScript(pinButton, "OnClick", "OnClick WorldMap.lua:1324", function() SetPinMode(not pinMode) end)
    ns.SetScript(pinButton, "OnEnter", "OnEnter WorldMap.lua:1325", function(self) self.muiBevel("hover") end)
    ns.SetScript(pinButton, "OnLeave", "OnLeave WorldMap.lua:1326", function(self) self.muiBevel("normal") end)
    pinButton.active = ns.AddBorder(pinButton, true, 2)
    for _, e in ipairs(pinButton.active) do
        e:SetVertexColor(unpack(UI.ACCENT))
        e:Hide()
    end
    ns.HookScript(pinButton, "OnEnter", "OnEnter WorldMap.lua:1332", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(MAP_PIN or L["Map pin"], 1, 1, 1)
        GameTooltip:AddLine(L["Click the map to place a pin (or Ctrl+click anytime). Click the pin again to remove it."], nil, nil, nil, true)
        GameTooltip:Show()
    end)
    ns.HookScript(pinButton, "OnLeave", "OnLeave WorldMap.lua:1338", function() GameTooltip:Hide() end)
    optionsButton = UI.Button(head, L["Display"], function()
        options:SetShown(not options:IsShown())
        for _, row in ipairs(options) do row.Update() end
    end, 110)
    optionsButton:SetHeight(26)
    compactButton = UI.IconButton(head, "Minus", function() SetCompact(true) end, 26)
    compactButton:SetPoint("RIGHT", close, "LEFT", -6, 0)
    ns.HookScript(compactButton, "OnEnter", "OnEnter WorldMap.lua:1346", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Small map"])
        GameTooltip:Show()
    end)
    ns.HookScript(compactButton, "OnLeave", "OnLeave WorldMap.lua:1351", function() GameTooltip:Hide() end)
    optionsButton:SetPoint("RIGHT", compactButton, "LEFT", -6, 0)
    local chevron = UI.Icon(optionsButton, "ChevronDown", 12, UI.MUTED)
    chevron:SetPoint("RIGHT", -8, 0)
    optionsButton.Text:ClearAllPoints()
    optionsButton.Text:SetPoint("CENTER", -6, 0)

    -- map on the left
    holder = CreateFrame("Frame", nil, window)
    UI.Inset(holder, { 0, 0, 0, 0 })
    holder:SetClipsChildren(true)
    canvas = CreateCanvas(holder)
    pinButton:SetParent(holder)
    pinButton:ClearAllPoints()
    pinButton:SetPoint("TOPLEFT", 12, -12)
    pinButton:SetFrameLevel(9000) -- above all map pins and revealed areas (Map/MapExtras.lua)
    -- Other addons' layers join on the first show (Open), not when the window is built (loading
    -- screen): on the hidden canvas their pins (HereBeDragons, Questie) worked on every zone and quest
    -- change while nobody saw them.
    local layersAttached = false
    function window.AttachLayers()
        if layersAttached then return end
        layersAttached = true
        mapHolder, lastMapButton = holder, pinButton
        -- other addons' HereBeDragons icons (RestedXP …) onto our map (Map/HBDPins.lua)
        if ns.AttachHBDPins then ns.AttachHBDPins(canvas) end
        -- Questie installed: its icons move onto our map (Quests/QuestieBridge.lua), toggle below the pin button
        if ns.Questie and ns.Questie.IsLoaded() then
            ns.Questie.AttachMap(canvas)
            BuildMapButton({
                icon = "Interface\\AddOns\\Questie\\Icons\\available", title = "Questie",
                isOn = ns.Questie.IconsShown, toggle = ns.Questie.ToggleIcons,
                menu = ns.Questie.ToggleMenu, menuHint = L["Right-click: Questie menu"],
            })
        end
        for _, def in ipairs(pendingMapButtons) do BuildMapButton(def) end
        wipe(pendingMapButtons)
    end
    if ns.DungeonMapView then ns.DungeonMapView.Attach(holder, function() OnMapChanged() end) end
    coords = CreateFrame("Frame", nil, holder)
    coords:SetHeight(22)
    if ns.IS_RETAIL then coords:SetPoint("BOTTOMRIGHT", -34, 12) else coords:SetPoint("BOTTOMLEFT", 12, 12) end
    coords:SetFrameLevel(9000) -- above all map pins and revealed areas (Map/MapExtras.lua)
    UI.Box(coords, { 0, 0, 0, 0.6 })
    coords.text = UI.Text(coords, 12, "LEFT")
    coords.text:SetPoint("LEFT", 10, 0)
    local tick = 0
    ns.SetOnUpdate(coords, "OnUpdate WorldMap.lua:1398", ns.PerfProbe("Map: coords", function(_, elapsed)
        tick = tick + elapsed
        if tick < 0.1 then return end
        tick = 0
        UpdateCoords()
    end))
    coords:Show()

    -- small map: enlarge and close on the map itself, top right (no header there)
    compactBar = CreateFrame("Frame", nil, holder)
    compactBar:SetSize(64, 30)
    compactBar:SetPoint("TOPRIGHT", -8, -8)
    compactBar:SetFrameLevel(9000)
    UI.Box(compactBar, { 0, 0, 0, 0.6 })
    local compactClose = UI.IconButton(compactBar, "Close", function() window:Hide() end, 26)
    compactClose:SetPoint("RIGHT", -2, 0)
    local enlarge = UI.IconButton(compactBar, "Square", function() SetCompact(false) end, 26)
    enlarge:SetPoint("RIGHT", compactClose, "LEFT", -4, 0)
    ns.HookScript(enlarge, "OnEnter", "OnEnter WorldMap.lua:1416", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Large map"])
        GameTooltip:Show()
    end)
    ns.HookScript(enlarge, "OnLeave", "OnLeave WorldMap.lua:1421", function() GameTooltip:Hide() end)
    -- small map: grip bottom right to resize (width follows the cursor, height keeps 3:2; the map
    -- stays anchored above the chat). Zoom levels are rebuilt when the drag ends (ApplyMode).
    compactGrip = CreateFrame("Button", nil, holder)
    compactGrip:SetSize(18, 18)
    compactGrip:SetPoint("BOTTOMRIGHT", -2, 2)
    compactGrip:SetFrameLevel(9000)
    compactGrip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    compactGrip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    compactGrip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    ns.SetScript(compactGrip, "OnMouseDown", "OnMouseDown WorldMap.lua:1431", function(self)
        ns.SetOnUpdate(self, "OnUpdate WorldMap.lua:1432", function()
            local x = GetCursorPosition() / UIParent:GetEffectiveScale()
            local left = window:GetLeft()
            if not left then return end
            local w = math.max(COMPACT_MIN, math.min(COMPACT_MAX, x - left))
            window:SetSize(w, math.floor(w * COMPACT_H / COMPACT_W + 0.5))
        end)
    end)
    ns.SetScript(compactGrip, "OnMouseUp", "OnMouseUp WorldMap.lua:1440", function(self)
        ns.SetOnUpdate(self, "OnUpdate WorldMap.lua:1441", nil)
        ns.db.mapCompactWidth = math.floor(window:GetWidth() + 0.5)
        ApplyMode()
    end)
    ns.HookScript(compactGrip, "OnEnter", "OnEnter WorldMap.lua:1445", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Drag to resize"])
        GameTooltip:Show()
    end)
    ns.HookScript(compactGrip, "OnLeave", "OnLeave WorldMap.lua:1450", function() GameTooltip:Hide() end)
    compactGrip:Hide()

    -- other windows (quest, merchant ...) open right of the small map instead of under it: a
    -- window-high area from its bottom edge (Place aligns to the obstacle's top = the shared top line)
    obstacle = CreateFrame("Frame", nil, window)
    obstacle:SetPoint("BOTTOMLEFT")
    obstacle:SetPoint("BOTTOMRIGHT")
    obstacle:SetHeight(ns.NPC_HEIGHT or 640)
    obstacle:Hide()
    if ns.windowObstacles then ns.windowObstacles[obstacle] = true end

    -- quest log widgets live in their own pane: the small map hides it in one go
    logPane = CreateFrame("Frame", nil, window)
    logPane:SetAllPoints()

    -- quest log on the right
    logSearch = UI.EditBox(logPane, 30)
    UI.AddClearButton(logSearch)
    logSearch:SetPoint("TOPLEFT", holder, "TOPRIGHT", 14, 0)
    logSearch:SetWidth(LOG_W - 160)
    local hint = UI.Text(logSearch, 13, "LEFT", UI.MUTED)
    hint:SetPoint("LEFT", 10, 0)
    hint:SetPoint("RIGHT", -26, 0) -- long translations end with "…" before the X
    hint:SetWordWrap(false)
    hint:SetText(L["Search quest log"])
    ns.HookScript(logSearch, "OnTextChanged", "OnTextChanged WorldMap.lua:1476", function(self)
        hint:SetShown(self:GetText() == "")
        RefreshLog()
    end)
    -- filter: icon only, text in tooltip/menu
    filterButton = UI.IconButton(logPane, "Filter", function()
        if not filterMenu then CreateFilterMenu() end
        for _, row in ipairs(filterMenu) do row.Update() end
        filterMenu:SetShown(not filterMenu:IsShown())
        GameTooltip:Hide()
    end, 30)
    filterButton.icon:SetSize(16, 16)
    filterButton:SetPoint("LEFT", logSearch, "RIGHT", 6, 0)
    ns.HookScript(filterButton, "OnEnter", "OnEnter WorldMap.lua:1489", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Filter"])
        for _, entry in ipairs(QUEST_FILTERS) do
            if Filters()[entry.key] then GameTooltip:AddLine(L[entry.label], 0.56, 0.8, 0.71) end
        end
        GameTooltip:Show()
    end)
    ns.HookScript(filterButton, "OnLeave", "OnLeave WorldMap.lua:1497", function()
        GameTooltip:Hide()
        UpdateFilterButton()
    end)
    UpdateFilterButton()
    -- quest log cleanup: icon only, dimmed while there's nothing gray
    cleanButton = UI.IconButton(logPane, "Broom", function()
        if not cleanPanel then CreateCleanPanel() end
        if cleanPanel:IsShown() then cleanPanel:Hide() else FillCleanPanel(); cleanPanel:Show() end
        GameTooltip:Hide()
    end, 30)
    cleanButton.icon:SetSize(16, 16)
    cleanButton:SetPoint("LEFT", filterButton, "RIGHT", 2, 0)
    ns.HookScript(cleanButton, "OnEnter", "OnEnter WorldMap.lua:1510", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Clean up quest log"])
        local n = #GrayQuests()
        GameTooltip:AddLine(n > 0 and L["%d gray quests"]:format(n) or L["No gray quests in your log."], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    ns.HookScript(cleanButton, "OnLeave", "OnLeave WorldMap.lua:1517", function() GameTooltip:Hide() end)
    logCount = UI.Text(logPane, 12, "RIGHT", UI.MUTED)
    -- one checkbox for all (visible) quests, aligned above the rows' track checkboxes
    trackAll = CreateFrame("Button", nil, logPane)
    trackAll:SetSize(14, 14)
    trackAll:SetPoint("RIGHT", window, "RIGHT", -PAD - 8 - 6, 0)
    trackAll:SetPoint("TOP", logSearch, "CENTER", 0, 7)
    UI.CheckBg(trackAll)
    local allTick = UI.CheckFill(trackAll) -- filled box when on, like the settings
    local function AllTracked()
        if #visibleQuests == 0 then return false end
        for _, id in ipairs(visibleQuests) do
            if C_QuestLog.GetQuestWatchType(id) == nil then return false end
        end
        return true
    end
    trackAll.Update = function() allTick:SetShown(AllTracked()) end
    ns.SetScript(trackAll, "OnClick", "OnClick WorldMap.lua:1534", function()
        local on = not AllTracked()
        for _, id in ipairs(visibleQuests) do
            if on then C_QuestLog.AddQuestWatch(id) else C_QuestLog.RemoveQuestWatch(id) end
        end
        RefreshLog()
    end)
    ns.SetScript(trackAll, "OnEnter", "OnEnter WorldMap.lua:1541", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(AllTracked() and L["Untrack all"] or L["Track all"])
        GameTooltip:Show()
    end)
    ns.SetScript(trackAll, "OnLeave", "OnLeave WorldMap.lua:1546", function() GameTooltip:Hide() end)
    logCount:SetPoint("LEFT", cleanButton, "RIGHT", 8, 0)
    logCount:SetPoint("RIGHT", trackAll, "LEFT", -10, 0)
    logList = UI.ScrollArea(logPane)
    logList:SetPoint("TOPLEFT", logSearch, "BOTTOMLEFT", 0, -10)
    logList:SetPoint("BOTTOMRIGHT", -PAD - 8, 40)
    logList.child:SetWidth(LOG_W - 8)
    if ns.DungeonPanel then ns.DungeonPanel.Attach(logPane, logSearch, logList, { logSearch, filterButton, cleanButton, logCount, trackAll, logList }) end
    -- Retail: side tabs Quests / Events / Legend (Map/RetailPanes.lua), in the quest log's place
    if ns.AttachRetailTabs then
        local area = CreateFrame("Frame", nil, logPane)
        area:SetPoint("TOPLEFT", holder, "TOPRIGHT", 14, 0)
        area:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -PAD, 40)
        ns.AttachRetailTabs(window, logPane, area, { logSearch, filterButton, cleanButton, logCount, trackAll, logList }, canvas)
    end

    footer = UI.Text(logPane, 12, "LEFT", UI.MUTED)
    footer:SetPoint("BOTTOMLEFT", PAD, 14)
    local footerHint = UI.Text(logPane, 12, "RIGHT", UI.MUTED)
    footerHint:SetPoint("BOTTOMRIGHT", -PAD, 14)
    footerHint:SetText(L["Ctrl+click: map pin · Right-click: up one level · Mouse wheel: zoom"])
    CreateOptions()
    ApplyMode()

    -- fade while moving; mouse over the map shows it fully
    ns.HookOnUpdate(window, "OnUpdate WorldMap.lua:1564", ns.PerfProbe("Map: fade", function(self, elapsed)
        local target = 1
        if ns.db.mapFadeMoving ~= false and IsPlayerMoving() and not self:IsMouseOver() then target = FADE_ALPHA end
        local alpha = self:GetAlpha()
        if alpha ~= target then
            local step = elapsed * FADE_SPEED
            self:SetAlpha(alpha < target and math.min(target, alpha + step) or math.max(target, alpha - step))
        end
    end))

    ns.HookScript(window, "OnShow", "OnShow WorldMap.lua:1574", function()
        PlaySound(SOUNDKIT.IG_QUEST_LOG_OPEN)
        -- dungeon map: the clicked swirl, else the instance you are in. Next frame, after the canvas
        -- has set its zone (a map change closes the dungeon view).
        local view = ns.DungeonMapView
        if view then
            local wanted = view.wanted
            view.wanted = nil
            ns.After("Timer WorldMap.lua:1582", 0, function()
                if not window:IsShown() then return end
                local inInstance, kind = IsInInstance()
                local instance = inInstance and (kind == "party" or kind == "raid") and select(8, GetInstanceInfo())
                view.Show(wanted or instance)
            end)
        end
        OnMapChanged()
        if not ns.db.mapCompact then LayoutLog() end
        if ns.db.mapCompact and ns.RelayoutWindows then ns.After("Timer WorldMap.lua:1591", 0, ns.RelayoutWindows) end
        -- On first open Blizzard computes the zoom before layout (map too big, bottom cut off):
        -- after layout, rebuild zoom levels and show the whole map
        ns.After("Timer WorldMap.lua:1594", 0, function()
            if window:IsShown() and canvas:GetMapID() then
                canvas.ScrollContainer:CreateZoomLevels()
                canvas:ResetZoom()
            end
        end)
    end)
    ns.HookScript(window, "OnHide", "OnHide WorldMap.lua:1601", function()
        PlaySound(SOUNDKIT.IG_QUEST_LOG_CLOSE)
        options:Hide()
        if pinMode then SetPinMode(false) end
        window:SetAlpha(1)
        if ns.db.mapCompact and ns.RelayoutWindows then ns.After("Timer WorldMap.lua:1606", 0, ns.RelayoutWindows) end
    end)
end

-- Opening -----------------------------------------------------------------------------------------

local BuildWindow = ns.PerfProbe("Map open: build window", function() CreateWindow() end)
local ShowWindow = ns.PerfProbe("Map open: show", function() window:Show() end)
local function Open(mapID)
    if not window then BuildWindow() end
    if window:IsShown() then
        if mapID then canvas:SetMapID(mapID) end
        return
    end
    window.AttachLayers()
    canvas.wantedMap = mapID
    ShowWindow()
end

-- Dungeon swirl click (Map/MapExtras.lua): show that dungeon's map
function ns.OpenDungeonMap(instance)
    local view = ns.DungeonMapView
    if not (view and view.Has(instance)) then return false end
    if window and window:IsShown() then return view.Show(instance) end
    view.wanted = instance
    Open()
    return true
end

local function Toggle()
    if window and window:IsShown() then window:Hide() else Open() end
end
ns.ToggleWorldMap = Toggle
-- open on a given map (tracker: Questie target zone)
function ns.OpenWorldMap(mapID)
    if Enabled() then Open(mapID) elseif OpenWorldMap then OpenWorldMap(mapID) end
end

ns:On("PLAYER_LOGIN", "WorldMap.lua:1644", function()
    if not Enabled() then return end
    -- the window is built here, behind the loading screen (~235 ms on the first open, measured
    -- 07.12.2026); other addons' pin layers join on the first open (window.AttachLayers)
    if not window then BuildWindow() end
    -- Quest pins on our canvas fire MapCanvas.QuestPin.OnEnter/OnLeave (also when the map closes under
    -- the cursor). Blizzard's hidden quest log reacts with QuestLogQuests_Update, which sets secure
    -- gamepad attributes - from our tainted call that is blocked in combat ("Interface action failed").
    -- Only our map shows quest pins (Blizzard's world map stays closed), so the log doesn't need them.
    if QuestScrollFrame and EventRegistry then
        EventRegistry:UnregisterCallback("MapCanvas.QuestPin.OnEnter", QuestScrollFrame)
        EventRegistry:UnregisterCallback("MapCanvas.QuestPin.OnLeave", QuestScrollFrame)
    end
    -- M and L open our window directly (override bindings; Blizzard's bindings stay untouched)
    local toggle = CreateFrame("Button", "MeredanUIWorldMapToggle", UIParent)
    ns.SetScript(toggle, "OnClick", "OnClick WorldMap.lua:1659", Toggle)
    local function BindKeys()
        if InCombatLockdown() then return ns.AfterCombat(BindKeys) end
        ClearOverrideBindings(toggle)
        for _, action in ipairs({ "TOGGLEWORLDMAP", "TOGGLEQUESTLOG" }) do
            for _, key in ipairs({ GetBindingKey(action) }) do
                SetOverrideBindingClick(toggle, false, key, "MeredanUIWorldMapToggle", "LeftButton")
            end
        end
    end
    BindKeys()
    ns:On("UPDATE_BINDINGS", "WorldMap.lua:1670", BindKeys)
    if QuestLogMicroButton then ns.SetScript(QuestLogMicroButton, "OnClick", "OnClick WorldMap.lua:1671", Toggle) end
    -- Redirect Blizzard's global openers (chat quest/waypoint links, dialogs ...) to our window. Only
    -- these global names, no methods on Blizzard frames. Deliberately NOT hooks like the other
    -- windows (Inspect, Collections, Friends): WorldMapFrame can't be parked (quest log and content
    -- tracking depend on it), so Blizzard's map would run along on every open. M and the micro button
    -- already use our own button; these paths never lead into protected actions.
    ToggleWorldMap = Toggle
    ToggleQuestLog = Toggle
    OpenWorldMap = function(mapID) Open(mapID) end
    OpenQuestLog = function(mapID) Open(mapID) end
    QuestMapFrame_OpenToQuestDetails = function(questID)
        if questID then
            expandedQuest, scrollToQuest = questID, questID
            C_SuperTrack.SetSuperTrackedQuestID(questID)
            if logSearch and logSearch:GetText() ~= "" then logSearch:SetText("") end -- the search would hide it
        end
        Open(questID and GetQuestUiMapID and GetQuestUiMapID(questID) or nil)
        RefreshLog()
    end
    OpenMapToUserWaypoint = function()
        local point = C_Map.GetUserWaypoint()
        Open(point and point.uiMapID)
    end
    -- Gap check (Retail): every known way to Blizzard's map is redirected above. Should Blizzard's
    -- world map still open, the path goes to the DevLog (call stack) and our map takes over.
    if ns.IS_RETAIL and WorldMapFrame then
        ns.HookScript(WorldMapFrame, "OnShow", "OnShow WorldMap.lua:GapCheck", function(frame)
            if not Enabled() then return end
            if DevLog then DevLog("Map", "Blizzard world map opened", debugstack(3, 6, 0)) end
            if InCombatLockdown() then return end -- HideUIPanel may be refused for the panel in combat
            local mapID = frame:GetMapID()
            HideUIPanel(frame)
            Open(mapID)
        end)
    end

    for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED",
        "QUEST_TURNED_IN", "SUPER_TRACKING_CHANGED", "UNIT_QUEST_LOG_CHANGED" }) do
        ns:On(event, "WorldMap.lua:1697", function() if window and window:IsShown() then RefreshLog() end end)
    end
    -- Focus changed elsewhere (tracker, map pin ...) while the map is open: collapse old quest, expand
    -- new one, scroll the list to it, show its zone. Nothing happens while the map is closed.
    ns:On("SUPER_TRACKING_CHANGED", "WorldMap.lua:1701", function()
        if not (window and window:IsShown()) then return end
        local questID = C_SuperTrack.GetSuperTrackedQuestID()
        if listTracked then
            local own = listTracked == questID
            listTracked = nil
            if own then return end
        end
        if not questID or questID == 0 or questID == expandedQuest then return end
        expandedQuest, scrollToQuest = questID, questID
        local mapID = GetQuestUiMapID and GetQuestUiMapID(questID)
        if mapID and mapID > 0 and canvas:GetMapID() ~= mapID then canvas:SetMapID(mapID) end
        RefreshLog()
    end)
    -- map follows the player on zone change (only while it shows the player's map)
    local playerMap = MapUtil.GetDisplayableMapForPlayer()
    for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "NEW_WMO_CHUNK" }) do
        ns:On(event, "WorldMap.lua:1718", function()
            local now = MapUtil.GetDisplayableMapForPlayer()
            if window and window:IsShown() and canvas:GetMapID() == playerMap and now ~= playerMap then canvas:SetMapID(now) end
            playerMap = now
        end)
    end
    ns:On("USER_WAYPOINT_UPDATED", "WorldMap.lua:1724", function() if pinMode then SetPinMode(false) end end)
end)
