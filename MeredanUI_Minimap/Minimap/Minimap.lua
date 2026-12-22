-- Minimap in MeredanUI style: square, 1 px border, zone name on top (PvP color), clock at the
-- bottom (click: calendar), coordinates bottom left. Blizzard's buttons keep working but look
-- flat (own icons). Blizzard's border, compass and zoom buttons are removed; zoom via mouse wheel.
--   +------------------------------+
--   | [Tracking]   Zone      [M+12]|
--   |                     [Addons] |
--   | [Mail][Orders]               |
--   | 37.4, 86.3   21:42 [Landing] |
--   +------------------------------+
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Minimap") -- module MeredanUI_Minimap
local L = ns.L

-- Edge length in UI units, own setting independent of the UI size (#43): someone on a small UI
-- size can still have a big map. Read at build time (switch needs a reload).
local SIZES = { small = 180, medium = 220, large = 270 } -- large at UI size small = medium map at UI size large
local function Width() return SIZES[ns.db and ns.db.minimapSize] or SIZES.medium end
local MASK = "Interface\\Buttons\\WHITE8X8" -- square

local holder
local CreateDifficulty, CreateCoordinates, SetupMouseover, FollowCoordinates -- defined below
local hidden = CreateFrame("Frame") -- parking spot for Blizzard parts that must not come back
hidden:Hide()

-- Pin a Blizzard element to a fixed spot in our minimap. Blizzard re-anchors some elements on
-- Edit Mode changes; restored without a SetPoint hook (ns.KeepPlaced).
local placed = {}
local function Place(frame, point, x, y, scale)
    if not frame then return end
    frame:SetParent(holder)
    if scale then frame:SetScale(scale) end
    frame:SetFrameLevel(Minimap:GetFrameLevel() + 5)
    frame:ClearAllPoints()
    frame:SetPoint(point, holder, point, x, y)
    if placed[frame] then -- placed again (new position): the keeper reads the current values
        placed[frame].point, placed[frame].x, placed[frame].y = point, x, y
        frame:SetParent(placed[frame].parent)
        return
    end
    local spot = { point = point, x = x, y = y, parent = holder }
    placed[frame] = spot
    ns.KeepPlaced(function()
        return frame:GetParent() == spot.parent and ns.IsAnchored(frame, spot.point, holder, spot.point, spot.x, spot.y)
    end, function()
        frame:SetParent(spot.parent)
        frame:ClearAllPoints()
        frame:SetPoint(spot.point, holder, spot.point, spot.x, spot.y)
    end)
end

local function Hide(frame)
    if frame then frame:SetParent(hidden) end
end

-- Blizzard's addon compartment ("AddOns" menu): our addon bar already shows all of its entries,
-- so the menu only stays while that bar is turned off (BUG-007)
function ns.UpdateAddonCompartment()
    local spot = AddonCompartmentFrame and placed[AddonCompartmentFrame]
    if not spot then return end
    spot.parent = ns.VisibilityMode(ns.db.addonBar) == "hidden" and holder or hidden
    AddonCompartmentFrame:SetParent(spot.parent)
end

-- Set size and square mask (on setup and when Blizzard's HybridMinimap loads)
function ns.LayoutMinimap()
    if not holder then return end
    local width = ns.Snap(Width())
    holder:SetSize(width, width)
    Minimap:SetSize(width, width)
    Minimap:ClearAllPoints()
    Minimap:SetPoint("CENTER")
    Minimap:SetMaskTexture(MASK)
    if HybridMinimap then HybridMinimap.CircleMask:SetTexture(MASK) end
    -- Quest/area blobs draw a ring at the round map edge, which shows up as a stray gray arc
    -- on the square map. Disable the ring; the area fill stays.
    for _, kind in ipairs({ "Quest", "Task", "Arch" }) do
        local scalar, alpha = Minimap["Set" .. kind .. "BlobRingScalar"], Minimap["Set" .. kind .. "BlobRingAlpha"]
        if scalar then scalar(Minimap, 0) end
        if alpha then alpha(Minimap, 0) end
    end
    -- The mask only applies on redraw: nudging the zoom forces one - now and again in the next
    -- frames, because WoW sometimes applies the mask only then.
    local function Redraw()
        local zoom = Minimap:GetZoom()
        Minimap:SetZoom(zoom > 0 and zoom - 1 or zoom + 1)
        Minimap:SetZoom(zoom)
    end
    Redraw()
    ns.After("Timer Minimap.lua:90", 0, Redraw)
    ns.After("Timer Minimap.lua:91", 0.2, Redraw)
end

local ICON_SIZE = 16

-- Keep a Blizzard button (click, menu, tooltip) but show it flat: Blizzard's art goes alpha 0
-- (clicks still work) and our icon sits on top via ns.CreateButtonOverlay, which does not
-- inherit that alpha and shows/hides with the button.
-- hoverFrame: the part that receives the mouse (default: frame itself).
local function Skin(frame, iconName, hoverFrame)
    if not frame or frame.muiIcon then return end
    local UI = ns.UI
    frame:SetAlpha(0)
    local overlay = ns.CreateButtonOverlay(frame)
    overlay:SetSize(ICON_SIZE, ICON_SIZE)
    overlay:SetPoint("CENTER", frame, "CENTER")
    local icon = UI.Icon(overlay, iconName, ICON_SIZE)
    icon:SetPoint("CENTER")
    frame.muiIcon = icon
    frame.muiOverlay = overlay
    hoverFrame = hoverFrame or frame
    ns.HookScript(hoverFrame, "OnEnter", "OnEnter Minimap.lua:112", function() icon:SetVertexColor(unpack(UI.ACCENT)) end)
    ns.HookScript(hoverFrame, "OnLeave", "OnLeave Minimap.lua:113", function() icon:SetVertexColor(unpack(UI.TEXT)) end)
end

-- Difficulty top right as a short tag: N, H, M, M+12, LFR, or the tier for scenarios/delves.
-- Empty in the open world. Tooltip: full name.
local DIFFICULTY_COLORS = {
    normal = { 0.85, 0.85, 0.85 },
    heroic = { 0.35, 0.65, 1 },
    mythic = { 0.75, 0.45, 1 },
    challenge = { 1, 0.6, 0.2 },
    lfr = { 0.45, 0.85, 0.45 },
    scenario = { 0.95, 0.82, 0.4 },
}
local difficulty
local demoActive = false

local function DifficultyLabel()
    local _, instanceType, difficultyID, difficultyName = GetInstanceInfo()
    if instanceType == "none" or not difficultyID or difficultyID == 0 then return end
    local _, _, isHeroic, isChallengeMode, displayHeroic, displayMythic, _, isLFR = GetDifficultyInfo(difficultyID)
    if isChallengeMode then
        local level = C_ChallengeMode and C_ChallengeMode.GetActiveKeystoneInfo()
        return (level and level > 0) and ("M+" .. level) or "M+", "challenge", difficultyName
    elseif isLFR then
        return "LFR", "lfr", difficultyName
    elseif displayMythic then
        return "M", "mythic", difficultyName
    elseif isHeroic or displayHeroic then
        return "H", "heroic", difficultyName
    elseif instanceType == "scenario" then
        local tier = difficultyName and difficultyName:match("%d+")
        return tier or "S", "scenario", difficultyName
    end
    return "N", "normal", difficultyName
end

local function UpdateDifficulty()
    if not difficulty then return end
    local label, kind, name
    if demoActive then
        label, kind, name = "M+12", "challenge", L["Mythic Keystone"]
    else
        label, kind, name = DifficultyLabel()
    end
    difficulty.name = name
    difficulty:SetShown(label ~= nil)
    if not label then return end
    difficulty.text:SetText(label)
    difficulty.text:SetTextColor(unpack(DIFFICULTY_COLORS[kind]))
    difficulty:SetSize(difficulty.text:GetStringWidth() + 6, ICON_SIZE)
end

function CreateDifficulty()
    difficulty = CreateFrame("Frame", nil, holder)
    difficulty:SetFrameLevel(Minimap:GetFrameLevel() + 5)
    difficulty:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -ns.Snap(4), -ns.Snap(4))
    difficulty.text = ns.CreateText(difficulty, 12, "RIGHT", "OUTLINE")
    difficulty.text:SetPoint("RIGHT")
    difficulty:EnableMouse(true)
    ns.SetScript(difficulty, "OnEnter", "OnEnter Minimap.lua:172", function(self)
        if not self.name then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(self.name, 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(difficulty, "OnLeave", "OnLeave Minimap.lua:178", function() GameTooltip:Hide() end)
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DIFFICULTY_CHANGED", "ZONE_CHANGED_NEW_AREA", "CHALLENGE_MODE_START" }) do
        ns:On(event, "Minimap.lua:180", UpdateDifficulty)
    end
    UpdateDifficulty()
end

-- Coordinates bottom left; hidden in instances (no position).
local coords

local lastX, lastY
local function UpdateCoordinates()
    if not coords then return end
    -- faded out (mouseover mode) or minimap hidden: nothing to update
    -- (FontStrings have no GetEffectiveAlpha: ask the minimap frame they sit on)
    if not demoActive and ((not coords:IsVisible() and coords:IsShown()) or Minimap:GetEffectiveAlpha() == 0) then return end
    if demoActive then
        lastX = nil
        coords:SetText("45.2, 61.8")
        coords:Show()
        return
    end
    local mapID = C_Map.GetBestMapForUnit("player")
    local position = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    local x, y
    if position then x, y = position:GetXY() end
    if not (ns.Readable(x) and ns.Readable(y)) or (x == 0 and y == 0) then
        coords:Hide()
        return
    end
    x, y = math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
    if x ~= lastX or y ~= lastY or not coords:IsShown() then
        lastX, lastY = x, y
        coords:SetFormattedText("%.1f, %.1f", x / 10, y / 10)
    end
    coords:Show()
end

function CreateCoordinates()
    coords = ns.CreateText(holder, 10, "LEFT", "OUTLINE")
    coords:SetParent(Minimap)
    coords:SetDrawLayer("OVERLAY", 7)
    coords:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", ns.Snap(5), ns.Snap(5))
    coords:SetTextColor(0.85, 0.85, 0.85)
    ns.NewTicker("Timer Minimap.lua:222", 0.2, UpdateCoordinates)
end

-- Demo (preview): all elements visible - mail, crafting orders (Retail only), difficulty
-- (M+12), coordinates, expansion landing page.
local landingWasShown

local function SetDemo(on)
    demoActive = on
    local indicators = MinimapCluster.IndicatorFrame
    if indicators then
        -- Forever has no crafting orders (no CraftingOrderFrame) - check each part separately
        local mail, orders = indicators.MailFrame, indicators.CraftingOrderFrame
        if on then
            if mail then mail:Show() end
            if orders then orders:Show() end
        else
            if mail then mail:SetShown(HasNewMail()) end
            if orders then
                local counts = orders.countInfos
                orders:SetShown(counts ~= nil and #counts > 0)
            end
        end
        if indicators.Layout then indicators:Layout() end
    end
    local landing = ExpansionLandingPageMinimapButton
    if landing then
        if on then
            landingWasShown = landing:IsShown()
            if landing.title then landing:Show() end -- without a title Blizzard's tooltip would error
        elseif landingWasShown == false then
            landing:Hide()
        end
    end
    UpdateDifficulty()
    UpdateCoordinates()
end

ns.MinimapDemo = {
    Start = function() SetDemo(true) end,
    Stop = function() SetDemo(false) end,
    IsActive = function() return demoActive end,
}

local function UpdateZone(zoneText)
    zoneText:SetText(GetMinimapZoneText())
    local pvpType = C_PvP.GetZonePVPInfo()
    if pvpType == "sanctuary" then
        zoneText:SetTextColor(0.41, 0.8, 0.94)
    elseif pvpType == "arena" or pvpType == "hostile" then
        zoneText:SetTextColor(1, 0.1, 0.1)
    elseif pvpType == "friendly" then
        zoneText:SetTextColor(0.1, 1, 0.1)
    elseif pvpType == "contested" then
        zoneText:SetTextColor(1, 0.7, 0)
    else
        zoneText:SetTextColor(1, 0.82, 0)
    end
end

local function CreateClock()
    local clock = CreateFrame("Button", nil, holder)
    clock:SetFrameLevel(Minimap:GetFrameLevel() + 5)
    clock:SetPoint("BOTTOM", holder, "BOTTOM", 0, ns.Snap(3))
    local text = ns.CreateText(clock, 12, "CENTER")
    ns.SetFont(text, 12, "OUTLINE")
    text:SetPoint("CENTER")
    local function Update()
        text:SetText(ns.ClockText())
        clock:SetSize(text:GetStringWidth() + 8, text:GetStringHeight() + 4)
    end
    Update()
    ns.NewTicker("Timer Minimap.lua:294", 1, Update)
    clock:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ns.SetScript(clock, "OnClick", "OnClick Minimap.lua:296", function(_, button)
        if button == "RightButton" then ToggleTimeManager() else ToggleCalendar() end
    end)
    ns.SetScript(clock, "OnEnter", "OnEnter Minimap.lua:clock", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Time"], 1, 1, 1)
        GameTooltip:AddLine(L["Click: calendar"], 0.6, 0.6, 0.6)
        GameTooltip:AddLine(L["Right-click: clock and alarm"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    ns.SetScript(clock, "OnLeave", "OnLeave Minimap.lua:clock", function() GameTooltip:Hide() end)
    return clock
end

-- Day/night (Forever's diel cycle) as a large flat sun/moon next to the clock; replaces Blizzard's
-- indicator on the hidden minimap container (it peeked out behind our map and stayed in RP mode).
local MOON_COLOR = { 0.72, 0.8, 0.96 }
-- icon name and tint for day or night (also used by the large RP-mode icon, Chat/RPMode.lua)
function ns.DayNightLook(isDay)
    if isDay then return "Day", ns.UI.TAG end
    return "Night", MOON_COLOR
end
local function CreateDayNight(clock)
    if not (C_DateAndTime and C_DateAndTime.IsDayTime) then return end
    local frame = CreateFrame("Frame", nil, holder)
    frame:SetFrameLevel(clock:GetFrameLevel())
    frame:SetSize(ns.Snap(22), ns.Snap(22))
    -- right of the clock: the left side holds the coordinates; raised 2 px so the bottom clears the frame
    frame:SetPoint("LEFT", clock, "RIGHT", 0, ns.Snap(2))
    local icon = frame:CreateTexture(nil, "OVERLAY")
    icon:SetAllPoints()
    local function Update(isDay)
        if isDay == nil then isDay = C_DateAndTime.IsDayTime() end
        local name, color = ns.DayNightLook(isDay)
        ns.SetIcon(icon, name)
        icon:SetVertexColor(unpack(color))
        frame.isDay = isDay
    end
    Update()
    ns:On("DIEL_CYCLE_CHANGED", "Minimap.lua:335", function(_, isDay) Update(isDay) end)
    ns.SetScript(frame, "OnEnter", "OnEnter Minimap.lua:336", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.isDay and L["Day"] or L["Night"])
        GameTooltip:Show()
    end)
    ns.SetScript(frame, "OnLeave", "OnLeave Minimap.lua:341", GameTooltip_Hide)
    return frame
end

-- "Texts"/"Icons" settings: in "mouseover" mode only visible while the mouse is over the
-- minimap. Mail, crafting orders and difficulty always stay visible (notifications).
local mouseoverTexts, mouseoverIcons = {}, {}

local function coordsText() return coords end

-- Mail icon (IDEA-008, #189): flush left with the coordinates. Bottom left in the corner; while
-- the coordinates show it sits above them. It glides between the two (no jump).
-- Blizzard lays the icons out inside its IndicatorFrame, so we move that frame by the difference
-- between where the mail icon is and where it should be.
local GLIDE = 0.15 -- seconds for the whole way
function FollowCoordinates(indicators)
    local mail = indicators and indicators.MailFrame
    if not (mail and mail.muiOverlay and coords) then return end
    local driver = CreateFrame("Frame", nil, holder)
    local offset -- current height above the corner (glides towards the target)
    ns.SetOnUpdate(driver, "OnUpdate Minimap.lua:361", function(_, elapsed)
        local overlay = mail.muiOverlay
        local spot = placed[indicators]
        if not (spot and overlay:IsVisible()) then return end
        local left, bottom = overlay:GetLeft(), overlay:GetBottom()
        local holderLeft, holderBottom = holder:GetLeft(), holder:GetBottom()
        if not (left and bottom and holderLeft and holderBottom) then return end
        local edge = ns.Snap(5) -- the coordinates' inset
        local up = coords:IsShown() and coords:GetAlpha() > 0.5
        local target = up and ns.Snap(5 + coords:GetStringHeight() + 3) or 0
        offset = offset or target
        local step = ns.Snap(5 + 10 + 3) * elapsed / GLIDE
        if offset < target then offset = math.min(target, offset + step) else offset = math.max(target, offset - step) end
        local dx = holderLeft + edge - left
        local dy = holderBottom + edge + offset - bottom
        if math.abs(dx) < 0.1 and math.abs(dy) < 0.1 then return end
        Place(indicators, "BOTTOMLEFT", spot.x + dx, spot.y + dy)
    end)
end

SetupMouseover = function(texts, icons)
    for _, region in ipairs(texts) do if region then mouseoverTexts[#mouseoverTexts + 1] = region end end
    for _, region in ipairs(icons) do if region then mouseoverIcons[#mouseoverIcons + 1] = region end end
    -- Mouse over: texts and icons fade in and out (FADE seconds) instead of popping up. The
    -- fade runs only while it changes; every 2 s the alpha is set anyway in case Blizzard reset it.
    local FADE = 0.2
    local alpha, target, ticks = nil, 1, 0
    local fader = CreateFrame("Frame", nil, holder)
    local function Apply()
        for _, region in ipairs(mouseoverTexts) do region:SetAlpha(alpha) end
        for _, region in ipairs(mouseoverIcons) do region:SetAlpha(alpha) end
    end
    local function Fade(_, elapsed)
        local step = elapsed / FADE
        alpha = alpha < target and math.min(target, alpha + step) or math.max(target, alpha - step)
        Apply()
        if alpha == target then ns.SetOnUpdate(fader, "OnUpdate Minimap.lua:397", nil) end
    end
    ns.NewTicker("Timer Minimap.lua:399", 0.1, function()
        local show = holder:IsMouseOver() or ns.db.minimapExtras ~= "mouseover" -- texts and icons share one setting
        local want = show and 1 or 0
        ticks = ticks + 1
        if alpha == nil then alpha = want; target = want; Apply() return end -- first time: no fade
        if want ~= target then
            target = want
            ns.SetOnUpdate(fader, "OnUpdate Minimap.lua:406", Fade)
        elseif ticks >= 20 and alpha == target then
            ticks = 0
            Apply()
        end
    end)
end

local function Setup()
    if not Minimap then return end
    if not ns.HEALTH_COLOR then ns.ApplySettings() end -- in case oUF loads after us
    -- Remove leftovers of the former shape options from saved settings
    ns.db.minimapShape, ns.db.minimapTopAligned = nil, nil
    holder = CreateFrame("Frame", "MeredanUIMinimap", UIParent)
    holder:SetFrameStrata("LOW")
    -- The border lives on a separate frame above the map.
    local background = holder:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(unpack(ns.STYLE.panelColor))
    local border = CreateFrame("Frame", nil, UIParent)
    border:SetAllPoints(holder)
    border:SetFrameStrata("LOW")
    border:SetFrameLevel(holder:GetFrameLevel() + 20)
    -- deep shell around the map (no translucent rim)
    ns.AddDeepShell(holder, ns.Snap(2), { parent = border, shadow = 12, shadowParent = holder })

    -- Blizzard's (now empty) cluster takes the mouse at the same strata/level as our holder. Once it
    -- is hidden and shown again (Immersion's "Hide interface") it sorts above our map and swallows
    -- clicks and blip tooltips until /reload.
    if MinimapCluster then
        ns.AfterCombat(function()
            MinimapCluster:EnableMouse(false)
            if MinimapCluster.MinimapContainer then MinimapCluster.MinimapContainer:EnableMouse(false) end
        end)
    end
    Minimap:SetParent(holder)
    Minimap:ClearAllPoints()
    Minimap:SetPoint("CENTER")
    Minimap:SetScale(1)
    ns.LayoutMinimap()

    -- Remove Blizzard decoration
    Hide(MinimapCluster.BorderTop)
    Hide(MinimapCluster.ZoneTextButton)
    Hide(MinimapCompassTexture)
    -- Round static image Blizzard shows instead of the map inside a player house - does not fit
    -- the square map; our flat background shows there instead.
    ---@diagnostic disable-next-line: undefined-field
    Hide(MinimapBackdrop and MinimapBackdrop.StaticOverlayTexture)
    ---@diagnostic disable-next-line: undefined-field
    Hide(Minimap.ZoomIn)
    ---@diagnostic disable-next-line: undefined-field
    Hide(Minimap.ZoomOut)
    Hide(GameTimeFrame)
    Hide(MinimapCluster.DielFrame) -- Forever's day/night; ours sits next to the clock (CreateDayNight)
    Hide(TimeManagerClockButton) -- if already loaded; otherwise see ADDON_LOADED below
    -- Blizzard's coordinates below the map (since 12.1.5): replaced by ours inside the map
    Hide(MinimapCluster.MinimapContainer and MinimapCluster.MinimapContainer.PlayerCoords)

    -- Blizzard elements into the corners, shown flat
    local inset = ns.Snap(4)
    local tracking = MinimapCluster.Tracking
    Place(tracking, "TOPLEFT", inset, -inset)
    Skin(tracking, "Tracking", tracking and tracking.Button)
    Hide(MinimapCluster.InstanceDifficulty) -- replaced by our own display (CreateDifficulty)
    Place(AddonCompartmentFrame, "TOPRIGHT", -inset, -ns.Snap(24))
    Skin(AddonCompartmentFrame, "Addons")
    ns.UpdateAddonCompartment()
    local indicators = MinimapCluster.IndicatorFrame
    Place(indicators, "BOTTOMLEFT", inset, ns.Snap(20)) -- above the coordinates
    Skin(indicators and indicators.MailFrame, "Mail")
    Skin(indicators and indicators.CraftingOrderFrame, "Crafting")
    local landing = ExpansionLandingPageMinimapButton
    if landing then
        Place(landing, "BOTTOMRIGHT", -inset, inset)
        -- Blizzard resizes it per season art: keep it at icon size
        local function KeepSize()
            if landing.muiSizing then return end
            landing.muiSizing = true
            landing:SetSize(ICON_SIZE + 4, ICON_SIZE + 4)
            landing.muiSizing = false
        end
        ns.Hook("Hook Minimap.lua:488", landing, "SetSize", KeepSize)
        KeepSize()
        Skin(landing, "Landing")
    end
    CreateDifficulty()
    CreateCoordinates()
    FollowCoordinates(MinimapCluster.IndicatorFrame) -- needs the coordinates

    -- Zone name on top, clock at the bottom
    local zoneText = ns.CreateText(holder, 12, "CENTER")
    ns.SetFont(zoneText, 12, "OUTLINE")
    zoneText:SetParent(Minimap)
    zoneText:SetDrawLayer("OVERLAY", 7)
    zoneText:SetPoint("TOP", holder, "TOP", 0, -ns.Snap(6))
    zoneText:SetWidth(ns.Snap(Width() - 70))
    UpdateZone(zoneText)
    for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
        ns:On(event, "Minimap.lua:505", function() UpdateZone(zoneText) end)
    end
    -- No "who pinged": MINIMAP_PING is restricted for addons in Midnight (HasRestrictions,
    -- protected data) - registering it throws an error.
    local clock = CreateClock()
    local dayNight = CreateDayNight(clock)
    SetupMouseover({ zoneText, clock, coordsText(), dayNight }, {
        tracking and tracking.muiOverlay, AddonCompartmentFrame and AddonCompartmentFrame.muiOverlay,
        landing and landing.muiOverlay,
    })

    -- Fixed spot top right, 25 px from the edge
    ns.OnLayout(function()
        local reach = ns.MinimapFrameReach() -- frame edge on the margin (top: below a top info bar)
        ns.PlaceFromCenter(holder, "TOPRIGHT", ns.HalfWidth() - ns.Snap(ns.SCREEN_MARGIN) - reach,
            UIParent:GetHeight() / 2 - ns.TopMargin() - reach)
    end)
    ns.layoutFrames.minimap = holder
end

-- Immersion's "Hide interface" + "Hide minimap" fade UIParent, but the player arrow and blips ignore
-- alpha and stayed on screen. Like RP mode: our holder is really hidden while Immersion hides the UI
-- (ImmersionFrame.ignoredFadeFrames is set exactly then).
local function SetupImmersion()
    local frame = _G["ImmersionFrame"]
    if not (holder and frame and frame.FadeIn and frame.FadeOut) then return end
    local hiddenByImmersion
    function ns.MinimapHiddenByImmersion() return hiddenByImmersion or false end -- RP mode restores it then
    ns.Hook("Hook Minimap.lua:533", frame, "FadeIn", function(self)
        local cfg = _G["ImmersionSetup"]
        if self.ignoredFadeFrames and cfg and cfg.hideminimap and holder:IsShown() then
            hiddenByImmersion = true
            holder:Hide()
        end
    end)
    ns.Hook("Hook Minimap.lua:540", frame, "FadeOut", function()
        if not hiddenByImmersion then return end
        hiddenByImmersion = nil
        if not (ns.RPModeActive and ns.RPModeActive()) then holder:Show() end -- RP mode keeps it hidden
    end)
end

ns:On("PLAYER_LOGIN", "Minimap.lua:547", function()
    Setup()
    SetupImmersion()
end)

-- Blizzard's mail icon only listens to UPDATE_PENDING_MAIL, which doesn't always follow emptying the
-- mailbox, and HasNewMail() stays true while read letters remain. After closing the mailbox we
-- check the inbox itself: no unread letter left (and none beyond the loaded 50) hides the icon.
local function HasUnreadInbox()
    local loaded, total = GetInboxNumItems()
    loaded, total = loaded or 0, total or 0
    if total > loaded then return true end
    for i = 1, loaded do
        local wasRead = select(9, GetInboxHeaderInfo(i))
        if not wasRead then return true end
    end
    return false
end

-- The server often sends a late UPDATE_PENDING_MAIL (after closing, or on the next zone change)
-- with HasNewMail() still true, and Blizzard shows the icon again. GetLatestThreeSenders() is just
-- as stale: it still lists the senders of the letters that were just read. So we keep the icon
-- hidden after the inbox was seen without unread letters, until the sender list differs from the
-- one at that moment (= real new mail).
local inboxCleared = false
local clearedSenders = ""

local function SenderKey()
    if not GetLatestThreeSenders then return "" end
    return table.concat({ GetLatestThreeSenders() }, "\031")
end

local function HideStaleMailIcon()
    if not inboxCleared or demoActive then return end
    local key = SenderKey()
    if key ~= "" and key ~= clearedSenders then
        inboxCleared = false
        return
    end
    local indicators = MinimapCluster and MinimapCluster.IndicatorFrame
    local mail = indicators and indicators.MailFrame
    if not mail or not mail:IsShown() then return end
    mail:Hide()
    if indicators.Layout then indicators:Layout() end
end

local function CheckInboxSeen()
    if HasUnreadInbox() then
        inboxCleared = false
    else
        inboxCleared = true
        clearedSenders = SenderKey()
        HideStaleMailIcon()
    end
end

local mailboxOpen = false
ns:On("MAIL_SHOW", "Minimap.lua:604", function() mailboxOpen = true end)

-- While the mailbox is open: hide the icon as soon as the last unread letter is read or emptied
ns:On("MAIL_INBOX_UPDATE", "Minimap.lua:607", function()
    if mailboxOpen then CheckInboxSeen() end
end)

ns:On("MAIL_CLOSED", "Minimap.lua:611", function()
    -- MAIL_CLOSED can fire twice; only the first one still sees the inbox
    if not mailboxOpen then return end
    mailboxOpen = false
    CheckInboxSeen()
    ns.After("Timer Minimap.lua:616", 0.5, HideStaleMailIcon)
    ns.After("Timer Minimap.lua:617", 3, HideStaleMailIcon)
end)

-- Run after Blizzard's own handler has shown the icon.
for _, event in ipairs({ "UPDATE_PENDING_MAIL", "PLAYER_ENTERING_WORLD" }) do
    ns:On(event, "Minimap.lua:622", function() ns.After("Timer Minimap.lua:622", 0.2, HideStaleMailIcon) end)
end

-- Load-on-demand Blizzard parts: our clock replaces Blizzard's; HybridMinimap (e.g. in some
-- instances) gets the same mask.
ns:On("ADDON_LOADED", "Minimap.lua:627", function(_, name)
    if name == "Blizzard_TimeManager" then
        Hide(TimeManagerClockButton)
    elseif name == "Blizzard_HybridMinimap" then
        ns.LayoutMinimap()
    end
end)

