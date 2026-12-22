-- AFK "cinema" screen: while AFK, black letterbox bars slide in, the UI fades out and the camera
-- slowly circles the character like a cutscene. Ends on movement (AFK ends), click or combat.
-- Settings > Appearance.
--
--   +----------------------------------------------------------+
--   |          GOLDSHIRE - ELWYNN FOREST           2 whispers  |  <- top bar
--   +----------------------------------------------------------+
--   |                 (game world, camera circles)             |
--   +----------------------------------------------------------+
--   | MEREDANUI          Meredan                        21:42  |  <- bottom bar
--   |                    Level 80 - Blackrock     AFK for 4:12 |
--   +----------------------------------------------------------+
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Extras") -- module MeredanUI_Extras
local L = ns.L

local BAR_RATIO = 0.13     -- height of one bar as a fraction of screen height
local SLIDE_IN, SLIDE_OUT = 1.2, 0.4
local CAMERA_SPEED = 0.02  -- slow, like a camera pan
local MARGIN = 48

local screen, topBar, bottomBar
local clock, since, zone, whisperText, nameText, infoText
local active, startTime, whispers = false, 0, 0
local progress, target = 0, 0 -- 0 = hidden, 1 = fully shown
local ticker

local function Text(parent, size, justify, color, display)
    local text = parent:CreateFontString(nil, "OVERLAY")
    if display then
        text:SetFont(ns.DISPLAY_FONT, size, "")
    else
        ns.SetFont(text, size, "")
    end
    text:SetJustifyH(justify)
    text:SetTextColor(unpack(color or ns.UI.TEXT))
    text:SetShadowOffset(1, -1)
    text:SetShadowColor(0, 0, 0, 1)
    return text
end

local function Bar(edge)
    local bar = CreateFrame("Frame", nil, screen)
    local fill = bar:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0, 0, 0, 1)
    -- lit edge in the frame material on the inner edge, fading out to both ends (like B15)
    local m = ns.Material()
    local r, g, b = m.lit[1], m.lit[2], m.lit[3]
    for i = 1, 2 do
        local line = bar:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 1, 1, 1)
        line:SetHeight(ns.PixelSize())
        local v = edge == "TOP" and "BOTTOM" or "TOP" -- inner edge of the bar
        local outer, inner = v .. (i == 1 and "LEFT" or "RIGHT"), v .. (i == 1 and "RIGHT" or "LEFT")
        line:SetPoint(outer, bar, outer)
        line:SetPoint(inner, bar, v) -- each half ends in the middle
        local faded, full = CreateColor(r, g, b, 0), CreateColor(r, g, b, 0.9)
        if i == 1 then line:SetGradient("HORIZONTAL", faded, full) else line:SetGradient("HORIZONTAL", full, faded) end
    end
    return bar
end

