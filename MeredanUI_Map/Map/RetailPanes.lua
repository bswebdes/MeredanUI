-- Retail: side tabs of the mUI world map (Quests, Events, Legend), like Blizzard's QuestMapFrame
-- (QuestLogDisplayMode Quests/Events/MapLegend). Tabs sit outside the right window edge like the
-- character window's (square item frames, accent edge when active, grey when not). The quest log
-- stays Map/WorldMap.lua's; Events and Legend are drawn here from Blizzard's own data:
--   Events: C_EventScheduler (ongoing + scheduled, reminders), click = OpenMapToEventPoi (our map,
--           WorldMap.lua redirects OpenWorldMap).
--   Legend: Blizzard's MapLegendData / MapLegendPinDefinitions, so new map symbols appear by
--           themselves; hovering an entry makes the matching pins on our canvas glow.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_RETAIL then return end
local L = ns.L

local TAB_SIZE, TAB_STEP = 40, 46 -- like the character window
local ROW_H = 40

local TABS = {
    { key = "quests", atlas = "questlog-tab-icon-quest", tip = QUESTS_LABEL or L["Quests"] },
    { key = "events", atlas = "questlog-tab-icon-event", tip = EVENT_SCHEDULER_FRAME_LABEL or L["Events"],
        available = function() return C_EventScheduler and C_EventScheduler.CanShowEvents and C_EventScheduler.CanShowEvents() end },
    { key = "legend", atlas = "questlog-tab-icon-maplegend", tip = MAP_LEGEND_FRAME_LABEL or L["Map legend"],
        available = function() return MapLegendData ~= nil end },
}

local function SectionHeader(parent, text)
    local UI = ns.UI
    local header = CreateFrame("Frame", nil, parent)
    header:SetHeight(28)
    UI.Card(header)
    header.text = UI.Heading(header, 13, "LEFT")
    header.text:SetPoint("LEFT", 8, 0)
    header.text:SetText(text)
    return header
end

-- Events -------------------------------------------------------------------------------------------

local function TimeLeftText(seconds)
    if not seconds or seconds <= 0 then return nil end
    if seconds >= 3600 then return L["%d h %d min"]:format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)) end
    return L["%d min"]:format(math.max(1, math.floor(seconds / 60)))
end

local function DayLabel(stamp)
    local now, day = date("*t"), date("*t", stamp)
    if day.yday == now.yday and day.year == now.year then return L["Today"] end
    local tomorrow = date("*t", time() + 86400)
    if day.yday == tomorrow.yday and day.year == tomorrow.year then return L["Tomorrow"] end
    return CALENDAR_WEEKDAY_NAMES and CALENDAR_WEEKDAY_NAMES[day.wday] or date("%A", stamp)
end

local function PoiInfo(eventInfo)
    local info = C_AreaPoiInfo.GetAreaPOIInfo(nil, eventInfo.areaPoiID)
    if not info then return end
    local display = eventInfo.displayInfo or {}
    if display.hideDescription then info.description = nil end
    if display.overrideTooltipWidgetSetID then info.tooltipWidgetSet = display.overrideTooltipWidgetSetID end
    if display.overrideAtlas then info.atlasName = display.overrideAtlas end
    return info
end

