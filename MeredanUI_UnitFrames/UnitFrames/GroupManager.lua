-- Group manager: replaces Blizzard's CompactRaidFrameManager in the mUI look (ready check, roles,
-- countdown, raid/world markers, ping restriction, leave buttons). Closed it is a slim metal grip in
-- the free margin on the left; the grip opens the window, the X closes it.
-- Markers are secure buttons (raidtarget/worldmarker) so they work in combat; expand/tabs use
-- SecureHandlerClickTemplate, layout changes only out of combat. Shown only while grouped.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local WIDTH, PAD = 230, 12
-- Grip: the bar itself, the button it becomes on mouseover, and the clickable strip around the bar
local GRIP_X, GRIP_W, GRIP_H, KNOB_X, KNOB, STRIP_W = 3, 5, 45, 6, 26, 12
local INNER = WIDTH - 2 * PAD
local CELL, GAP = 36, 5
local ICON_PATH = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"

-- Blizzard order: skull, cross, square, moon / triangle, diamond, circle, star
local UNIT_ORDER = { 8, 7, 6, 5, 4, 3, 2, 1 }
-- Raid target icon -> world marker index (inverse of Blizzard's WORLD_RAID_MARKER_ORDER)
local WORLD_FOR_ICON = { [8] = 8, [7] = 4, [6] = 1, [5] = 7, [4] = 2, [3] = 3, [2] = 6, [1] = 5 }

local root, panel, grip
local sections = {}
local unitButtons, worldButtons = {}, {}
local ticker
local demo -- preview (/mui t) without a group: shown as the leader of a full party
local DRIVER = "[group] show; hide"

local function Enabled() return ns.db and ns.db.groupManager ~= false end

-- Check for secret values first (Midnight API); when in doubt: false
local function Bool(v)
    if issecretvalue and issecretvalue(v) then return false end
    return v and true or false
end

local function IsLeader() return demo or Bool(UnitIsGroupLeader("player")) end
local function HasRights()
    return IsLeader() or (IsInRaid() and Bool(UnitIsGroupAssistant("player")))
end
local function CanMark() return not IsInRaid() or HasRights() end
local function PingsEnabled() return C_Ping and C_Ping.IsPingSystemEnabled and C_Ping.IsPingSystemEnabled() end

-- Widgets ------------------------------------------------------------------------------------------

local function Tooltip(frame, text)
    ns.HookScript(frame, "OnEnter", "OnEnter GroupManager.lua:47", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(frame, "OnLeave", "OnLeave GroupManager.lua:52", GameTooltip_Hide)
end

local function SectionLabel(text)
    local label = ns.UI.Heading(panel, 11, "LEFT")
    label:SetText(text:upper())
    return label
end

-- Field background with border; hover brightens, :SetMarked(true) = sage border
local function Cell(button)
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.UI.FIELD))
    local edges = ns.AddBorder(button)
    local normal = { edges[1]:GetVertexColor() }
    button.bg, button.edges = bg, edges
    function button:SetMarked(on)
        local c = on and ns.UI.ACCENT or normal
        for _, e in ipairs(edges) do e:SetVertexColor(c[1], c[2], c[3], 1) end
    end
    ns.HookScript(button, "OnEnter", "OnEnter GroupManager.lua:73", function() bg:SetColorTexture(unpack(ns.UI.HOVER)) end)
    ns.HookScript(button, "OnLeave", "OnLeave GroupManager.lua:74", function() bg:SetColorTexture(unpack(ns.UI.FIELD)) end)
    button:SetMarked(false)
end