local function FormatSince(seconds)
    seconds = math.floor(seconds)
    if seconds >= 3600 then
        return ("%d:%02d:%02d"):format(seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    end
    return ("%d:%02d"):format(seconds / 60, seconds % 60)
end

local function UpdateTexts()
    clock:SetText(ns.ClockText())
    since:SetText(L["AFK for %s"]:format(FormatSince(GetTime() - startTime)))
    if whispers > 0 then
        whisperText:SetText(whispers == 1 and L["1 whisper"] or L["%d whispers"]:format(whispers))
        whisperText:Show()
    else
        whisperText:Hide()
    end
end

-- bars slide in/out while the UI fades the opposite way
local minimapHidden -- we hid the minimap for the screen (IDEA-010)
local function Layout()
    local height = screen:GetHeight() * BAR_RATIO
    topBar:SetHeight(height)
    bottomBar:SetHeight(height)
    local eased = 1 - (1 - progress) ^ 3 -- ease out
    topBar:ClearAllPoints()
    topBar:SetPoint("BOTTOMLEFT", screen, "TOPLEFT", 0, -height * eased)
    topBar:SetPoint("BOTTOMRIGHT", screen, "TOPRIGHT", 0, -height * eased)
    bottomBar:ClearAllPoints()
    bottomBar:SetPoint("TOPLEFT", screen, "BOTTOMLEFT", 0, height * eased)
    bottomBar:SetPoint("TOPRIGHT", screen, "BOTTOMRIGHT", 0, height * eased)
    UIParent:SetAlpha((ns.RPModeAlpha and ns.RPModeAlpha() or 1) * (1 - progress)) -- respect RP mode alpha
    -- The minimap draws its player arrow, blips and quest areas itself and ignores the UI's alpha
    -- (IDEA-010): hide it while the screen is mostly in, show it again on the way out
    if Minimap then
        local hide = progress > 0.5
        if hide and Minimap:IsShown() then
            Minimap:Hide()
            minimapHidden = true
        elseif not hide and minimapHidden then
            Minimap:Show()
            minimapHidden = nil
        end
    end
end

local function OnUpdate(_, elapsed)
    local speed = target > progress and 1 / SLIDE_IN or 1 / SLIDE_OUT
    if target > progress then
        progress = math.min(target, progress + elapsed * speed)
    else
        progress = math.max(target, progress - elapsed * speed)
    end
    Layout()
    if progress == target then
        ns.SetOnUpdate(screen, "OnUpdate AFK.lua:121", nil)
        if progress == 0 then screen:Hide() end
    end
end

local function Create()
    -- parented to WorldFrame since UIParent gets faded out; scaled like the UI
    screen = CreateFrame("Frame", "MeredanUIAFKScreen", WorldFrame)
    screen:SetFrameStrata("FULLSCREEN")
    screen:SetScale(UIParent:GetScale())
    screen:SetAllPoints(UIParent)
    screen:EnableMouse(true)
    screen:Hide()

    topBar, bottomBar = Bar("TOP"), Bar("BOTTOM")

    -- top: zone centered, whispers right
    zone = Text(topBar, 16, "CENTER", ns.UI.MUTED, true)
    zone:SetPoint("CENTER", 0, 0)
    whisperText = Text(topBar, 14, "RIGHT", ns.UI.ACCENT)
    whisperText:SetPoint("RIGHT", -MARGIN, 0)

    -- bottom left: logo
    local logo = Text(bottomBar, 34, "LEFT", { 0.914, 0.902, 0.867 }, true)
    logo:SetPoint("LEFT", MARGIN, 0)
    logo:SetText("Meredan")
    local logoUI = Text(bottomBar, 34, "LEFT", ns.UI.ACCENT, true)
    logoUI:SetPoint("LEFT", logo, "RIGHT", 2, 0)
    logoUI:SetText("UI")

    -- bottom center: character
    nameText = Text(bottomBar, 22, "CENTER")
    nameText:SetPoint("BOTTOM", bottomBar, "CENTER", 0, 2)
    infoText = Text(bottomBar, 13, "CENTER", ns.UI.MUTED)
    infoText:SetPoint("TOP", bottomBar, "CENTER", 0, -4)

    -- bottom right: clock and AFK time
    clock = Text(bottomBar, 34, "RIGHT", nil, true)
    clock:SetPoint("BOTTOMRIGHT", bottomBar, "RIGHT", -MARGIN, -2)
    since = Text(bottomBar, 13, "RIGHT", ns.UI.MUTED)
    since:SetPoint("TOPRIGHT", bottomBar, "RIGHT", -MARGIN, -6)

    -- click hides the screen (AFK stays until the player moves)
    ns.SetScript(screen, "OnMouseDown", "OnMouseDown AFK.lua:164", function() ns.StopAFKScreen() end)
end

local function FillCharacter()
    local name = UnitName("player")
    local _, class = UnitClass("player")
    local color = RAID_CLASS_COLORS[class]
    nameText:SetText(name)
    if color then nameText:SetTextColor(color.r, color.g, color.b) end
    local info = L["Level %d"]:format(UnitLevel("player"))
    local guild = GetGuildInfo("player")
    if guild then info = info .. " · " .. guild end
    infoText:SetText(info)
    local subzone, mainZone = GetSubZoneText(), GetRealZoneText()
    zone:SetText((subzone ~= "" and subzone ~= mainZone) and (subzone .. " · " .. mainZone) or mainZone)
end

local function Start()
    if active or ns.db.afkScreen == false or InCombatLockdown() then return end
    if MovieFrame and MovieFrame:IsShown() then return end
    if not screen then Create() end
    active, startTime, whispers = true, GetTime(), 0
    FillCharacter()
    UpdateTexts()
    ticker = ns.NewTicker("Timer AFK.lua:188", 1, UpdateTexts)
    screen:SetScale(UIParent:GetScale())
    screen:Show()
    target = 1
    ns.SetOnUpdate(screen, "OnUpdate AFK.lua:192", OnUpdate)
    MoveViewLeftStart(CAMERA_SPEED)
end

function ns.StopAFKScreen(instant)
    if not active then return end
    active = false
    if ticker then ticker:Cancel() ticker = nil end
    MoveViewLeftStop()
    target = 0
    if instant then -- combat: restore the UI immediately
        progress = 0
        Layout()
        ns.SetOnUpdate(screen, "OnUpdate AFK.lua:205", nil)
        screen:Hide()
    else
        ns.SetOnUpdate(screen, "OnUpdate AFK.lua:208", OnUpdate)
    end
end

ns:On("PLAYER_FLAGS_CHANGED", "AFK.lua:212", function(_, unit)
    if unit ~= "player" then return end
    local afk = UnitIsAFK("player")
    if issecretvalue(afk) then return end -- secret in battlegrounds
    if afk then Start() else ns.StopAFKScreen() end
end)
ns:On("PLAYER_REGEN_DISABLED", "AFK.lua:218", function() ns.StopAFKScreen(true) end)
ns:On("PLAYER_LEAVING_WORLD", "AFK.lua:219", function() ns.StopAFKScreen(true) end)
for _, event in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER" }) do
    ns:On(event, "AFK.lua:221", function()
        if not active then return end
        whispers = whispers + 1
        UpdateTexts()
    end)
end