local function CreateEvents(pane)
    local UI = ns.UI
    local events = { rows = {}, headers = {} }
    events.list = UI.ScrollArea(pane)
    events.list:SetPoint("TOPLEFT")
    events.list:SetPoint("BOTTOMRIGHT")
    events.empty = UI.Text(pane, 13, "CENTER", UI.MUTED)
    events.empty:SetPoint("TOP", 0, -40)
    events.empty:SetWidth(280)

    local function Row(i)
        if events.rows[i] then return events.rows[i] end
        local row = CreateFrame("Button", nil, events.list.child)
        row:SetHeight(ROW_H)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.bg:SetColorTexture(1, 1, 1, 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(24, 24)
        row.icon:SetPoint("LEFT", 4, 0)
        row.time = UI.Text(row, 13, "LEFT", UI.TEXT)
        row.time:SetPoint("LEFT", 34, 0)
        row.time:SetWidth(52)
        row.name = UI.Text(row, 13, "LEFT")
        row.name:SetWordWrap(false)
        row.sub = UI.Text(row, 12, "LEFT", UI.MUTED)
        row.sub:SetWordWrap(false)
        row.bell = UI.IconButton(row, "Bell", function(self)
            local info = self:GetParent().eventInfo
            if not (info and info.eventKey) then return end
            if info.hasReminder then C_EventScheduler.ClearReminder(info.eventKey) else C_EventScheduler.SetReminder(info.eventKey) end
        end, 24)
        row.bell:SetPoint("RIGHT", -4, 0)
        row.check = UI.Icon(row, "Check", 14, UI.ACCENT)
        row.check:SetPoint("RIGHT", -10, 0)
        ns.SetScript(row, "OnEnter", "OnEnter RetailPanes.lua:Event", function(self)
            self.bg:SetColorTexture(1, 1, 1, 0.04)
            if self.poiInfo and AreaPoiUtil and AreaPoiUtil.TryShowTooltip then
                local info = self.poiInfo
                if self.endTime then
                    info.secondsLeft, info.forceHideTimer = self.endTime - time(), false
                else
                    info.secondsLeft, info.forceHideTimer = nil, true
                end
                AreaPoiUtil.TryShowTooltip(self, "ANCHOR_RIGHT", info)
            end
        end)
        ns.SetScript(row, "OnLeave", "OnLeave RetailPanes.lua:Event", function(self)
            self.bg:SetColorTexture(1, 1, 1, 0)
            GameTooltip:Hide()
        end)
        ns.SetScript(row, "OnClick", "OnClick RetailPanes.lua:Event", function(self, button)
            local areaPoiID = self.eventInfo and self.eventInfo.areaPoiID
            if not areaPoiID then return end
            if button == "RightButton" then
                -- focus like Blizzard's context menu: super-track the event's map pin
                local _, current = C_SuperTrack.GetSuperTrackedMapPin(Enum.SuperTrackingMapPinType.AreaPOI)
                if current == areaPoiID then
                    C_SuperTrack.ClearSuperTrackedMapPin(Enum.SuperTrackingMapPinType.AreaPOI)
                    return
                end
                C_SuperTrack.SetSuperTrackedMapPin(Enum.SuperTrackingMapPinType.AreaPOI, areaPoiID)
            end
            if OpenMapToEventPoi then OpenMapToEventPoi(areaPoiID) end
        end)
        events.rows[i] = row
        return row
    end

    local function Header(i, text)
        local header = events.headers[i] or SectionHeader(events.list.child, text)
        events.headers[i] = header
        header.text:SetText(text)
        return header
    end

    function events.Refresh()
        if not pane:IsVisible() then return end
        for _, r in ipairs(events.rows) do r:Hide() end
        for _, h in ipairs(events.headers) do h:Hide() end
        local ongoing = C_EventScheduler.GetOngoingEvents()
        local scheduled = C_EventScheduler.GetScheduledEvents()
        if not ongoing and not scheduled then
            events.empty:SetText(C_EventScheduler.HasData() and (EVENT_SCHEDULER_NO_EVENTS or L["No events right now."]) or L["Loading …"])
            events.empty:Show()
            events.list:SetContentHeight(0)
            return
        end
        events.empty:Hide()
        local width = events.list:GetWidth() - 8
        local y, nRows, nHeaders = 0, 0, 0
        local function Place(frame, height)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", 0, -y)
            frame:SetWidth(width)
            frame:Show()
            y = y + height
        end
        local now = time()
        if ongoing and #ongoing > 0 then
            nHeaders = nHeaders + 1
            Place(Header(nHeaders, L["Happening now"]), 32)
            for _, eventInfo in ipairs(ongoing) do
                local info = PoiInfo(eventInfo)
                if info then
                    nRows = nRows + 1
                    local row = Row(nRows)
                    row.eventInfo, row.poiInfo = eventInfo, info
                    local seconds = C_AreaPoiInfo.GetAreaPOISecondsLeft and C_AreaPoiInfo.GetAreaPOISecondsLeft(eventInfo.areaPoiID)
                    row.endTime = seconds and seconds > 0 and (now + seconds) or nil
                    row.icon:SetAtlas(info.atlasName)
                    row.time:Hide()
                    row.name:SetPoint("TOPLEFT", 34, -4)
                    row.name:SetPoint("RIGHT", -30, 0)
                    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
                    row.sub:SetPoint("RIGHT", -30, 0)
                    row.name:SetText(info.name or "")
                    local zone = C_EventScheduler.GetEventZoneName(eventInfo.areaPoiID) or ""
                    local left = TimeLeftText(seconds)
                    row.sub:SetText(left and (zone .. "  ·  |cffd9b25b" .. L["%s left"]:format(left) .. "|r") or zone)
                    row.name:SetTextColor(unpack(eventInfo.rewardsClaimed and ns.UI.MUTED or ns.UI.TEXT))
                    row.bell:Hide()
                    row.check:SetShown(eventInfo.rewardsClaimed and true or false)
                    Place(row, ROW_H)
                end
            end
            y = y + 6
        end
        local lastDay
        local limit = Constants and Constants.EventScheduler and Constants.EventScheduler.SCHEDULED_EVENT_FUTURE_LIMIT or 30
        local shown, seen = 0, {}
        for _, eventInfo in ipairs(scheduled or {}) do
            if shown < limit and not seen[eventInfo.eventKey] and eventInfo.endTime > now then
                seen[eventInfo.eventKey] = true
                local info = PoiInfo(eventInfo)
                if info then
                    shown = shown + 1
                    local day = DayLabel(eventInfo.startTime)
                    if day ~= lastDay then
                        nHeaders = nHeaders + 1
                        Place(Header(nHeaders, day), 32)
                        lastDay = day
                    end
                    nRows = nRows + 1
                    local row = Row(nRows)
                    row.eventInfo, row.poiInfo = eventInfo, info
                    local active = now >= eventInfo.startTime
                    row.endTime = active and not (eventInfo.displayInfo and eventInfo.displayInfo.hideTimeLeft) and eventInfo.endTime or nil
                    row.icon:SetAtlas(info.atlasName)
                    local t = date("*t", eventInfo.startTime)
                    row.time:SetText(GameTime_GetFormattedTime and GameTime_GetFormattedTime(t.hour, t.min, true) or ("%02d:%02d"):format(t.hour, t.min))
                    row.time:SetTextColor(unpack(active and { 0.85, 0.7, 0.36 } or ns.UI.TEXT))
                    row.time:Show()
                    row.name:SetPoint("TOPLEFT", 90, -4)
                    row.name:SetPoint("RIGHT", -32, 0)
                    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
                    row.sub:SetPoint("RIGHT", -32, 0)
                    row.name:SetText(info.name or "")
                    row.sub:SetText(C_EventScheduler.GetEventZoneName(eventInfo.areaPoiID) or "")
                    row.name:SetTextColor(unpack(eventInfo.rewardsClaimed and ns.UI.MUTED or ns.UI.TEXT))
                    row.check:SetShown(eventInfo.rewardsClaimed and true or false)
                    row.bell:SetShown(not eventInfo.rewardsClaimed)
                    row.bell.icon:SetVertexColor(unpack(eventInfo.hasReminder and ns.UI.ACCENT or ns.UI.MUTED))
                    Place(row, ROW_H)
                end
            end
        end
        events.list:SetContentHeight(y + 8)
    end

    ns.HookScript(pane, "OnShow", "OnShow RetailPanes.lua:Events", function()
        C_EventScheduler.RequestEvents()
        events.Refresh()
    end)
    ns:On("EVENT_SCHEDULER_UPDATE", "RetailPanes.lua:EventsUpdate", function() events.Refresh() end)
    -- times and "starts now" move on while the tab is open
    ns.NewTicker("Timer RetailPanes.lua:Events", 30, function() if pane:IsVisible() then events.Refresh() end end)
    return events
end

-- Legend -------------------------------------------------------------------------------------------

local function MetaDataMatches(meta, pin)
    if not meta then return true end
    if meta.Style and pin.GetStyle and pin:GetStyle() == meta.Style then return true end
    if meta.questClassification and pin.GetQuestClassification and pin:GetQuestClassification() == meta.questClassification then return true end
    if meta.isRaid ~= nil and pin.isRaid ~= nil and meta.isRaid == pin.isRaid then return true end
    if meta.worldQuestType and pin.worldQuestType and pin.worldQuestType == meta.worldQuestType then return true end
    local atlas = pin.poiInfo and pin.poiInfo.atlasName
    if meta.Atlas and atlas and meta.Atlas == atlas then return true end
    if meta.AtlasPrefix and atlas and atlas:find(meta.AtlasPrefix, 1, true) == 1 then return true end
    return false
end

local function CreateLegend(pane, canvas)
    local UI = ns.UI
    local list = UI.ScrollArea(pane)
    list:SetPoint("TOPLEFT")
    list:SetPoint("BOTTOMRIGHT")
    local built = false
    local function Build()
        if built or not MapLegendData then return end
        built = true
        local width = list:GetWidth() - 8
        local colW = math.floor(width / 2)
        local y = 0
        for _, category in ipairs(MapLegendData) do
            local header = SectionHeader(list.child, category.CategoryTitle or "")
            header:SetPoint("TOPLEFT", 0, -y)
            header:SetWidth(width)
            y = y + 32
            local col = 0
            for _, id in ipairs(category.CategoryData or {}) do
                local def = MapLegendPinDefinitions and MapLegendPinDefinitions[id]
                if def then
                    local button = CreateFrame("Button", nil, list.child)
                    button:SetSize(colW - 4, 30)
                    button:SetPoint("TOPLEFT", col * colW, -y)
                    local glow = button:CreateTexture(nil, "BACKGROUND")
                    glow:SetAllPoints()
                    glow:SetColorTexture(1, 1, 1, 0)
                    if def.BackgroundAtlas then
                        local back = button:CreateTexture(nil, "BACKGROUND", nil, 1)
                        back:SetAtlas(def.BackgroundAtlas)
                        back:SetSize(26, 26)
                        back:SetPoint("LEFT", 2, 0)
                    end
                    local icon = button:CreateTexture(nil, "ARTWORK")
                    icon:SetAtlas(def.Atlas, true)
                    local w, h = icon:GetSize()
                    local scale = math.min(1, 24 / math.max(w or 24, h or 24, 1))
                    icon:SetSize((def.fixedWidth or w or 24) * scale, (def.fixedHeight or h or 24) * scale)
                    icon:SetPoint("CENTER", button, "LEFT", 15, 0)
                    local text = UI.Text(button, 13, "LEFT")
                    text:SetPoint("LEFT", 32, 0)
                    text:SetPoint("RIGHT", -2, 0)
                    text:SetWordWrap(false)
                    text:SetText(def.Name or "")
                    local lit = {}
                    ns.SetScript(button, "OnEnter", "OnEnter RetailPanes.lua:Legend", function(self)
                        glow:SetColorTexture(1, 1, 1, 0.05)
                        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
                        GameTooltip:SetText(def.Name or "", 1, 1, 1)
                        if def.Tooltip then GameTooltip:AddLine(def.Tooltip, nil, nil, nil, true) end
                        GameTooltip:Show()
                        for _, template in ipairs(def.TemplateNames or {}) do
                            for pin in canvas:EnumeratePinsByTemplate(template) do
                                if pin.ShowMapLegendGlow and MetaDataMatches(def.MetaData, pin) then
                                    pin:ShowMapLegendGlow()
                                    lit[#lit + 1] = pin
                                end
                            end
                        end
                    end)
                    ns.SetScript(button, "OnLeave", "OnLeave RetailPanes.lua:Legend", function()
                        glow:SetColorTexture(1, 1, 1, 0)
                        GameTooltip:Hide()
                        for _, pin in ipairs(lit) do if pin.HideMapLegendGlow then pin:HideMapLegendGlow() end end
                        wipe(lit)
                    end)
                    col = col + 1
                    if col == 2 then col, y = 0, y + 32 end
                end
            end
            if col > 0 then y = y + 32 end
            y = y + 8
        end
        list:SetContentHeight(y)
    end
    ns.HookScript(pane, "OnShow", "OnShow RetailPanes.lua:Legend", Build)
end

-- Tabs ---------------------------------------------------------------------------------------------

-- window = the map window, parent = the quest log pane (hidden with the small map, so are the tabs),
-- area = where the quest log sits (Events/Legend take the same place), questWidgets = the quest
-- log's own widgets (hidden while another tab shows), canvas = the map.
function ns.AttachRetailTabs(window, parent, area, questWidgets, canvas)
    local UI = ns.UI
    local panes, buttons = {}, {}
    local current = "quests"
    local function MakePane()
        local pane = CreateFrame("Frame", nil, parent)
        pane:SetAllPoints(area)
        pane:Hide()
        return pane
    end
    panes.events = MakePane()
    panes.legend = MakePane()
    CreateEvents(panes.events)
    CreateLegend(panes.legend, canvas)

    local function Select(key)
        current = key
        for _, w in ipairs(questWidgets) do w:SetShown(key == "quests") end
        panes.events:SetShown(key == "events")
        panes.legend:SetShown(key == "legend")
        for _, b in ipairs(buttons) do
            local on = b.def.key == key
            for _, e in ipairs(b.active) do e:SetShown(on) end
            b.icon:SetDesaturated(not on)
            b.icon:SetAlpha(on and 1 or 0.7)
        end
        if key == "quests" and window.RefreshLog then window.RefreshLog() end
    end

    local slot = 0
    for _, def in ipairs(TABS) do
        local button = CreateFrame("Button", nil, parent)
        button:SetSize(TAB_SIZE, TAB_SIZE)
        ns.AddSlotBackground(button)
        ns.AddItemFrame(button, nil, 2)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        ns.InsetItemIcon(button, button.icon, nil, 2)
        button.icon:SetAtlas(def.atlas)
        button.active = ns.AddBorder(button, true, 2)
        for _, edge in ipairs(button.active) do edge:SetVertexColor(unpack(UI.ACCENT)) end
        button.def = def
        ns.SetScript(button, "OnEnter", "OnEnter RetailPanes.lua:Tab", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(def.tip, 1, 1, 1)
            GameTooltip:Show()
        end)
        ns.SetScript(button, "OnLeave", "OnLeave RetailPanes.lua:Tab", function() GameTooltip:Hide() end)
        ns.SetScript(button, "OnClick", "OnClick RetailPanes.lua:Tab", function() Select(def.key) end)
        buttons[#buttons + 1] = button
    end
    -- tabs that have nothing (no events on this realm) stay away; the rest close up
    local function Layout()
        slot = 0
        for _, b in ipairs(buttons) do
            local ok = not b.def.available or b.def.available()
            b:SetShown(ok)
            if ok then
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", window, "TOPRIGHT", ns.SideTabX(), -60 - slot * TAB_STEP)
                slot = slot + 1
            end
        end
        if current ~= "quests" then
            for _, b in ipairs(buttons) do
                if b.def.key == current and not b:IsShown() then return Select("quests") end
            end
        end
    end
    window.extraRight = TAB_STEP
    ns.HookScript(window, "OnShow", "OnShow RetailPanes.lua:Tabs", function() Layout() Select(current) end)
    window.SelectTab = Select
    window.SetTabsShown = function(on) for _, b in ipairs(buttons) do b:SetShown(on and (not b.def.available or b.def.available())) end end
    Layout()
    Select("quests")
end
