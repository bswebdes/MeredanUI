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
-- OpenMap inside the mUI map (Core/OtherAddons.lua ns.MapHostsOpenMap): no own canvas. The map area is
-- Blizzard's WorldMapFrame with OpenMap's map, docked under the window; the game's own code opens and
-- closes it (M, L, Escape) and the window follows (section "OpenMap inside").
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
    return ns.IS_FOREVER and ns.ModuleOn("mapWindow") and MapCanvasMixin and WorldMapFrame
end

-- OpenMap inside (set at login): canvas stays nil, the map is WorldMapFrame
local hosted = false
local function Map() return canvas or WorldMapFrame end
local function Compact() return ns.db.mapCompact == true and not hosted end -- hosted: large window only
-- A map change from mUI's code in combat makes Blizzard's pins call protected functions (blocked):
-- with OpenMap inside, breadcrumbs and the quest log change the map out of combat only.
local function SetMap(mapID)
    if canvas then return canvas:SetMapID(mapID) end
    if not InCombatLockdown() then WorldMapFrame:SetMapID(mapID) end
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

    -- layer order as in Blizzard's world map (Blizzard_WorldMap.lua)
    local levels = map:GetPinFrameLevelsManager()
    for _, entry in ipairs({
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
    ns.SetScript(button, "OnClick", "OnClick WorldMap.lua:199", function(self, mouse)
        if mouse == "RightButton" and def.menu then
            def.menu(self)
        else
            def.toggle()
            Update()
            Tooltip(self)
        end
    end)
    ns.SetScript(button, "OnEnter", "OnEnter WorldMap.lua:208", function(self) self.muiBevel("hover") Tooltip(self) end)
    ns.SetScript(button, "OnLeave", "OnLeave WorldMap.lua:209", function(self) self.muiBevel("normal") GameTooltip:Hide() end)
    ns.SetScript(button, "OnShow", "OnShow WorldMap.lua:210", Update)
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
    -- right-click: one level up, but not beyond World (Forever ends there)
    function map:NavigateToParentMap()
        local info = C_Map.GetMapInfo(self:GetMapID())
        if info and info.mapType and info.mapType > Enum.UIMapType.World and (info.parentMapID or 0) > 0 then
            self:SetMapID(info.parentMapID)
        end
    end
    function map:OnMapChanged()
        MapCanvasMixin.OnMapChanged(self)
        if ns.DungeonMapView then ns.DungeonMapView.Hide() end
        C_QuestLog.SetMapForQuestPOIs(self:GetMapID())
        if self.RefreshReveal then self:RefreshReveal() end
        if OnMapChanged then OnMapChanged() end
    end
    -- one probe per event: the stutter recorder then names the event that made a layer refresh
    local eventProbes = {}
    ns.SetScript(map, "OnEvent", "OnEvent WorldMap.lua:289", function(self, event, ...)
        local probe = eventProbes[event]
        if not probe then
            probe = ns.PerfProbe("Map event: " .. event, MapCanvasMixin.OnEvent)
            eventProbes[event] = probe
        end
        probe(self, event, ...)
    end)
    ns.SetOnUpdate(map, "OnUpdate WorldMap.lua:297", ns.PerfProbe("Map: canvas update", function(self, elapsed) MapCanvasMixin.OnUpdate(self, elapsed) end))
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
    ns.HookScript(map, "OnHide", "OnHide WorldMap.lua:343", function()
        if not DevLog then return end
        for name, count in pairs(most) do DevLog("Map pins", name, count) end
    end)
    ns.SetScript(map, "OnShow", "OnShow WorldMap.lua:347", function(self)
        local wanted = self.wantedMap
        self.wantedMap = nil
        if wanted then self:SetMapID(wanted) end
        if not wanted or self:GetMapID() ~= wanted then self:SetMapID(MapUtil.GetDisplayableMapForPlayer()) end
        MapCanvasMixin.OnShow(self)
    end)
    ns.SetScript(map, "OnHide", "OnHide WorldMap.lua:354", function(self) MapCanvasMixin.OnHide(self) end)
    AddProviders(map)
    -- reveal whole map, levels on zone names (Map/MapExtras.lua)
    if ns.AttachMapExtras then ns.AttachMapExtras(map, map.areaLabelProvider) end
    if ns.AttachWeaponMasters then ns.AttachWeaponMasters(map) end -- #51, Map/WeaponMasters.lua
    if ns.AttachPluginPins then ns.AttachPluginPins(map) end -- MeredanUI_API.AddMapPin, Map/PluginPins.lua
    return map
end

-- Breadcrumbs --------------------------------------------------------------------------------------

local function Crumbs()
    local UI = ns.UI
    for _, b in ipairs(crumbs.buttons) do b:Hide() end
    for _, s in pairs(crumbs.seps) do s:Hide() end
    local chain = {}
    local mapID = Map():GetMapID()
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
            ns.SetScript(button, "OnClick", "OnClick WorldMap.lua:387", function(self)
                if self.isLast and self.siblings and #self.siblings > 1 then
                    UI.OpenList(self, self.siblings, Map():GetMapID(), SetMap)
                elseif not self.isLast then
                    SetMap(self.mapID)
                elseif self.siblings then
                    UI.OpenList(self, self.siblings, Map():GetMapID(), SetMap)
                end
            end)
            ns.SetScript(button, "OnEnter", "OnEnter WorldMap.lua:396", function(self) self.text:SetTextColor(unpack(UI.TEXT)) end)
            ns.SetScript(button, "OnLeave", "OnLeave WorldMap.lua:397", function(self) self.text:SetTextColor(unpack(self.isLast and UI.ACCENT or UI.MUTED)) end)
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
    ns.SetScript(header, "OnClick", "OnClick WorldMap.lua:455", function(self)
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
    ns.SetScript(card, "OnEnter", "OnEnter WorldMap.lua:522", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0.08)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetQuestLogItem(self.kind, self.index, self.questID)
        ns.ShowItemCompare(GameTooltip)
        GameTooltip:Show()
        self.UpdateTooltip = self:GetScript("OnEnter") -- refresh while Shift is pressed over the card
    end)
    ns.SetScript(card, "OnLeave", "OnLeave WorldMap.lua:530", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0.04)
        GameTooltip:Hide()
    end)
    ns.SetScript(card, "OnClick", "OnClick WorldMap.lua:534", function(self)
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
            local edge = (item.quality and item.quality >= Enum.ItemQuality.Uncommon) and { r, g, b } or ns.Material().item
            for _, e in ipairs(card.border) do e:SetVertexColor(edge[1], edge[2], edge[3], 1) end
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
    ns.SetScript(button, "OnClick", "OnClick WorldMap.lua:637", onClick)
    ns.SetScript(button, "OnEnter", "OnEnter WorldMap.lua:638", function(self)
        self.muiBevel("hover")
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(label, self.color[1], self.color[2], self.color[3])
        if not self:IsEnabled() and self.why then GameTooltip:AddLine(self.why, 0.6, 0.6, 0.6, true) end
        GameTooltip:Show()
    end)
    ns.SetScript(button, "OnLeave", "OnLeave WorldMap.lua:645", function(self)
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
    ns.SetScript(row.track, "OnClick", "OnClick WorldMap.lua:732", function()
        if C_QuestLog.GetQuestWatchType(row.questID) then C_QuestLog.RemoveQuestWatch(row.questID) else C_QuestLog.AddQuestWatch(row.questID) end
    end)
    ns.SetScript(row, "OnEnter", "OnEnter WorldMap.lua:735", function(self) self.hover:Show() end)
    ns.SetScript(row, "OnLeave", "OnLeave WorldMap.lua:736", function(self) self.hover:SetShown(self.questID == expandedQuest) end) -- expanded quest keeps its gray highlight
    ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:737", function(self, button)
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
        if mapID and mapID > 0 then SetMap(mapID) end
        -- the ping adds a pin: on Blizzard's map not in combat (SetMap)
        if canvas or not InCombatLockdown() then EventRegistry:TriggerEvent("MapCanvas.PingQuestID", self.questID) end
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
    local shown = Map():GetMapID()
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
            if query == "" and zone ~= "" then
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
    ns.After("Timer WorldMap.lua:945", 0, function()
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
    local mapID = Map():GetMapID()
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
        ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:1041", function()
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
    ns.SetScript(options, "OnEvent", "OnEvent WorldMap.lua:1055", function(self)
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
        ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:1092", function()
            Filters()[entry.key] = not Filters()[entry.key] or nil
            row.Update()
            UpdateFilterButton()
            RefreshLog()
        end)
        filterMenu[i] = row
    end
    filterMenu:SetSize(math.ceil(widest) + 60, #QUEST_FILTERS * 28 + 12)
    filterMenu:RegisterEvent("GLOBAL_MOUSE_DOWN")
    ns.SetScript(filterMenu, "OnEvent", "OnEvent WorldMap.lua:1102", function(self)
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
        ns.After("Timer WorldMap.lua:1146", 0.25, Next)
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
            ns.SetScript(row, "OnClick", "OnClick WorldMap.lua:1183", function(self)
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
    ns.SetScript(p, "OnEvent", "OnEvent WorldMap.lua:1245", function(self)
        if self:IsShown() and not self:IsMouseOver() and not cleanButton:IsMouseOver() then self:Hide() end
    end)
end

-- OpenMap inside -----------------------------------------------------------------------------------
-- Blizzard's WorldMapFrame (OpenMap's map in it) fills the map area. The window is its child, drawn over
-- Blizzard's frame around the map (title bar, buttons) and anchored to the map's canvas, so it goes
-- wherever the map goes. mUI places the map where its own map area sits, as OpenMap places it itself
-- (OpenMapAPI.HoldWindow: OpenMap then leaves place and size alone). Not in combat, not in a
-- battleground or arena (Blizzard lays the map out there: OpenMap found Report AFK blocked otherwise,
-- its #472), not full screen (mUI's window stays hidden then).
local strips -- the window's background around the map area; the area itself stays see-through

local function InPvP()
    local inside, kind = IsInInstance()
    return inside and (kind == "pvp" or kind == "arena")
end

local function Maximized() return WorldMapFrame.IsMaximized and WorldMapFrame:IsMaximized() end

-- above Blizzard's frame around the map (its art at frame level 500, title and buttons at 510) and its
-- quest log
local function HostedLevel()
    local map = WorldMapFrame
    local top = map:GetFrameLevel()
    local function Up(f) if f and f.GetFrameLevel then top = math.max(top, f:GetFrameLevel()) end end
    Up(map.NavBar)
    Up(map.QuestLog)
    local border = map.BorderFrame
    if border then
        Up(border)
        for _, key in ipairs({ "NineSlice", "TitleContainer", "MaximizeMinimizeFrame", "CloseButton" }) do Up(border[key]) end
    end
    return math.min(top + 10, 9000)
end

-- In the strata of Blizzard's frame around the map, not the map's own: Blizzard puts that frame (title
-- bar, buttons) and its quest log in HIGH, over the map's strata, so at any level they covered mUI's
-- header and quest log. The map area stays see-through and takes no clicks: the map's pins below
-- show and take clicks as before. Fixed: Blizzard sets the map's strata again as it opens.
local function Lift()
    local border = WorldMapFrame.BorderFrame
    local strata = border and border:GetFrameStrata() or "HIGH"
    if window:GetFrameStrata() ~= strata then window:SetFrameStrata(strata) end
    if window.SetFixedFrameStrata then window:SetFixedFrameStrata(true) end
    local level = HostedLevel()
    if window:GetFrameLevel() ~= level then window:SetFrameLevel(level) end
end

-- Only the map area of Blizzard's map shows. Its frame around it (title bar, buttons, breadcrumbs,
-- quest log) and what other addons put there (OpenMap's title search and corner grips, coordinates in
-- the title bar ...) lie under mUI's window, whose background is see-through, and showed through it:
-- they go see-through too. What sits on the map area stays (pins, OpenMap's buttons on the map), and
-- so does whatever is drawn over mUI's window (OpenMap's menu, its dialogs). Only the alpha changes,
-- out of combat; each one's own comes back at full screen, where mUI's window hides.
local bare = {} -- frame or texture -> its own alpha
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

local function Bare(on)
    if not on then
        for f, alpha in pairs(bare) do f:SetAlpha(alpha) end
        wipe(bare)
        return
    end
    local map = WorldMapFrame
    local cc = map:GetCanvasContainer()
    local k = cc:GetEffectiveScale()
    local cl, cr, ct, cb = cc:GetLeft(), cc:GetRight(), cc:GetTop(), cc:GetBottom()
    if InCombatLockdown() or not cl then return end
    cl, cr, ct, cb = cl * k - 2, cr * k + 2, ct * k + 2, cb * k - 2
    local mine = STRATA[window:GetFrameStrata()] or 4
    local function Fade(f, always)
        if not f or f == cc or f == window then return end
        if bare[f] then -- (given its alpha back by its own code: see-through again)
            if f:GetAlpha() > 0 then f:SetAlpha(0) end
            return
        end
        if not always then
            -- (hidden or not placed yet: looked at again on the next opening)
            if not f:IsShown() or (f.GetFrameStrata and (STRATA[f:GetFrameStrata()] or 0) > mine) then return end
            local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
            if not l then return end
            local s = f.GetEffectiveScale and f:GetEffectiveScale() or map:GetEffectiveScale()
            if l * s >= cl and r * s <= cr and t * s <= ct and b * s >= cb then return end
        end
        bare[f] = f:GetAlpha()
        f:SetAlpha(0)
    end
    Fade(map.BorderFrame, true)
    Fade(map.NavBar, true)
    Fade(map.QuestLog, true)
    for _, f in ipairs({ map:GetChildren() }) do Fade(f) end
    for _, f in ipairs({ map:GetRegions() }) do Fade(f) end
end

-- the new window over Blizzard's frame, its background in four strips around the map area
local function DressHosted()
    Lift()
    strips = {}
    for _, key in ipairs({ "top", "bottom", "left", "right" }) do
        local strip = CreateFrame("Frame", nil, window)
        strip:SetFrameLevel(window:GetFrameLevel())
        strip:EnableMouse(true) -- clicks stay off Blizzard's title bar and buttons below
        ns.UI.Box(strip, ns.STYLE.panelColor, true)
        strips[key] = strip
    end
end

-- Blizzard's frame around the canvas (title bar, edges, its quest log), in the map's own units
local function Insets()
    local map = WorldMapFrame
    local cc = map:GetCanvasContainer()
    local l, r, t, b = map:GetLeft(), map:GetRight(), map:GetTop(), map:GetBottom()
    local cl, cr, ct, cb = cc:GetLeft(), cc:GetRight(), cc:GetTop(), cc:GetBottom()
    if not (l and cl) then return end
    local k = cc:GetEffectiveScale() / map:GetEffectiveScale()
    return cl * k - l, r - cr * k, t - ct * k, cb * k - b
end

-- How far Blizzard's frame reaches beyond the canvas, in the map's units, its title bar and
-- breadcrumbs included: the window covers all of it, so none of it takes the mouse unseen (Bare; the
-- search box in the title bar would take the keyboard)
local function Outer()
    local l, r, t, b = Insets()
    if not l then return end
    local map = WorldMapFrame
    local cc = map:GetCanvasContainer()
    local k = cc:GetEffectiveScale()
    local cl, cr, ct, cb = cc:GetLeft() * k, cc:GetRight() * k, cc:GetTop() * k, cc:GetBottom() * k
    local ms = map:GetEffectiveScale()
    local border = map.BorderFrame
    for _, f in ipairs({ border or false, map.NavBar or false, border and border.TitleContainer or false }) do
        local fl, fr, ft, fb
        if f then fl, fr, ft, fb = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom() end
        if fl and f:IsShown() then
            local s = f:GetEffectiveScale()
            l = math.max(l, (cl - fl * s) / ms)
            r = math.max(r, (fr * s - cr) / ms)
            t = math.max(t, (ft * s - ct) / ms)
            b = math.max(b, (cb - fb * s) / ms)
        end
    end
    return l, r, t, b
end

-- the window's margins around the canvas: mUI's, wider where Blizzard's frame reaches further
local function Margins()
    local l, r, t, b = Outer()
    return math.max(PAD, l or 0), math.max(PAD + LOG_W + 14, r or 0), math.max(PAD + 44, t or 0), math.max(40, b or 0)
end

-- The window's size and how far its centre sits above the screen's middle: the large window (as in
-- ApplyMode), or the whole screen, edge to edge (ns.db.mapOpenMapFull, the button in the header).
-- mUI's full screen: Blizzard's map stays windowed, only bigger, so OpenMap draws in it as in the
-- large window.
local function HostedSize()
    if not ns.db.mapOpenMapFull then return WIDTH, HEIGHT, 30 end
    return UIParent:GetWidth(), UIParent:GetHeight(), 0
end

-- the window around the canvas
local function AnchorHosted()
    local left, right, top, bottom = Margins()
    holder:ClearAllPoints()
    holder:SetAllPoints(WorldMapFrame:GetCanvasContainer())
    window:ClearAllPoints()
    window:SetPoint("TOPLEFT", holder, "TOPLEFT", -left, top)
    window:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", right, -bottom)
    for _, strip in pairs(strips) do strip:ClearAllPoints() end
    strips.top:SetPoint("TOPLEFT")
    strips.top:SetPoint("BOTTOMRIGHT", window, "TOPRIGHT", 0, -top)
    strips.bottom:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 0, bottom)
    strips.bottom:SetPoint("BOTTOMRIGHT")
    strips.left:SetPoint("TOPLEFT", 0, -top)
    strips.left:SetPoint("BOTTOMRIGHT", holder, "BOTTOMLEFT")
    strips.right:SetPoint("TOPLEFT", holder, "TOPRIGHT")
    strips.right:SetPoint("BOTTOMRIGHT", 0, bottom)
end

-- Blizzard's map placed and sized so its canvas covers the window's map area (HostedSize: the window
-- less its margins around the canvas). In combat too, unless the map holds a protected pin then (the
-- group members' pin): the game refuses placing it, so that waits for the end of combat (Follow)
local refitQueued
local function Dock()
    local map = WorldMapFrame
    if not hosted or not map:IsShown() or Maximized() or InPvP() then return end
    if InCombatLockdown() and map:IsProtected() then return end
    local l, r, t, b = Insets()
    if not l then return end
    if math.abs(map:GetScale() - 1) > 0.001 then map:SetScale(1) end
    local width, height, above = HostedSize()
    local left, right, top, bottom = Margins()
    local x, y = -width / 2 + left - l, height / 2 + above - top + t
    if not ns.IsAnchored(map, "TOPLEFT", UIParent, "CENTER", x, y) then
        map:ClearAllPoints()
        map:SetPoint("TOPLEFT", UIParent, "CENTER", x, y)
    end
    local w, h = width - left - right + l + r, height - top - bottom + t + b
    if math.abs(map:GetWidth() - w) < 0.5 and math.abs(map:GetHeight() - h) < 0.5 then return end
    map:SetSize(w, h)
    -- Blizzard's map art is laid out for the new size a frame later, as OpenMap does after sizing the
    -- map (OpenMap's own stitched map follows the canvas size by itself)
    if refitQueued then return end
    refitQueued = true
    ns.After("Timer WorldMap.lua:1450", 0, function()
        refitQueued = false
        if not map:IsShown() or Maximized() or (InCombatLockdown() and map:IsProtected()) then return end
        if map.UpdateSpacerFrameAnchoring then map:UpdateSpacerFrameAnchoring() end
        local sc = map.ScrollContainer
        if sc and sc.OnCanvasSizeChanged then sc:OnCanvasSizeChanged() end
    end)
end

-- At login: OpenMap stops placing the map, Blizzard's map opens windowed without its quest log beside
-- it, and mUI's window comes and goes with it. M, Escape and Blizzard's openers stay the game's own,
-- and L runs the game's own map key (they work in combat, where the map can be protected).
local function HostOpenMap()
    local map = WorldMapFrame
    OpenMapAPI.HoldWindow("MeredanUI", true)
    pcall(SetCVar, "questLogOpen", "0")
    -- Blizzard opens its map full screen while miniWorldMap is "0", and other addons write that (Pretty
    -- Wide Quest Log's "Open the Zone Map Full Size", at login and as the map closes): the map opened as
    -- Blizzard's full screen, without mUI's window. Full screen is mUI's here, so the CVar goes back to
    -- "1" a frame after anyone changes it and after the map closes (after their code), out of combat.
    local function Windowed()
        if InCombatLockdown() then return ns.AfterCombat(Windowed) end
        local ok, now = pcall(GetCVar, "miniWorldMap")
        if ok and now ~= nil and now ~= "1" then pcall(SetCVar, "miniWorldMap", "1") end
    end
    Windowed()
    ns.After("Timer WorldMap.lua:1476", 0, Windowed)
    ns:On("CVAR_UPDATE", "WorldMap.lua:1477", function(_, name)
        if type(name) == "string" and name:lower() == "miniworldmap" then ns.After("Timer WorldMap.lua:1478", 0, Windowed) end
    end)
    -- mUI's quest log is the quest log here. Blizzard's log beside the map lies under mUI's window (Lift):
    -- opened, it only widens Blizzard's frame under mUI's. L opens the map as M does, as in mUI's own
    -- map, through an override binding to the game's own command: no mUI code runs on the key.
    -- Blizzard's log button on the map is hidden, and the CVar goes back to "no log" as the map closes (a
    -- tracker click still opens the log, under mUI's window). Closing the log from mUI's code would lay
    -- Blizzard's window out from addon code (OpenMap's #426, #472).
    local function BindKeys()
        if InCombatLockdown() then return ns.AfterCombat(BindKeys) end
        ClearOverrideBindings(window)
        for _, key in ipairs({ GetBindingKey("TOGGLEQUESTLOG") }) do SetOverrideBinding(window, false, key, "TOGGLEWORLDMAP") end
    end
    BindKeys()
    ns:On("UPDATE_BINDINGS", "WorldMap.lua:1492", BindKeys)
    local toggle = map.SidePanelToggle
    if toggle then
        ns.HookScript(toggle, "OnShow", "OnShow WorldMap.lua:1495", function(self) if not Maximized() then self:Hide() end end)
        if not Maximized() then toggle:Hide() end
    end
    -- mUI's full screen (HostedSize), in the small map's place in the header: Blizzard's map only grows.
    -- In combat too, unless the map is protected then (Dock)
    local full = ns.UI.IconButton(head, "Square", function(self)
        if InCombatLockdown() and map:IsProtected() then
            UIErrorsFrame:AddExternalErrorMessage(ERR_NOT_IN_COMBAT)
            return
        end
        ns.db.mapOpenMapFull = not ns.db.mapOpenMapFull or nil
        ns.SetIcon(self.icon, ns.db.mapOpenMapFull and "Minus" or "Square")
        GameTooltip:Hide()
        Dock()
    end, 26)
    full:SetPoint("RIGHT", compactButton, "RIGHT")
    ns.SetIcon(full.icon, ns.db.mapOpenMapFull and "Minus" or "Square")
    ns.HookScript(full, "OnEnter", "OnEnter WorldMap.lua:1512", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(ns.db.mapOpenMapFull and L["Large map"] or L["Full screen"])
        GameTooltip:Show()
    end)
    ns.HookScript(full, "OnLeave", "OnLeave WorldMap.lua:1517", function() GameTooltip:Hide() end)
    -- (the full screen's size follows the screen's)
    for _, event in ipairs({ "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do
        ns:On(event, "WorldMap.lua:1520", function() if map:IsShown() then Dock() end end)
    end
    -- plugins' pins (MeredanUI_API.AddMapPin, Map/PluginPins.lua) go onto Blizzard's map, from the first
    -- open with a pin: without one, no mUI code runs in Blizzard's map code
    local pinsAttached = false
    local function AttachPins()
        if pinsAttached or not ns.AttachPluginPins or not next(ns.pluginMapPins or {}) then return end
        pinsAttached = true
        ns.AttachPluginPins(map)
        ns.RefreshPluginMapPins() -- the map has refreshed its layers on this open already
    end
    local function Follow()
        if map:IsShown() then AttachPins() end
        if map:IsShown() and not Maximized() then
            Lift()
            Bare(true)
            AnchorHosted()
            window:Show()
            -- (again a frame later: OpenMap and others show some of theirs as the map opens, after this,
            -- and the map may not have its place yet on the first opening)
            ns.After("Timer WorldMap.lua:1540", 0, function()
                if not window:IsShown() then return end
                Bare(true)
                AnchorHosted()
            end)
        else
            Bare(false)
            window:Hide()
        end
        Dock()
    end
    ns.HookScript(map, "OnShow", "OnShow WorldMap.lua:1551", Follow)
    ns.HookScript(map, "OnHide", "OnHide WorldMap.lua:1552", function()
        window:Hide()
        pcall(SetCVar, "questLogOpen", "0")
        ns.After("Timer WorldMap.lua:1555", 0, Windowed)
    end)
    ns.HookScript(map, "OnSizeChanged", "OnSizeChanged WorldMap.lua:1557", function() if window:IsShown() then AnchorHosted() end end)
    for _, method in ipairs({ "Maximize", "Minimize" }) do
        if map[method] then ns.Hook("Hook WorldMap.lua:1559", map, method, Follow) end
    end
    ns.Hook("Hook WorldMap.lua:1561", map, "OnMapChanged", function() OnMapChanged() end)
    -- Blizzard places its map on every open and every panel change: put back right after
    if ShowUIPanel then ns.Hook("Hook WorldMap.lua:1563", "ShowUIPanel", function(frame) if frame == map then Dock() end end) end
    if UpdateUIPanelPositions then ns.Hook("Hook WorldMap.lua:1564", "UpdateUIPanelPositions", function() if map:IsShown() then Dock() end end) end
    ns:On("PLAYER_REGEN_ENABLED", "WorldMap.lua:1565", function() if map:IsShown() then Follow() end end)
    -- a quest opened from chat or the tracker: expanded in mUI's quest log too
    if QuestMapFrame_OpenToQuestDetails then
        ns.Hook("Hook WorldMap.lua:1568", "QuestMapFrame_OpenToQuestDetails", function(questID)
            if not questID then return end
            expandedQuest, scrollToQuest = questID, questID
            if logSearch and logSearch:GetText() ~= "" then logSearch:SetText("") end -- the search would hide it
            RefreshLog()
        end)
    end
end

-- Large window (map + quest log, centred) or small map (map art only, left above the chat)
function ApplyMode()
    local compact = Compact()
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
    if hosted then
        AnchorHosted()
    elseif compact then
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
    -- new size: rebuild zoom levels next frame (after layout) and show the whole map (OpenMap inside:
    -- OpenMap's own zoom)
    ns.After("Timer WorldMap.lua:1611", 0, function()
        if canvas and window:IsShown() and canvas:GetMapID() then
            canvas.ScrollContainer:CreateZoomLevels()
            canvas:ResetZoom()
        end
    end)
    if ns.RelayoutWindows then ns.After("Timer WorldMap.lua:1617", 0, ns.RelayoutWindows) end
end

function SetCompact(on)
    ns.db.mapCompact = on
    GameTooltip:Hide()
    ApplyMode()
end

-- hosted (OpenMap inside) comes as a parameter: Lua 5.1 allows a function 60 upvalues and this one is
-- close to that
local function CreateWindow(hosted)
    local UI = ns.UI
    window = CreateFrame("Frame", "MeredanUIWorldMap", hosted and WorldMapFrame or UIParent)
    window:SetSize(WIDTH, HEIGHT)
    if hosted then
        DressHosted()
    else
        window:SetFrameStrata("HIGH")
        window:SetToplevel(true)
    end
    -- OpenMap inside: the map area takes the mouse, the strips around it the rest
    window:EnableMouse(not hosted)
    window:SetClampedToScreen(not hosted)
    window:SetPoint("CENTER", 0, 30)
    window:Hide()
    if not hosted then UI.Box(window, ns.STYLE.panelColor, true) end
    windowRune = ns.RuneFrame(window)
    -- hosted: the frame's shadow is filled in the middle and darkened OpenMap's map in the see-through area
    if hosted then windowRune.shell.shadow:Hide() end
    if not hosted then tinsert(UISpecialFrames, "MeredanUIWorldMap") end -- hosted: Escape closes Blizzard's map
    window.RefreshLog = RefreshLog
    ns.layoutFrames.worldmap = window

    -- header (drag handle)
    head = CreateFrame("Frame", nil, window)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(PAD + 30)
    if not hosted then ns.MakeWindowDraggable(window, head) end -- hosted: placed with Blizzard's map
    local titleText = UI.Text(head, 16, "LEFT")
    titleText:SetPoint("TOPLEFT", PAD, -PAD - 4)
    titleText:SetText(WORLD_MAP or L["Map"])
    crumbs = CreateFrame("Frame", nil, head)
    crumbs:SetPoint("LEFT", titleText, "RIGHT", 22, 0)
    crumbs:SetSize(600, 22)
    crumbs.buttons, crumbs.seps = {}, {}
    local close = UI.IconButton(head, "Close", function()
        if not hosted then return window:Hide() end
        -- Blizzard's map closes through the game's panel code; in combat it can be protected
        if InCombatLockdown() and WorldMapFrame:IsProtected() then
            UIErrorsFrame:AddExternalErrorMessage(ERR_NOT_IN_COMBAT)
        else
            HideUIPanel(WorldMapFrame)
        end
    end, 26)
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
    ns.SetScript(pinButton, "OnClick", "OnClick WorldMap.lua:1683", function() SetPinMode(not pinMode) end)
    ns.SetScript(pinButton, "OnEnter", "OnEnter WorldMap.lua:1684", function(self) self.muiBevel("hover") end)
    ns.SetScript(pinButton, "OnLeave", "OnLeave WorldMap.lua:1685", function(self) self.muiBevel("normal") end)
    pinButton.active = ns.AddBorder(pinButton, true, 2)
    for _, e in ipairs(pinButton.active) do
        e:SetVertexColor(unpack(UI.ACCENT))
        e:Hide()
    end
    ns.HookScript(pinButton, "OnEnter", "OnEnter WorldMap.lua:1691", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(MAP_PIN or L["Map pin"], 1, 1, 1)
        GameTooltip:AddLine(L["Click the map to place a pin (or Ctrl+click anytime). Click the pin again to remove it."], nil, nil, nil, true)
        GameTooltip:Show()
    end)
    ns.HookScript(pinButton, "OnLeave", "OnLeave WorldMap.lua:1697", function() GameTooltip:Hide() end)
    optionsButton = UI.Button(head, L["Display"], function()
        options:SetShown(not options:IsShown())
        for _, row in ipairs(options) do row.Update() end
    end, 110)
    optionsButton:SetHeight(26)
    compactButton = UI.IconButton(head, "Minus", function() SetCompact(true) end, 26)
    compactButton:SetPoint("RIGHT", close, "LEFT", -6, 0)
    ns.HookScript(compactButton, "OnEnter", "OnEnter WorldMap.lua:1705", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Small map"])
        GameTooltip:Show()
    end)
    ns.HookScript(compactButton, "OnLeave", "OnLeave WorldMap.lua:1710", function() GameTooltip:Hide() end)
    optionsButton:SetPoint("RIGHT", compactButton, "LEFT", -6, 0)
    local chevron = UI.Icon(optionsButton, "ChevronDown", 12, UI.MUTED)
    chevron:SetPoint("RIGHT", -8, 0)
    optionsButton.Text:ClearAllPoints()
    optionsButton.Text:SetPoint("CENTER", -6, 0)

    -- map on the left
    holder = CreateFrame("Frame", nil, window)
    UI.Inset(holder, { 0, 0, 0, 0 })
    holder:SetClipsChildren(true)
    if not hosted then canvas = CreateCanvas(holder) end
    pinButton:SetParent(holder)
    pinButton:ClearAllPoints()
    pinButton:SetPoint("TOPLEFT", 12, -12)
    pinButton:SetFrameLevel(9000) -- above all map pins and revealed areas (Map/MapExtras.lua)
    -- Other addons' layers join on the first show (Open), not when the window is built (loading
    -- screen): on the hidden canvas their pins (HereBeDragons, Questie) worked on every zone and quest
    -- change while nobody saw them.
    local layersAttached = false
    function window.AttachLayers()
        if layersAttached or hosted then return end -- hosted: the addons draw on OpenMap's map themselves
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
    -- hosted: OpenMap shows dungeons on its own map
    if ns.DungeonMapView and not hosted then ns.DungeonMapView.Attach(holder, function() OnMapChanged() end) end
    coords = CreateFrame("Frame", nil, holder)
    coords:SetHeight(22)
    coords:SetPoint("BOTTOMLEFT", 12, 12)
    coords:SetFrameLevel(9000) -- above all map pins and revealed areas (Map/MapExtras.lua)
    UI.Box(coords, { 0, 0, 0, 0.6 })
    coords.text = UI.Text(coords, 12, "LEFT")
    coords.text:SetPoint("LEFT", 10, 0)
    local tick = 0
    ns.SetOnUpdate(coords, "OnUpdate WorldMap.lua:1758", ns.PerfProbe("Map: coords", function(_, elapsed)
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
    ns.HookScript(enlarge, "OnEnter", "OnEnter WorldMap.lua:1776", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Large map"])
        GameTooltip:Show()
    end)
    ns.HookScript(enlarge, "OnLeave", "OnLeave WorldMap.lua:1781", function() GameTooltip:Hide() end)
    -- small map: grip bottom right to resize (width follows the cursor, height keeps 3:2; the map
    -- stays anchored above the chat). Zoom levels are rebuilt when the drag ends (ApplyMode).
    compactGrip = CreateFrame("Button", nil, holder)
    compactGrip:SetSize(18, 18)
    compactGrip:SetPoint("BOTTOMRIGHT", -2, 2)
    compactGrip:SetFrameLevel(9000)
    compactGrip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    compactGrip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    compactGrip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    ns.SetScript(compactGrip, "OnMouseDown", "OnMouseDown WorldMap.lua:1791", function(self)
        ns.SetOnUpdate(self, "OnUpdate WorldMap.lua:1792", function()
            local x = GetCursorPosition() / UIParent:GetEffectiveScale()
            local left = window:GetLeft()
            if not left then return end
            local w = math.max(COMPACT_MIN, math.min(COMPACT_MAX, x - left))
            window:SetSize(w, math.floor(w * COMPACT_H / COMPACT_W + 0.5))
        end)
    end)
    ns.SetScript(compactGrip, "OnMouseUp", "OnMouseUp WorldMap.lua:1800", function(self)
        ns.SetOnUpdate(self, "OnUpdate WorldMap.lua:1801", nil)
        ns.db.mapCompactWidth = math.floor(window:GetWidth() + 0.5)
        ApplyMode()
    end)
    ns.HookScript(compactGrip, "OnEnter", "OnEnter WorldMap.lua:1805", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Drag to resize"])
        GameTooltip:Show()
    end)
    ns.HookScript(compactGrip, "OnLeave", "OnLeave WorldMap.lua:1810", function() GameTooltip:Hide() end)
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
    ns.HookScript(logSearch, "OnTextChanged", "OnTextChanged WorldMap.lua:1836", function(self)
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
    ns.HookScript(filterButton, "OnEnter", "OnEnter WorldMap.lua:1849", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Filter"])
        for _, entry in ipairs(QUEST_FILTERS) do
            if Filters()[entry.key] then GameTooltip:AddLine(L[entry.label], 0.56, 0.8, 0.71) end
        end
        GameTooltip:Show()
    end)
    ns.HookScript(filterButton, "OnLeave", "OnLeave WorldMap.lua:1857", function()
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
    ns.HookScript(cleanButton, "OnEnter", "OnEnter WorldMap.lua:1870", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Clean up quest log"])
        local n = #GrayQuests()
        GameTooltip:AddLine(n > 0 and L["%d gray quests"]:format(n) or L["No gray quests in your log."], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    ns.HookScript(cleanButton, "OnLeave", "OnLeave WorldMap.lua:1877", function() GameTooltip:Hide() end)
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
    ns.SetScript(trackAll, "OnClick", "OnClick WorldMap.lua:1894", function()
        local on = not AllTracked()
        for _, id in ipairs(visibleQuests) do
            if on then C_QuestLog.AddQuestWatch(id) else C_QuestLog.RemoveQuestWatch(id) end
        end
        RefreshLog()
    end)
    ns.SetScript(trackAll, "OnEnter", "OnEnter WorldMap.lua:1901", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(AllTracked() and L["Untrack all"] or L["Track all"])
        GameTooltip:Show()
    end)
    ns.SetScript(trackAll, "OnLeave", "OnLeave WorldMap.lua:1906", function() GameTooltip:Hide() end)
    logCount:SetPoint("LEFT", cleanButton, "RIGHT", 8, 0)
    logCount:SetPoint("RIGHT", trackAll, "LEFT", -10, 0)
    logList = UI.ScrollArea(logPane)
    logList:SetPoint("TOPLEFT", logSearch, "BOTTOMLEFT", 0, -10)
    logList:SetPoint("BOTTOMRIGHT", -PAD - 8, 40)
    logList.child:SetWidth(LOG_W - 8)
    if ns.DungeonPanel and not hosted then ns.DungeonPanel.Attach(logPane, logSearch, logList, { logSearch, filterButton, cleanButton, logCount, trackAll, logList }) end

    footer = UI.Text(logPane, 12, "LEFT", UI.MUTED)
    footer:SetPoint("BOTTOMLEFT", PAD, 14)
    local footerHint = UI.Text(logPane, 12, "RIGHT", UI.MUTED)
    footerHint:SetPoint("BOTTOMRIGHT", -PAD, 14)
    footerHint:SetText(L["Ctrl+click: map pin · Right-click: up one level · Mouse wheel: zoom"])
    -- hosted: OpenMap has its own pin, coordinates, zoom and display menu; no small map
    if hosted then
        for _, region in ipairs({ pinButton, coords, optionsButton, compactButton, footerHint }) do region:Hide() end
    end
    CreateOptions()
    ApplyMode()

    -- fade while moving; mouse over the map shows it fully (hosted: only mUI's frame would fade)
    if not hosted then
        ns.HookOnUpdate(window, "OnUpdate WorldMap.lua:1929", ns.PerfProbe("Map: fade", function(self, elapsed)
            local target = 1
            if ns.db.mapFadeMoving ~= false and IsPlayerMoving() and not self:IsMouseOver() then target = FADE_ALPHA end
            local alpha = self:GetAlpha()
            if alpha ~= target then
                local step = elapsed * FADE_SPEED
                self:SetAlpha(alpha < target and math.min(target, alpha + step) or math.max(target, alpha - step))
            end
        end))
    end

    ns.HookScript(window, "OnShow", "OnShow WorldMap.lua:1940", function()
        if not hosted then PlaySound(SOUNDKIT.IG_QUEST_LOG_OPEN) end -- hosted: Blizzard's map has its own
        -- dungeon map: the clicked swirl, else the instance you are in. Next frame, after the canvas
        -- has set its zone (a map change closes the dungeon view).
        local view = ns.DungeonMapView
        if view and not hosted then
            local wanted = view.wanted
            view.wanted = nil
            ns.After("Timer WorldMap.lua:1948", 0, function()
                if not window:IsShown() then return end
                local inInstance, kind = IsInInstance()
                local instance = inInstance and (kind == "party" or kind == "raid") and select(8, GetInstanceInfo())
                view.Show(wanted or instance)
            end)
        end
        OnMapChanged()
        local compact = ns.db.mapCompact and not hosted
        if not compact then LayoutLog() end
        if compact and ns.RelayoutWindows then ns.After("Timer WorldMap.lua:1958", 0, ns.RelayoutWindows) end
        -- On first open Blizzard computes the zoom before layout (map too big, bottom cut off):
        -- after layout, rebuild zoom levels and show the whole map
        ns.After("Timer WorldMap.lua:1961", 0, function()
            if canvas and window:IsShown() and canvas:GetMapID() then
                canvas.ScrollContainer:CreateZoomLevels()
                canvas:ResetZoom()
            end
        end)
    end)
    ns.HookScript(window, "OnHide", "OnHide WorldMap.lua:1968", function()
        if not hosted then PlaySound(SOUNDKIT.IG_QUEST_LOG_CLOSE) end
        options:Hide()
        if pinMode then SetPinMode(false) end
        window:SetAlpha(1)
        if ns.db.mapCompact and not hosted and ns.RelayoutWindows then ns.After("Timer WorldMap.lua:1973", 0, ns.RelayoutWindows) end
    end)
end

-- Opening -----------------------------------------------------------------------------------------

local BuildWindow = ns.PerfProbe("Map open: build window", function() CreateWindow(hosted) end)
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
    if hosted or not (view and view.Has(instance)) then return false end -- hosted: OpenMap's dungeon maps
    if window and window:IsShown() then return view.Show(instance) end
    view.wanted = instance
    Open()
    return true
end

local function Toggle()
    if hosted then return ToggleWorldMap() end -- Blizzard's: mUI's window follows its map
    if window and window:IsShown() then window:Hide() else Open() end
end
ns.ToggleWorldMap = Toggle
-- open on a given map (tracker: Questie target zone)
function ns.OpenWorldMap(mapID)
    if Enabled() and not hosted then Open(mapID) elseif OpenWorldMap then OpenWorldMap(mapID) end
end

-- mUI's map instead of Blizzard's: M, L, the micro button and Blizzard's openers lead to the window
local function ReplaceBlizzardMap()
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
    ns.SetScript(toggle, "OnClick", "OnClick WorldMap.lua:2024", Toggle)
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
    ns:On("UPDATE_BINDINGS", "WorldMap.lua:2035", BindKeys)
    if QuestLogMicroButton then ns.SetScript(QuestLogMicroButton, "OnClick", "OnClick WorldMap.lua:2036", Toggle) end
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
end

ns:On("PLAYER_LOGIN", "WorldMap.lua:2061", function()
    if not Enabled() then return end
    hosted = ns.MapHostsOpenMap and ns.MapHostsOpenMap() or false
    -- the window is built here, behind the loading screen (~235 ms on the first open, measured
    -- 07.12.2026); other addons' pin layers join on the first open (window.AttachLayers)
    if not window then BuildWindow() end
    if hosted then HostOpenMap() else ReplaceBlizzardMap() end

    for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED",
        "QUEST_TURNED_IN", "SUPER_TRACKING_CHANGED", "UNIT_QUEST_LOG_CHANGED" }) do
        ns:On(event, "WorldMap.lua:2071", function() if window and window:IsShown() then RefreshLog() end end)
    end
    -- Focus changed elsewhere (tracker, map pin ...) while the map is open: collapse old quest, expand
    -- new one, scroll the list to it, show its zone. Nothing happens while the map is closed.
    ns:On("SUPER_TRACKING_CHANGED", "WorldMap.lua:2075", function()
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
        if mapID and mapID > 0 and Map():GetMapID() ~= mapID then SetMap(mapID) end
        RefreshLog()
    end)
    -- map follows the player on zone change (only while it shows the player's map; hosted: OpenMap's)
    local playerMap = MapUtil.GetDisplayableMapForPlayer()
    for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "NEW_WMO_CHUNK" }) do
        ns:On(event, "WorldMap.lua:2092", function()
            local now = MapUtil.GetDisplayableMapForPlayer()
            if canvas and window:IsShown() and canvas:GetMapID() == playerMap and now ~= playerMap then canvas:SetMapID(now) end
            playerMap = now
        end)
    end
    ns:On("USER_WAYPOINT_UPDATED", "WorldMap.lua:2098", function() if pinMode then SetPinMode(false) end end)
end)