-- Button with text and arrow (dropdown)
local function Dropdown(parent, width, height, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    Cell(button)
    button.Text = ns.UI.Text(button, 13, "LEFT")
    button.Text:SetPoint("LEFT", 8, 0)
    local arrow = ns.UI.Icon(button, "ChevronDown", 12, ns.UI.MUTED)
    arrow:SetPoint("RIGHT", -8, 0)
    button.arrow = arrow
    ns.SetScript(button, "OnClick", "OnClick GroupManager.lua:88", onClick)
    return button
end

local function IconButton(parent, icon, tip, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(40, 34)
    Cell(button)
    button.icon = ns.UI.Icon(button, icon, 18)
    button.icon:SetPoint("CENTER")
    ns.SetScript(button, "OnClick", "OnClick GroupManager.lua:98", onClick)
    Tooltip(button, tip)
    return button
end

-- Group actions do nothing in the preview
local function Real(action)
    return function() if not demo then action() end end
end

local function TextButton(parent, label, color, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(INNER, 28)
    Cell(button)
    button.Text = ns.UI.Text(button, 13, "CENTER", color)
    button.Text:SetPoint("CENTER")
    button.Text:SetText(label)
    button.color = color or ns.UI.TEXT
    ns.SetScript(button, "OnClick", "OnClick GroupManager.lua:116", onClick)
    ns.Hook("Hook GroupManager.lua:117", button, "SetEnabled", function(self, on)
        self.Text:SetTextColor(unpack(on and self.color or { 0.36, 0.39, 0.38 }))
    end)
    return button
end

-- Secure marker button; kind = "raidtarget" or "worldmarker"
local function MarkerButton(parent, kind, marker, special)
    local b = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
    b:SetSize(CELL, CELL)
    b:RegisterForClicks("AnyUp", "AnyDown")
    Cell(b)
    b:SetAttribute("type", kind)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("CENTER")
    if special then
        local name = special == "remove" and "Close" or "Reset"
        ns.SetIcon(tex, name)
        tex:SetSize(16, 16)
        tex:SetVertexColor(unpack(ns.UI.MUTED))
    else
        tex:SetTexture(ICON_PATH .. marker)
        tex:SetSize(22, 22)
    end
    if kind == "raidtarget" then
        b:SetAttribute("unit", "target")
        if special == "remove" then
            b:SetAttribute("action", "clear")
            Tooltip(b, L["Remove marker from target"])
        elseif special == "reset" then
            b:SetAttribute("action", "clear-all")
            Tooltip(b, L["Remove all markers"])
        else
            b:SetAttribute("marker", marker) -- default action "toggle": second click removes it
            Tooltip(b, function() return _G["RAID_TARGET_" .. marker] or "" end)
        end
    else
        if special == "reset" then
            b:SetAttribute("action", "clear") -- no marker = all world markers
            Tooltip(b, L["Clear all world markers"])
        else
            local world = WORLD_FOR_ICON[marker]
            b:SetAttribute("marker", world)
            b:SetAttribute("action1", "set")   -- left: place (ground target)
            b:SetAttribute("action2", "clear") -- right: remove
            b.world = world
            Tooltip(b, function()
                return (_G["RAID_TARGET_" .. marker] or "") .. "\n|cff999999" .. L["Left: place · Right: remove"] .. "|r"
            end)
        end
    end
    return b
end

-- Display ------------------------------------------------------------------------------------------

local function UpdateCount()
    local total, alive = GetNumGroupMembers(), 0
    if demo then total, alive = 5, 5 end
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, demo and 0 or total do
        local unit = (prefix == "party" and i == total) and "player" or (prefix .. i)
        local dead = UnitIsDeadOrGhost(unit)
        local online = UnitIsConnected(unit)
        if not (Bool(dead)) and not (not issecretvalue(online) and not online) then alive = alive + 1 end
    end
    sections.count:SetText(("|cffe9e6dd%d|r/%d"):format(alive, total))
    sections.mode.Text:SetText(IsInRaid() and (RAID or "Raid") or (PARTY or "Party"))
    sections.modeLabel:SetText(IsInRaid() and (RAID or "Raid") or (PARTY or "Party"))
end

local function UpdateUnitMarks()
    local index = UnitExists("target") and GetRaidTargetIndex("target")
    if issecretvalue and issecretvalue(index) then index = nil end
    for _, b in ipairs(unitButtons) do b:SetMarked(b.marker and b.marker == index) end
end

local function UpdateWorldMarks()
    for _, b in ipairs(worldButtons) do
        if b.world then b:SetMarked(Bool(IsRaidMarkerActive(b.world))) end
    end
end

-- Tab visuals (text/underline); the secure click does the actual switching
local function ShowTabVisual(which)
    for key, t in pairs(sections.tabs) do
        local on = key == which
        t.Text:SetTextColor(unpack(on and ns.UI.TITLE or ns.UI.MUTED))
        t.line:SetShown(on)
    end
    if ticker then ticker:Cancel(); ticker = nil end
    if which == "world" then
        UpdateWorldMarks()
        ticker = ns.NewTicker("Timer GroupManager.lua:210", 0.5, function()
            if panel:IsVisible() then UpdateWorldMarks() end
        end)
    else
        UpdateUnitMarks()
    end
end

local function UpdateLeave()
    sections.leaveInstance:SetEnabled(PartyUtil and PartyUtil.CanLeaveInstance and PartyUtil.CanLeaveInstance() or false)
end

local function UpdatePings()
    if not sections.pings then return end
    local value = C_PartyInfo.GetRestrictPings()
    for _, item in ipairs(sections.pingItems) do
        if item.value == value then sections.pings.Text:SetText(item.label) end
    end
end

-- Stack sections by permissions; out of combat only (panel is protected)
local function Layout()
    if not panel then return end
    if InCombatLockdown() then return ns.AfterCombat(Layout) end
    local rights, leader, mark = HasRights(), IsLeader(), CanMark()
    local y = -PAD

    -- Header: dropdown for the leader only, plain text otherwise
    sections.mode:SetShown(leader)
    sections.modeLabel:SetShown(not leader)
    y = y - 26

    local function Place(region, height, gap)
        y = y - (gap or 0)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", PAD, y)
        y = y - height
    end

    sections.leaderLabel:SetShown(rights)
    sections.leaderRow:SetShown(rights)
    if rights then
        Place(sections.leaderLabel, 12, 14)
        Place(sections.leaderRow, 34, 6)
    end

    sections.markLabel:SetShown(mark)
    sections.tabRow:SetShown(mark)
    sections.grids:SetShown(mark)
    if mark then
        Place(sections.markLabel, 12, 14)
        Place(sections.tabRow, 24, 6)
        Place(sections.grids, 2 * CELL + GAP, 8)
    end

    local pings = sections.pings and leader
    if sections.pings then
        sections.pingLabel:SetShown(pings)
        sections.pings:SetShown(pings)
    end
    if pings then
        Place(sections.pingLabel, 12, 14)
        Place(sections.pings, 28, 6)
    end

    Place(sections.leave, 28, 14)
    Place(sections.leaveInstance, 28, 8)
    panel:SetHeight(-y + PAD + 2)

    UpdateCount()
    UpdateLeave()
    UpdatePings()
    UpdateUnitMarks()
end

-- Build -------------------------------------------------------------------------------------------

local function BuildGrid(parent, kind)
    local grid = CreateFrame("Frame", nil, parent, "SecureFrameTemplate")
    grid:SetAllPoints()
    local list = kind == "raidtarget" and unitButtons or worldButtons
    local cells = {}
    for i = 1, 4 do cells[#cells + 1] = MarkerButton(grid, kind, UNIT_ORDER[i]) end
    -- Unit grid: "remove" top right; world markers clear individually via right-click -> gap
    if kind == "raidtarget" then cells[#cells + 1] = MarkerButton(grid, kind, nil, "remove") else cells[#cells + 1] = false end
    for i = 5, 8 do cells[#cells + 1] = MarkerButton(grid, kind, UNIT_ORDER[i]) end
    cells[#cells + 1] = MarkerButton(grid, kind, nil, "reset")
    for index, b in ipairs(cells) do
        if b then
            local col, row = (index - 1) % 5, math.floor((index - 1) / 5)
            b:SetPoint("TOPLEFT", col * (CELL + GAP), -row * (CELL + GAP))
            b.marker = kind == "raidtarget" and b:GetAttribute("marker") or nil
            list[#list + 1] = b
        end
    end
    return grid
end

local function MarkerTab(parent, label, key, x)
    local t = CreateFrame("Button", nil, parent, "SecureHandlerClickTemplate")
    t:SetSize(56, 24)
    t:SetPoint("TOPLEFT", x, 0)
    t.Text = ns.UI.Title(t, 13, "LEFT")
    t.Text:SetPoint("LEFT", 12, 0)
    t.Text:SetText(label)
    t:SetWidth(t.Text:GetUnboundedStringWidth() + 16)
    t.line = ns.UI.Diamond(t, 5) -- rune look: accent diamond marks the active tab
    t.line:SetPoint("LEFT", 2, 0)
    t:SetAttribute("which", key)
    t:SetAttribute("_onclick", [=[
        local unit, world = self:GetFrameRef("unit"), self:GetFrameRef("world")
        local which = self:GetAttribute("which")
        if which == "unit" then unit:Show(); world:Hide() else world:Show(); unit:Hide() end
    ]=])
    ns.HookScript(t, "OnClick", "OnClick GroupManager.lua:324", function()
        ns.db.groupManagerTab = key
        ShowTabVisual(key)
    end)
    return t
end

local function Build()
    root = CreateFrame("Frame", "MeredanUIGroupManager", UIParent, "SecureHandlerStateTemplate")
    root:SetSize(1, 1)
    root:SetPoint("TOPLEFT", ns.Screen, "TOPLEFT", 0, -220)
    root:SetFrameStrata("MEDIUM")
    RegisterStateDriver(root, "visibility", DRIVER)

    panel = CreateFrame("Frame", nil, root, "SecureFrameTemplate")
    panel:SetSize(WIDTH, 300)
    ns.OnLayout(function() -- same distance to the screen edge as the other frames
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", root, "TOPLEFT", ns.Snap(ns.SCREEN_MARGIN) + ns.ThinShellReach(), ns.Snap(9))
    end)
    panel:EnableMouse(true)
    local PANEL_BG = ns.RuneBackground(0.96) -- read at build time (frame material)
    ns.UI.Box(panel, PANEL_BG, true)
    ns.RuneFrame(panel)

    -- Header
    sections.mode = Dropdown(panel, 121, 26, function(self)
        local items = {
            { value = "party", label = PARTY or "Party" },
            { value = "raid", label = RAID or "Raid" },
        }
        ns.UI.OpenList(self, items, IsInRaid() and "raid" or "party", function(value)
            local toRaid = value == "raid"
            if demo or toRaid == IsInRaid() then return end
            if not C_PartyInfo.AllowedToDoPartyConversion(toRaid) then
                return UIErrorsFrame:AddMessage(L["Not possible right now."], 1, 0.1, 0.1)
            end
            if toRaid then C_PartyInfo.ConvertToRaid() else C_PartyInfo.ConvertToParty() end
        end)
    end)
    sections.mode:SetPoint("TOPLEFT", PAD, -PAD)
    sections.modeLabel = ns.UI.Text(panel, 14, "LEFT")
    sections.modeLabel:SetPoint("LEFT", sections.mode, "LEFT", 0, 0)
    sections.count = ns.UI.Text(panel, 13, "RIGHT", ns.UI.MUTED)
    sections.count:SetPoint("RIGHT", panel, "TOPRIGHT", -PAD - 30, -PAD - 13)

    -- Leader
    sections.leaderLabel = SectionLabel(L["Leader"])
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(INNER, 34)
    sections.leaderRow = row
    local icons = {
        IconButton(row, "Check", READY_CHECK or L["Ready check"], Real(function() C_PartyInfo.DoReadyCheck() end)),
        IconButton(row, "RolePoll", ROLE_POLL or L["Role check"], Real(function() InitiateRolePoll() end)),
        IconButton(row, "Countdown", L["Countdown (10 sec.)"], Real(function() C_PartyInfo.DoCountdown(10) end)),
        IconButton(row, "Settings", L["Group settings"], function() ns.ShowSettings("groupframes") end),
    }
    for i, b in ipairs(icons) do b:SetPoint("LEFT", (i - 1) * 46, 0) end

    -- Markers
    sections.markLabel = SectionLabel(L["Markers"])
    local tabRow = CreateFrame("Frame", nil, panel)
    tabRow:SetSize(INNER, 24)
    sections.tabRow = tabRow
    local divider = tabRow:CreateTexture(nil, "BACKGROUND")
    divider:SetColorTexture(0.15, 0.18, 0.17, 1)
    divider:SetHeight(1)
    divider:SetPoint("BOTTOMLEFT", 0, -1)
    divider:SetPoint("BOTTOMRIGHT", 0, -1)
    local grids = CreateFrame("Frame", nil, panel, "SecureFrameTemplate")
    grids:SetSize(5 * CELL + 4 * GAP, 2 * CELL + GAP)
    sections.grids = grids
    local unitGrid, worldGrid = BuildGrid(grids, "raidtarget"), BuildGrid(grids, "worldmarker")
    local unitTab = MarkerTab(tabRow, L["Unit"], "unit", 0)
    local worldTab = MarkerTab(tabRow, L["Ground"], "world", unitTab:GetWidth() + 14)
    for _, t in ipairs({ unitTab, worldTab }) do
        t:SetFrameRef("unit", unitGrid)
        t:SetFrameRef("world", worldGrid)
    end
    sections.tabs = { unit = unitTab, world = worldTab }
    local startTab = ns.db.groupManagerTab == "world" and "world" or "unit"
    unitGrid:SetShown(startTab == "unit")
    worldGrid:SetShown(startTab == "world")
    ShowTabVisual(startTab)

    -- Pings (only when the ping system is enabled)
    if PingsEnabled() and C_PartyInfo.GetRestrictPings and Enum.RestrictPingsTo then
        sections.pingLabel = SectionLabel(L["Restrict pings to"])
        sections.pingItems = {
            { value = Enum.RestrictPingsTo.None, label = NONE or L["Nobody"] },
            { value = Enum.RestrictPingsTo.Lead, label = RAID_MANAGER_RESTRICT_PINGS_TO_LEAD or L["Leader"] },
            { value = Enum.RestrictPingsTo.Assist, label = RAID_MANAGER_RESTRICT_PINGS_TO_ASSIST or L["Assistants"] },
            { value = Enum.RestrictPingsTo.TankHealer, label = RAID_MANAGER_RESTRICT_PINGS_TO_TANKS_HEALERS or L["Tanks & healers"] },
        }
        sections.pings = Dropdown(panel, INNER, 28, function(self)
            ns.UI.OpenList(self, sections.pingItems, C_PartyInfo.GetRestrictPings(), function(value)
                if demo then return end
                C_PartyInfo.SetRestrictPings(value)
                ns.After("Timer GroupManager.lua:422", 0.2, UpdatePings)
            end)
        end)
    end

    -- Leave
    sections.leave = TextButton(panel, PARTY_LEAVE or L["Leave group"], { 1, 0.38, 0.38 }, Real(function()
        C_PartyInfo.LeaveParty()
    end))
    for _, e in ipairs(sections.leave.edges) do e:SetVertexColor(0.29, 0.15, 0.15, 1) end
    sections.leave.SetMarked = function() end
    sections.leaveInstance = TextButton(panel, INSTANCE_PARTY_LEAVE or L["Leave instance group"], nil, function()
        if ConfirmOrLeaveParty then ConfirmOrLeaveParty() else C_PartyInfo.LeaveParty(LE_PARTY_CATEGORY_INSTANCE) end
    end)

    -- Grip and X are secure: open/close and the wider click area on mouseover work in combat too
    grip = CreateFrame("Button", nil, root, "SecureHandlerClickTemplate,SecureHandlerEnterLeaveTemplate")
    grip:SetPoint("TOPLEFT")
    grip:SetSize(STRIP_W, GRIP_H)
    grip:SetFrameLevel(panel:GetFrameLevel() + 5)
    local px = ns.PixelSize()
    local edge = grip:CreateTexture(nil, "BACKGROUND")
    edge:SetColorTexture(0, 0, 0, 1)
    edge:SetPoint("TOPLEFT", ns.Snap(GRIP_X), 0)
    edge:SetSize(ns.Snap(GRIP_W) + 2 * px, GRIP_H)
    local metal = grip:CreateTexture(nil, "ARTWORK")
    metal:SetColorTexture(1, 1, 1, 1)
    metal:SetPoint("TOPLEFT", edge, "TOPLEFT", px, -px)
    metal:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", -px, px)
    local material = ns.Material()
    metal:SetGradient("HORIZONTAL", CreateColor(unpack(material.lit)), CreateColor(unpack(material.dark)))
    -- Mouseover: the bar becomes a button (purely visual, the grip takes the click)
    local knob = CreateFrame("Frame", nil, grip)
    knob:SetSize(KNOB, KNOB)
    knob:SetPoint("LEFT", ns.Snap(KNOB_X), 0)
    ns.UI.Box(knob, { PANEL_BG[1], PANEL_BG[2], PANEL_BG[3], 1 }, true)
    ns.RuneFrame(knob, { small = true })
    ns.UI.Icon(knob, "Friends", 16, ns.UI.ACCENT):SetPoint("CENTER")
    local function ShowKnob(on)
        knob:SetShown(on)
        edge:SetShown(not on)
        metal:SetShown(not on)
    end
    ShowKnob(false)

    local close = CreateFrame("Button", nil, panel, "SecureHandlerClickTemplate")
    close:SetSize(24, 24)
    close:SetPoint("CENTER", panel, "TOPRIGHT", -PAD - 10, -PAD - 13)
    close.icon = ns.UI.Icon(close, "Close", 14)
    close.icon:SetPoint("CENTER")
    ns.HookScript(close, "OnEnter", "OnEnter GroupManager.lua:472", function() close.icon:SetVertexColor(unpack(ns.UI.ACCENT)) end)
    ns.HookScript(close, "OnLeave", "OnLeave GroupManager.lua:473", function() close.icon:SetVertexColor(unpack(ns.UI.TEXT)) end)

    grip:SetFrameRef("panel", panel)
    close:SetFrameRef("panel", panel)
    close:SetFrameRef("grip", grip)
    local narrow = ("self:SetWidth(%d)"):format(STRIP_W)
    grip:SetAttribute("_onenter", ("self:SetWidth(%d)"):format(KNOB_X + KNOB + 4))
    grip:SetAttribute("_onleave", narrow)
    grip:SetAttribute("_onclick", narrow .. [=[
        self:GetFrameRef("panel"):Show()
        self:Hide()
        self:SetAttribute("open", true)
    ]=])
    close:SetAttribute("_onclick", [=[
        local g = self:GetFrameRef("grip")
        self:GetFrameRef("panel"):Hide()
        g:Show()
        g:SetAttribute("open", false)
    ]=])
    ns.HookScript(grip, "OnEnter", "OnEnter GroupManager.lua:492", function(_, motion) if motion then ShowKnob(true) end end)
    ns.HookScript(grip, "OnLeave", "OnLeave GroupManager.lua:493", function() ShowKnob(false) end)
    ns.HookScript(grip, "OnHide", "OnHide GroupManager.lua:494", function() ShowKnob(false) end)
    ns.HookScript(grip, "OnAttributeChanged", "OnAttributeChanged GroupManager.lua:495", function(_, name, value)
        if name == "open" then ns.db.groupManagerOpen = value and true or false end
    end)

    local open = ns.db.groupManagerOpen ~= false
    panel:SetShown(open)
    grip:SetShown(not open)
end

-- Preview: in a real group the bar is there anyway
function ns.GroupManagerTestStart()
    if not root or IsInGroup() or InCombatLockdown() then return end
    demo = true
    RegisterStateDriver(root, "visibility", "show")
    Layout()
end
function ns.GroupManagerTestStop()
    if not demo then return end
    demo = nil
    ns.AfterCombat(function()
        if demo then return end -- started again meanwhile
        RegisterStateDriver(root, "visibility", DRIVER)
        Layout()
    end)
end

-- Hide Blizzard's manager (like HideBlizzardRaid in GroupFrames.lua)
local hidden
local function HideBlizzard()
    local manager = _G["CompactRaidFrameManager"]
    if not manager then return end
    if InCombatLockdown() then return ns.AfterCombat(HideBlizzard) end
    hidden = hidden or CreateFrame("Frame")
    hidden:Hide()
    manager:UnregisterAllEvents()
    manager:SetParent(hidden)
    manager:Hide()
end

ns:On("PLAYER_LOGIN", "GroupManager.lua:534", function()
    if not Enabled() then return end
    ns.AfterCombat(function()
        Build()
        HideBlizzard()
        Layout()
    end)
end)

local function OnRoster()
    if not panel then return end
    Layout() -- defers itself until after combat
    if not InCombatLockdown() then return end
    UpdateCount()
    UpdateLeave()
end
for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD" }) do
    ns:On(event, "GroupManager.lua:551", OnRoster)
end
ns:On("RAID_TARGET_UPDATE", "GroupManager.lua:553", function() if panel then UpdateUnitMarks() end end)
ns:On("PLAYER_TARGET_CHANGED", "GroupManager.lua:554", function() if panel then UpdateUnitMarks() end end)
ns:On("UNIT_FLAGS", "GroupManager.lua:555", function() if panel and panel:IsVisible() then UpdateCount() end end)
ns:On("PLAYER_FLAGS_CHANGED", "GroupManager.lua:556", function() if panel and panel:IsVisible() then UpdateCount() end end)
