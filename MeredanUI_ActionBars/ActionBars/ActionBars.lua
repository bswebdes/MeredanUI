-- Action bars: own LibActionButton bars replace Blizzard's, flat MUI look.
-- They use Blizzard's action slots and keybindings, so existing spells and binds stay put.
--
--                     [Stance]
--                  [Class bar]
--   [Player]    [ 1  2  3  4  5  6 ]   [Target]            |4|5|  right edge,
--   [Pet]       [ 7  8  9 10 11 12 ]                       | | |  vertical 12 x 1
--   [Pet bar]
--
--             [ Alt bar:   a-1 ... a-V ]
--             [ Shift bar: s-1 ... s-V ]   <- 25 px above the bottom edge
--
-- The main bar pages like Blizzard's: forms (druid), stealth, skyriding, vehicle, mind control,
-- Shift+mouse wheel pages. Pet and stance bars are Blizzard's own buttons (LAB cannot do pet
-- actions), just reparented and restyled. No layout changes in combat.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("ActionBars") -- module MeredanUI_ActionBars

local LAB = LibStub("LibActionButton-1.0")
local WHITE = "Interface\\Buttons\\WHITE8X8"

local SIZE = ns.EXTRA_BAR_BUTTON -- extra bar button size (Core/Shared.lua, with ns.ExtraBarWidth)
local SMALL_SIZE = 26  -- stance bar
local GAP_PIXELS = ns.MAIN_BAR.gapPixels -- in physical pixels, same for all bars

-- page: fixed action page (slots (page-1)*12+1 .. +12), binding: Blizzard binding name without index
local BARS = {
    { key = "bar1", main = true, binding = "ACTIONBUTTON", cols = ns.MAIN_BAR.cols, size = ns.MAIN_BAR.size },
    { key = "bar2", page = 5, binding = "MULTIACTIONBAR2BUTTON", cols = 12 }, -- Shift (bottom right in Blizzard's layout)
    { key = "bar3", page = 6, binding = "MULTIACTIONBAR1BUTTON", cols = 12 }, -- Alt (bottom left in Blizzard's layout)
    { key = "bar4", page = 3, binding = "MULTIACTIONBAR3BUTTON", cols = 1 },  -- right, outer
    { key = "bar5", page = 4, binding = "MULTIACTIONBAR4BUTTON", cols = 1 },  -- right, inner
    -- Extra bars 6-8: Blizzard's bars 6-8 (pages 13-15), off by default
    { key = "bar6", page = 13, binding = "MULTIACTIONBAR5BUTTON", cols = 1 }, -- right, third vertical
    { key = "bar7", page = 14, binding = "MULTIACTIONBAR6BUTTON", cols = 6 }, -- bottom left, 6 x 2
    { key = "bar8", page = 15, binding = "MULTIACTIONBAR7BUTTON", cols = 6 }, -- bottom right, 6 x 2
}

-- Main bar paging (like ElvUI/Bartender). Since Dragonflight, vehicle, override and temp shapeshift
-- live on their own pages after extra bars 5-7 (16-18). Indices come from Blizzard instead of being
-- hardcoded; the snippet checks on each switch which one currently applies.
local VEHICLE_PAGE = C_ActionBar.GetVehicleBarIndex()
local OVERRIDE_PAGE = C_ActionBar.GetOverrideBarIndex()
local TEMP_SHAPESHIFT_PAGE = C_ActionBar.GetTempShapeshiftBarIndex()
local MAX_PAGE = math.max(14, VEHICLE_PAGE, OVERRIDE_PAGE, TEMP_SHAPESHIFT_PAGE)
local MAIN_PAGING = ("[overridebar] %d; [shapeshift] %d; [vehicleui][possessbar] %d; [bonusbar:5] 11; "):format(
        OVERRIDE_PAGE, TEMP_SHAPESHIFT_PAGE, VEHICLE_PAGE)
    .. "[bonusbar:4] 10; [bonusbar:3] 9; [bonusbar:2] 8; [bonusbar:1] 7; "
    .. "[bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; 1"
local MAIN_ONSTATE = ([[
    newstate = tonumber(newstate) or 1
    if newstate == %d or newstate == %d or newstate == %d then
        if HasVehicleActionBar() then
            newstate = GetVehicleBarIndex()
        elseif HasOverrideActionBar() then
            newstate = GetOverrideBarIndex()
        elseif HasTempShapeshiftActionBar() then
            newstate = GetTempShapeshiftBarIndex()
        end
    end
    self:SetAttribute("state", newstate)
    if self:GetAttribute("holdcast") then
        for i = 1, 12 do
            local blizzard = self:GetFrameRef("blizzard" .. i)
            if blizzard then blizzard:SetAttribute("actionpage", newstate) end
        end
    end
    control:ChildUpdate("state", newstate)
]]):format(VEHICLE_PAGE, OVERRIDE_PAGE, TEMP_SHAPESHIFT_PAGE)

local hidden = CreateFrame("Frame")
hidden:Hide()
-- Created at load: older versions let Edit Mode save these names as anchors for Blizzard's pet/
-- stance bar; a missing name gives "Couldn't find region" warnings on every layout update.
local petHolder = CreateFrame("Frame", "MeredanUIPetBar", UIParent, "SecureHandlerStateTemplate")
local stanceHolder = CreateFrame("Frame", "MeredanUIStanceBar", UIParent, "SecureHandlerStateTemplate")
local totemHolder = CreateFrame("Frame", "MeredanUITotemBar", UIParent, "SecureHandlerStateTemplate")
local bars = {}
ns.actionBars = bars -- for keybind mode (KeyBind.lua)

-- Hide Blizzard's bars (pet and stance are reparented below) ------------------------------

local BLIZZARD_BARS = {
    "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft",
    "MultiBar5", "MultiBar6", "MultiBar7", "OverrideActionBar", "PossessActionBar",
}
local BLIZZARD_BUTTONS = {
    "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton",
    "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button",
}

local function HideBlizzard()
    for _, name in ipairs(BLIZZARD_BARS) do
        local bar = _G[name]
        if bar then bar:SetParent(hidden) end
    end
    for _, prefix in ipairs(BLIZZARD_BUTTONS) do
        for i = 1, 12 do
            local button = _G[prefix .. i]
            if button then
                button:UnregisterAllEvents() -- saves CPU; the buttons are invisible
                button:SetAttribute("statehidden", true)
            end
        end
    end
end

-- Flat look for an action button (ours and Blizzard's) -------------------------------------

local function ShortKey(text)
    if not text or issecretvalue(text) then return text end
    return (text:gsub("SHIFT%-", "s"):gsub("ALT%-", "a"):gsub("CTRL%-", "c"):gsub("META%-", "m")
        :gsub("MOUSEWHEELUP", "MwU"):gsub("MOUSEWHEELDOWN", "MwD"):gsub("BUTTON", "M")
        :gsub("NUMPAD", "N"):gsub("SPACE", "Spc"))
end

local function Hide(region)
    if region then region:SetAlpha(0) end -- alpha instead of Hide: Blizzard/LAB would show them again
end

-- Cooldown countdown numbers in our font; size follows button size.
-- Runs on every button update (paging updates ~100 at once): set the font only when the size changed
local function StyleCooldown(cooldown, px)
    if not cooldown or cooldown.muiFontPx == px or not cooldown.GetCountdownFontString then return end
    local text = cooldown:GetCountdownFontString()
    if text then
        ns.SetFont(text, px, "OUTLINE")
        cooldown.muiFontPx = px
    end
end
local function StyleCooldownText(button, size)
    local px = math.floor((size or button.muiSize or 36) * 0.4)
    StyleCooldown(button.cooldown or button.Cooldown, px)
    StyleCooldown(button.chargeCooldown, px)
end

-- Rebuild Blizzard's button highlights as square outlines: Blizzard's texture goes invisible,
-- its show/hide toggles our outline.
local CreateOutline, AddPulse, AddSpecialHighlights -- defined below

local function Mirror(region, outline, extraCheck)
    region:SetAlpha(0)
    local function Sync()
        local on = region:IsShown() and (not extraCheck or extraCheck())
        outline:SetShown(on)
        if outline.pulse then
            if on then outline.pulse:Play() else outline.pulse:Stop() end
        end
    end
    for _, method in ipairs({ "Show", "Hide", "SetShown" }) do
        if region[method] then ns.Hook("Hook ActionBars.lua:152", region, method, Sync) end
    end
    return Sync
end

AddSpecialHighlights = function(button)
    -- Spellbook hover: the spell's slot flashes white
    if button.SpellHighlightTexture then
        local outline = CreateOutline(button, { 1, 1, 1 }, 8)
        AddPulse(outline, 0.2, 0.35)
        Mirror(button.SpellHighlightTexture, outline)
        -- Blizzard's blink animation would make the texture visible again
        if button.SpellHighlightAnim then
            ns.Hook("Hook ActionBars.lua:165", button.SpellHighlightAnim, "Play", function(anim) anim:Stop() end)
        end
    end
    -- Pet attack: Blizzard flashes a red area constantly while attacking; use a calm thin red outline
    if button.Flash and button.StartFlash and button.StopFlash then
        button.Flash:SetAlpha(0)
        local outline = CreateOutline(button, { 0.9, 0.25, 0.25 }, 5, true)
        outline:Hide()
        ns.Hook("Hook ActionBars.lua:173", button, "StartFlash", function() outline:Show() end)
        ns.Hook("Hook ActionBars.lua:174", button, "StopFlash", function() outline:Hide() end)
        if button.IsFlashing and button:IsFlashing() then outline:Show() end
    end
    -- Pet autocast: thin, slowly pulsing outline while autocast is on
    local autoCast = button.AutoCastOverlay
    if autoCast then
        local accent = ns.UI and ns.UI.ACCENT or { 0.557, 0.796, 0.706 }
        local outline = CreateOutline(button, accent, 5, true)
        AddPulse(outline, 0.3, 0.8)
        local enabled = false
        local Sync = Mirror(autoCast, outline, function() return enabled end)
        ns.Hook("Hook ActionBars.lua:185", autoCast, "ShowAutoCastEnabled", function(_, on)
            enabled = on and true or false
            Sync()
        end)
    end
end

local function StyleButton(button)
    if button.muiStyled then return end
    button.muiStyled = true
    button.MasqueSkinned = true -- LibActionButton then leaves the button art alone

    Hide(button.NormalTexture or button:GetNormalTexture())
    Hide(button.SlotBackground)
    Hide(button.SlotArt)
    Hide(button.FloatingBG)
    Hide(button.Border)
    Hide(button.NewActionTexture)
    if button.IconMask then button.icon:RemoveMaskTexture(button.IconMask) end
    button.icon:ClearAllPoints()
    button.icon:SetAllPoints()
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- Empty slot background: Blizzard's slot art cropped at the edges (rounded corners/border) to fit
    -- our square frame; plain dark without the atlas. The slot art is semi-transparent, so an
    -- opaque dark fill sits beneath it.
    ns.AddSlotBackground(button)
    ns.AddItemFrame(button)
    ns.InsetItemIcon(button, button.icon)

    local function Flat(texture, r, g, b, a)
        if not texture then return end
        texture:SetTexture(WHITE)
        texture:SetVertexColor(r, g, b, a)
        texture:ClearAllPoints()
        texture:SetAllPoints()
    end
    Flat(button:GetPushedTexture(), 1, 1, 1, 0.25)
    Flat(button:GetHighlightTexture(), 1, 1, 1, 0.15)
    if button.GetCheckedTexture then
        local accent = ns.UI and ns.UI.ACCENT or { 0.557, 0.796, 0.706 }
        Flat(button:GetCheckedTexture(), accent[1], accent[2], accent[3], 0.35)
    end

    local cooldown = button.cooldown or button.Cooldown
    if cooldown then
        cooldown:ClearAllPoints()
        cooldown:SetAllPoints()
    end
    StyleCooldownText(button)
    -- "Ready" flash at cooldown end: square brighten instead of Blizzard's star
    if cooldown and cooldown.SetBlingTexture then cooldown:SetBlingTexture(WHITE, 1, 1, 1, 0.35) end
    AddSpecialHighlights(button)

    if button.HotKey then
        -- smaller buttons (stance, pet) get a smaller label, in proportion to the button
        local scale = button.muiHotkeyScale or 1
        ns.SetFont(button.HotKey, 11 * scale, "OUTLINE")
        button.HotKey:ClearAllPoints()
        button.HotKey:SetPoint("TOPRIGHT", -math.floor(4 * scale + 0.5), -math.floor(5 * scale + 0.5)) -- inside the icon, clear of the frame
        button.HotKey:SetJustifyH("RIGHT")
        ns.Hook("Hook ActionBars.lua:246", button.HotKey, "SetText", function(self, text)
            if self.muiSetting then return end
            -- Blizzard's own buttons (extra action) write the long key name ("s-Middle Mouse"),
            -- so shorten the raw binding instead
            local raw = button.commandName and GetBindingKey(button.commandName)
            local short = ShortKey(raw or text)
            if short ~= text then
                self.muiSetting = true
                self:SetText(short)
                self.muiSetting = false
            end
        end)
        button.HotKey:SetText(button.HotKey:GetText())
    end
    if button.Count then
        ns.SetFont(button.Count, 12, "OUTLINE")
        button.Count:ClearAllPoints()
        button.Count:SetPoint("BOTTOMRIGHT", -2, 3)
    end
    if button.Name then
        ns.SetFont(button.Name, 10, "OUTLINE")
        button.Name:ClearAllPoints()
        button.Name:SetPoint("BOTTOMLEFT", 2, 3)
        button.Name:SetPoint("BOTTOMRIGHT", -2, 3)
    end
end

-- Square highlights instead of Blizzard's round ones -------------------------------------
--   Proc (spell lights up, e.g. from a talent effect): gold outline, glowing, pulsing
--   Rotation assist (Blizzard's "next recommended spell"): cyan outline, glowing,
--   slowly pulsing
local PROC_COLOR = { 1, 0.82, 0.2 }
local ASSIST_COLOR = { 0.3, 0.75, 1 }
local highlightButtons = {}

-- Square glow: 2 px solid inside, outer rings with decreasing opacity.
local GLOW_ALPHAS = { 0.55, 0.3, 0.12 }

local function Ring(frame, offsetPx, color, alpha)
    local px = ns.PixelSize()
    local o, i = (offsetPx + 1) * px, offsetPx * px -- outer/inner edge of the ring
    local function Edge()
        local tex = frame:CreateTexture(nil, "OVERLAY")
        tex:SetTexture(WHITE)
        tex:SetVertexColor(color[1], color[2], color[3], alpha)
        return tex
    end
    local top, bottom, left, right = Edge(), Edge(), Edge(), Edge()
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", -o, o)
    top:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", o, i)
    bottom:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", -o, -i)
    bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", o, -o)
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", -o, i)
    left:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", -i, -i)
    right:SetPoint("TOPLEFT", frame, "TOPRIGHT", i, i)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", o, -i)
end

-- thin: 1 px inside only, no glow (for subtle hints)
CreateOutline = function(button, color, level, thin)
    local frame = CreateFrame("Frame", nil, button)
    frame:SetAllPoints()
    frame:SetFrameLevel(button:GetFrameLevel() + level)
    for _, edge in ipairs(ns.AddBorder(frame, true, thin and 1 or 2)) do edge:SetVertexColor(unpack(color)) end
    -- ring 0 sits on our 1 px border, then outward
    if not thin then
        for n, alpha in ipairs(GLOW_ALPHAS) do Ring(frame, n - 1, color, alpha) end
    end
    frame:Hide()
    return frame
end

-- Slow opacity pulse for a highlight
AddPulse = function(frame, low, duration)
    local pulse = frame:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(low)
    fade:SetDuration(duration)
    frame.pulse = pulse
end

local function AddHighlights(button)
    button.muiProc = CreateOutline(button, PROC_COLOR, 6)
    AddPulse(button.muiProc, 0.35, 0.5)
    button.muiAssist = CreateOutline(button, ASSIST_COLOR, 7)
    AddPulse(button.muiAssist, 0.55, 0.9)
    button.muiRotation = CreateOutline(button, ASSIST_COLOR, 7) -- single-button assistant
    highlightButtons[#highlightButtons + 1] = button
end

local function SpellID(button)
    local id = button:GetSpellId()
    if ns.Readable(id) then return id end
end

local function UpdateProc(button)
    local id = SpellID(button)
    local on = id and C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed(id)
    on = ns.Readable(on) and on or false
    button.muiProc:SetShown(on)
    if on then button.muiProc.pulse:Play() else button.muiProc.pulse:Stop() end
end

local function UpdateAssist(button)
    -- Hide Blizzard's own (round) highlight if it attaches one to our button
    if button.AssistedCombatHighlightFrame then button.AssistedCombatHighlightFrame:SetAlpha(0) end
    local next = AssistedCombatManager and AssistedCombatManager.lastNextCastSpellID
    local id = SpellID(button)
    local on = ns.Readable(next) and id ~= nil and id == next
    button.muiAssist:SetShown(on)
    if on then button.muiAssist.pulse:Play() else button.muiAssist.pulse:Stop() end
end

-- Single-button assistant: hide Blizzard's frame around this button, show our cyan one
local function UpdateRotation(button)
    local frame = button.AssistedCombatRotationFrame
    if frame then frame:SetAlpha(0) end
    button.muiRotation:SetShown(frame ~= nil and frame:IsShown())
end

local function UpdateAllHighlights()
    for _, button in ipairs(highlightButtons) do
        UpdateProc(button)
        UpdateAssist(button)
        UpdateRotation(button)
    end
end

local highlightEvents = CreateFrame("Frame")
highlightEvents:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW")
highlightEvents:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE")
ns.SetScript(highlightEvents, "OnEvent", "OnEvent ActionBars.lua:379", function() for _, button in ipairs(highlightButtons) do UpdateProc(button) end end)
if EventRegistry then
    EventRegistry:RegisterCallback("AssistedCombatManager.OnAssistedHighlightSpellChange", UpdateAllHighlights, highlightEvents)
    EventRegistry:RegisterCallback("AssistedCombatManager.OnSetUseAssistedHighlight", UpdateAllHighlights, highlightEvents)
    EventRegistry:RegisterCallback("ActionButton.OnAssistedCombatRotationFrameChanged", UpdateAllHighlights, highlightEvents)
end
LAB.RegisterCallback(highlightEvents, "OnButtonUpdate", function(_, button)
    if button.muiProc then
        UpdateProc(button)
        UpdateAssist(button)
        UpdateRotation(button)
    end
    StyleCooldownText(button) -- LAB creates the charge cooldown lazily
end)

-- Arrange buttons in a grid: cols columns, first button top left.
local function Arrange(holder, buttons, cols, size)
    local rows = math.ceil(#buttons / cols)
    size = ns.Snap(size)
    local gap = GAP_PIXELS * ns.PixelSize()
    holder:SetSize(cols * size + (cols - 1) * gap, rows * size + (rows - 1) * gap)
    for i, button in ipairs(buttons) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        button:ClearAllPoints()
        button:SetSize(size, size)
        button.muiSize = size
        StyleCooldownText(button, size)
        button:SetPoint("TOPLEFT", holder, "TOPLEFT", col * (size + gap), -row * (size + gap))
    end
end

-- Flyouts (poisons, portals, call pet ...) --------------------------------------------------
-- LAB builds its own flyout buttons: MUI look, without Blizzard's background rail.
LAB.RegisterCallback(highlightEvents, "OnFlyoutButtonCreated", function(_, button) StyleButton(button) end)
for _, button in ipairs(LAB.FlyoutButtons or {}) do StyleButton(button) end

-- Direction per bar: vertical bars open sideways toward screen center, horizontal ones up
-- (or down in the upper screen half). Follows moved bars.
local function UpdateFlyoutDirection(bar)
    if InCombatLockdown() then return end
    local x, y = bar:GetCenter()
    if not x then return end
    local midX, midY = UIParent:GetCenter()
    local dir
    if bar.def.cols == 1 then
        dir = x > midX and "LEFT" or "RIGHT"
    else
        dir = y > midY and "DOWN" or "UP"
    end
    for _, button in ipairs(bar.buttons) do
        if button.config.flyoutDirection ~= dir then
            button.config.flyoutDirection = dir
            button:SetAttribute("flyoutDirection", dir)
            button:UpdateFlyout()
        end
    end
end

-- Own bars --------------------------------------------------------------------------------

-- Per-bar button texts: keybind and macro name, on by default.
-- Count/charges and cooldown are always shown.
local function TextShown(key, what)
    local t = ns.db and ns.db.actionBarTexts and ns.db.actionBarTexts[key]
    return not (t and t[what] == false)
end
ns.ActionBarTextShown = TextShown

-- Keybind font size for all bars: small = legacy size, large = LAB's default.
-- Macro name and count are unchanged.
local HOTKEY_SIZES = { small = 11, medium = 12, large = 14 }
local function HotkeySize() return HOTKEY_SIZES[ns.db and ns.db.actionBarFont or "medium"] or 12 end
local function HotkeyText()
    return { hotkey = {
        font = { font = ns.FontFor and ns.FontFor() or ns.STYLE.font, size = ns.FontPx(HotkeySize()), flags = "OUTLINE" },
        position = { anchor = "TOPRIGHT", relAnchor = "TOPRIGHT", offsetX = -4, offsetY = -5 }, -- inside the icon
    } }
end

local function ButtonConfig(def, index)
    return {
        showGrid = true,
        keyBoundTarget = def.binding .. index,
        -- report as a Blizzard action button so rotation assist & co. know our buttons;
        -- their round visuals are replaced by square outlines below
        actionButtonUI = true,
        assistedHighlight = false,
        hideElements = { macro = not TextShown(def.key, "macro"), hotkey = not TextShown(def.key, "hotkey"),
            equipped = true, border = true, borderIfEmpty = true },
        text = HotkeyText(),
    }
end

-- Shift/Alt bars and the 6 x 2 blocks (7, 8): the player picks how many of the 12 buttons are shown
-- (even counts only: the centered rows always line up, the blocks stay two rows high). Unused buttons are parked on a hidden frame: no clicks,
-- no key bindings. Only out of combat (the bars are secure).
local BUTTON_COUNT_BARS = { bar2 = true, bar3 = true, bar7 = true, bar8 = true }
local TWO_ROW_BARS = { bar7 = true, bar8 = true }
local parked = CreateFrame("Frame")
parked:Hide()

local function ButtonCount(key)
    if not BUTTON_COUNT_BARS[key] then return 12 end
    local n = tonumber(ns.db and ns.db[key .. "Buttons"]) or 12
    n = math.floor(n / 2) * 2
    return math.max(2, math.min(12, n))
end

local function ApplyButtonCount(bar)
    local def = bar.def
    local n = ButtonCount(def.key)
    local active = {}
    for i, button in ipairs(bar.buttons) do
        if i <= n then
            button:SetParent(bar)
            active[#active + 1] = button
        else
            button:SetParent(parked)
        end
    end
    local cols = TWO_ROW_BARS[def.key] and n / 2 or math.min(def.cols, n)
    Arrange(bar, active, cols, def.size or SIZE)
end

local function CreateBar(def)
    local name = "MeredanUI" .. def.key:gsub("^%l", string.upper)
    local header = CreateFrame("Frame", name, UIParent, "SecureHandlerStateTemplate")
    header:SetFrameStrata("LOW")
    header.buttons = {}
    header.muiKey = def.key
    for i = 1, 12 do
        local button = LAB:CreateButton(i, name .. "Button" .. i, header, ButtonConfig(def, i))
        if def.main then
            for page = 1, MAX_PAGE do button:SetState(page, "action", (page - 1) * 12 + i) end
        else
            button:SetState(0, "action", (def.page - 1) * 12 + i)
        end
        -- Mouseover casting like Blizzard's buttons; whether it applies is decided by the
        -- enableMouseoverCast CVar ("Mouseover healing" setting, ns.ApplyMouseoverCast)
        button:SetAttribute("checkmouseovercast", true)
        -- Mouse clicks cast on release, so pressing to drag a spell off the button no longer casts
        -- it (keys still fire on press); LAB switches on-down casting off for pickup clicks then
        button:SetAttribute("unlockedpreventdrag", true)
        StyleButton(button)
        AddHighlights(button)
        header.buttons[i] = button
    end
    if def.main then
        header:SetAttribute("_onstate-page", MAIN_ONSTATE)
        RegisterStateDriver(header, "page", MAIN_PAGING)
    else
        header:SetAttribute("state", 0)
    end
    for _, button in ipairs(header.buttons) do button:UpdateAction(true) end
    header.def = def
    ApplyButtonCount(header)
    -- placement ends up in SetPoint (header dragging in StopMovingOrSizing)
    local function Update() UpdateFlyoutDirection(header) end
    ns.Hook("Hook ActionBars.lua:537", header, "SetPoint", Update)
    ns.Hook("Hook ActionBars.lua:538", header, "StopMovingOrSizing", Update)
    return header
end

-- Blizzard's "Lock action bars" (CVar lockActionBars): locked bars only give up a spell with the
-- pickup modifier (Shift), like Blizzard's buttons. Attributes change only out of combat.
local function ApplyButtonLock()
    if InCombatLockdown() then return ns.AfterCombat(ApplyButtonLock) end
    local locked = C_CVar.GetCVarBool("lockActionBars") or false
    for _, bar in ipairs(bars) do
        for _, button in ipairs(bar.buttons or {}) do button:SetAttribute("buttonlock", locked) end
    end
end
ns:On("CVAR_UPDATE", "ActionBars.lua:551", function(_, name) if name == "lockActionBars" or name == "LOCK_ACTIONBAR" then ApplyButtonLock() end end)
ns:On("PLAYER_ENTERING_WORLD", "ActionBars.lua:552", ApplyButtonLock)

-- Blizzard's Press and Hold Casting (Options > Combat, CVar ActionButtonUseKeyHeldSpell) repeats a
-- held spell only for a key that runs Blizzard's own binding (ActionButtonDown -> UseAction with
-- isKeyPress); a click on an addon button never carries that flag. With the option on, the keys
-- stay on Blizzard's hidden buttons: their main buttons follow our page (MAIN_ONSTATE) and our
-- buttons only show the press. Limits while it is on: keys skip "Attack with abilities" (mouse
-- clicks keep it), a key on a flyout opens Blizzard's flyout, and keys 7-12 do nothing while a
-- vehicle shows its own bar.
local function HoldCasting()
    return C_CVar.GetCVarBool("ActionButtonUseKeyHeldSpell") == true
end

local function MainBar()
    for _, bar in ipairs(bars) do
        if bar.def.main then return bar end
    end
end

-- Out of combat; in combat the page snippet keeps the page in step
local function FollowMainPage(on)
    local main = MainBar()
    if not main then return end
    main:SetAttribute("holdcast", on or nil)
    for i = 1, 12 do
        local blizzard = _G["ActionButton" .. i]
        if blizzard then
            main:SetFrameRef("blizzard" .. i, blizzard)
            blizzard:SetAttribute("actionpage", on and main:GetAttribute("state") or nil)
        end
    end
end

-- Blizzard's binding (bar.def.binding) -> the bar its key presses (Bindings.xml)
local BLIZZARD_BAR = {
    ACTIONBUTTON = "MainActionBar",
    MULTIACTIONBAR1BUTTON = "MultiBarBottomLeft", MULTIACTIONBAR2BUTTON = "MultiBarBottomRight",
    MULTIACTIONBAR3BUTTON = "MultiBarRight", MULTIACTIONBAR4BUTTON = "MultiBarLeft",
    MULTIACTIONBAR5BUTTON = "MultiBar5", MULTIACTIONBAR6BUTTON = "MultiBar6", MULTIACTIONBAR7BUTTON = "MultiBar7",
}

local function ShowPress(barName, id, down)
    if not HoldCasting() then return end
    for _, bar in ipairs(bars) do
        if BLIZZARD_BAR[bar.def.binding] == barName then
            local button = bar.buttons[id]
            if not button then return end
            local pushed = button:GetButtonState() == "PUSHED"
            if down and not pushed then
                button:SetButtonState("PUSHED")
            elseif not down and pushed then
                button:SetButtonState("NORMAL")
            end
            return
        end
    end
end
if ActionButtonDown and ActionButtonUp then
    ns.Hook("Hook ActionBars.lua:610", "ActionButtonDown", function(id) ShowPress("MainActionBar", id, true) end)
    ns.Hook("Hook ActionBars.lua:611", "ActionButtonUp", function(id) ShowPress("MainActionBar", id, false) end)
end
if MultiActionButtonDown and MultiActionButtonUp then
    ns.Hook("Hook ActionBars.lua:614", "MultiActionButtonDown", function(barName, id) ShowPress(barName, id, true) end)
    ns.Hook("Hook ActionBars.lua:615", "MultiActionButtonUp", function(barName, id) ShowPress(barName, id, false) end)
end

-- Keys: Blizzard's binds (ACTIONBUTTON1, MULTIACTIONBAR1BUTTON1 ...) click our buttons, unless
-- Press and Hold Casting is on (see HoldCasting).
local bindOwner = CreateFrame("Frame")
local function UpdateBindings()
    if InCombatLockdown() then return ns.AfterCombat(UpdateBindings) end
    ClearOverrideBindings(bindOwner)
    local holdCasting = HoldCasting()
    FollowMainPage(holdCasting)
    if holdCasting then return end
    for _, bar in ipairs(bars) do
        for i, button in ipairs(bar.buttons) do
            if button:GetParent() == bar then -- parked buttons (fewer buttons chosen) get no key
                for _, key in ipairs({ GetBindingKey(bar.def.binding .. i) }) do
                    SetOverrideBindingClick(bindOwner, false, key, button:GetName(), "LeftButton")
                end
            end
        end
    end
end

-- The wider of the two bottom rows (Shift/Alt): the 6 x 2 blocks and the end caps sit beside it
function ns.WidestBottomBar()
    local shift, alt = bars[2], bars[3]
    if not (shift and alt) then return shift or alt end
    return (alt:GetWidth() > shift:GetWidth() + 0.5) and alt or shift
end

-- Settings: new button count for the Shift/Alt bars and the 6 x 2 blocks
function ns.ApplyBarButtons()
    if not bars[2] then return end
    if InCombatLockdown() then return ns.AfterCombat(ns.ApplyBarButtons) end
    for _, index in ipairs({ 2, 3, 7, 8 }) do
        if bars[index] then ApplyButtonCount(bars[index]) end
    end
    UpdateBindings()
    ns.Relayout()
    if ns.UpdateGryphons then ns.UpdateGryphons() end
end

-- Pet and stance bars: Blizzard's buttons in our holder ---------------------------------

-- Pet and stance bar: only Blizzard's buttons move into our holder. The bars themselves are
-- Edit Mode systems: reparenting or hooking them (SetPoint) runs our code inside Edit Mode's
-- secure layout pass, taints it (StanceBar:SetClampRectInsets blocked in combat) and Edit Mode
-- even saved our holder as anchor. Blizzard's grid layout moves only the button containers,
-- so our anchors stay. The bar stays in place, invisible (alpha 0, so its OnUpdate keeps
-- range/autocast flashes running).
local adopted = {} -- [bar key] = Blizzard buttons (pet, stance)
local function AdoptBlizzardBar(bar, holder, prefix, count, cols, size, key)
    if not bar then return end
    local buttons = {}
    if key then adopted[key] = buttons end
    for i = 1, count do
        local button = _G[prefix .. i]
        if button then
            button.muiHotkeyScale = math.min(size / SIZE, 1) -- key label in proportion to the button
            StyleButton(button)
            button:SetParent(holder)
            buttons[#buttons + 1] = button
        end
    end
    bar:SetAlpha(0)
    Arrange(holder, buttons, cols, size)
end

-- Visibility (Settings > Action Bars) ----------------------------------------------------
-- Show/hide uses secure state drivers (works in combat), mouseover uses alpha (buttons and keys
-- still work). All bars hide in pet battles; the main bar always shows in vehicles.
local framesByKey = {}

local VISIBILITY = {
    always = "show",
    mouseover = "show",
    combat = "show", -- visible in combat, otherwise like mouseover (still reachable by mouse)
    hidden = "hide",
}

-- Read a bar's setting: like everywhere else, but "combat" really exists only here
-- (hidden out of combat, visible on mouseover)
local function BarMode(key)
    if key == "totembar" then key = "stancebar" end -- the totem bar sits in the stance bar's spot, same setting
    local raw = ns.db.actionBars[key]
    if raw == "combat" then return "combat" end
    return ns.VisibilityMode(raw)
end
ns.ActionBarMode = BarMode

-- Innermost visible right bar (6 before 5 before 4): the quest tracker aligns to it
function ns.InnermostRightBar()
    for _, key in ipairs({ "bar6", "bar5", "bar4" }) do
        local bar = ns.layoutFrames and ns.layoutFrames[key]
        -- (a bar set to hidden fades out first and is still shown while the tracker asks)
        if bar and BarMode(key) ~= "hidden" and bar:IsVisible() and bar:GetLeft() then return bar end
    end
end

-- Space bar 7 (bottom left) needs beside the 12-button rows; the chat shrinks accordingly so it
-- never slides underneath (0 when the bar is off)
function ns.LeftBlockReserve()
    if not ns.db or BarMode("bar7") == "hidden" then return 0 end
    local cols = ButtonCount("bar7") / 2
    return cols * ns.Snap(SIZE) + (cols - 1) * GAP_PIXELS * ns.PixelSize() + ns.Snap(12)
end

local function VisibilityRule(key, mode)
    local rule = VISIBILITY[mode] or "show"
    if key == "bar1" and mode ~= "hidden" then rule = "[vehicleui][overridebar][possessbar] show; " .. rule end
    -- buttons sit in our holders, not in Blizzard's bars, so these follow Blizzard's own hiding
    if key == "petbar" and mode ~= "hidden" then rule = "[nopet] hide; " .. rule end
    if (key == "stancebar" or key == "totembar") and mode ~= "hidden" then rule = "[vehicleui][overridebar][possessbar] hide; " .. rule end
    return "[petbattle] hide; " .. rule
end

-- Smooth fading: each bar has a target (muiTarget), an OnUpdate moves alpha toward it over
-- FADE_TIME. Alpha may be set in combat.
local FADE_TIME = 0.15
-- The fader hides itself once every bar reached its target; WakeFader restarts it.
local fader = CreateFrame("Frame")
ns.SetOnUpdate(fader, "OnUpdate ActionBars.lua:736", function(self, elapsed)
    local step = elapsed / FADE_TIME
    local busy = false
    for _, frame in pairs(framesByKey) do
        local target = frame.muiTarget
        if target then
            local alpha = frame:GetAlpha()
            if alpha < target then
                frame:SetAlpha(math.min(target, alpha + step))
                busy = true
            elseif alpha > target then
                frame:SetAlpha(math.max(target, alpha - step))
                busy = true
            end
        end
    end
    if not busy then self:Hide() end
end)
local function WakeFader()
    if fader:IsShown() then return end
    for _, frame in pairs(framesByKey) do
        if frame.muiTarget and frame:GetAlpha() ~= frame.muiTarget then return fader:Show() end
    end
end

-- Keybind/macro texts per setting (LAB buttons via their config, Blizzard pet/stance buttons
-- via alpha)
function ns.ApplyActionBarTexts()
    if InCombatLockdown() then return ns.AfterCombat(ns.ApplyActionBarTexts) end
    for _, header in ipairs(bars) do
        local key = header.muiKey
        for _, button in ipairs(header.buttons or {}) do
            local config = CopyTable(button.config)
            config.hideElements.hotkey = not TextShown(key, "hotkey")
            config.hideElements.macro = not TextShown(key, "macro")
            local text = HotkeyText()
            config.text.hotkey.font = text.hotkey.font
            config.text.hotkey.position = text.hotkey.position
            button:UpdateConfig(config)
        end
    end
    for key, buttons in pairs(adopted) do
        for _, button in ipairs(buttons) do
            if button.HotKey then
                button.HotKey:SetAlpha(TextShown(key, "hotkey") and 1 or 0)
                ns.SetFont(button.HotKey, HotkeySize() * (button.muiHotkeyScale or 1), "OUTLINE")
            end
            if button.Name then button.Name:SetAlpha(TextShown(key, "macro") and 1 or 0) end
        end
    end
end

function ns.ApplyActionBarVisibility()
    if InCombatLockdown() then return ns.AfterCombat(ns.ApplyActionBarVisibility) end
    for key, frame in pairs(framesByKey) do
        local mode = BarMode(key) -- always, combat, mouseover or hidden
        local rule = VisibilityRule(key, mode)
        frame.muiMouseover = mode == "mouseover"
        frame.muiCombat = mode == "combat"
        if mode == "hidden" and frame:IsShown() and frame:GetAlpha() > 0 then
            -- fade out first, then really hide (the state driver hides instantly)
            frame.muiTarget = 0
            ns.After("Timer ActionBars.lua:798", FADE_TIME, function()
                if InCombatLockdown() or BarMode(key) ~= "hidden" then return end
                RegisterStateDriver(frame, "visibility", rule)
            end)
        else
            if not frame:IsShown() then frame:SetAlpha(0) end -- just enabled: fade in
            RegisterStateDriver(frame, "visibility", rule)
            if not (frame.muiMouseover or frame.muiCombat) then frame.muiTarget = 1 end
        end
    end
    fader:Show()
    -- quest tracker (right) and chat (left) move aside or back
    ns.After("Timer ActionBars.lua:810", 0, function() if ns.Relayout then ns.Relayout() end end)
end

-- An open flyout is parented to its bar's button and sits beside it: mouse over it counts as over the bar
-- (LAB's flyout, and the totem bar's flyout and its open arrow above the buttons)
local function MouseOverFlyout(frame)
    local flyouts = { LAB:GetSpellFlyoutFrame(), MultiCastFlyoutFrame, MultiCastFlyoutFrameOpenButton }
    for i = 1, 3 do -- any of them may be nil, so no ipairs
        local flyout = flyouts[i]
        if flyout and flyout:IsVisible() and flyout:IsMouseOver(4, -4, -4, 4) then
            local parent = flyout:GetParent()
            while parent do
                if parent == frame then return true end
                parent = parent:GetParent()
            end
        end
    end
    return false
end

-- Mouseover: poll every 0.1 s (alpha may be set in combat)
ns.NewTicker("Timer ActionBars.lua:831", 0.1, function()
    local inCombat = InCombatLockdown()
    for _, frame in pairs(framesByKey) do
        if frame.muiCombat and inCombat then
            frame.muiTarget = 1
        elseif frame.muiMouseover or frame.muiCombat then
            -- not when a window in front (e.g. the bags) has the mouse
            local over = ns.IsHovered(frame) or MouseOverFlyout(frame)
            frame.muiTarget = over and 1 or 0
        end
    end
    WakeFader()
end)

-- Setup -------------------------------------------------------------------------------------

local function Place(frame, key, point, x, y)
    ns.PlaceFromCenter(frame, point, x, y)
    ns.layoutFrames[key] = frame
    framesByKey[key] = frame
end

-- Extra action button and zone ability buttons: remove Blizzard's decoration (it draws a fixed
-- square around the button); for the extra button it is rebuilt behind it (see below). The
-- button itself gets the MUI look like the action bars. Blizzard resets the decoration per
-- ability (SetTexture/SetAtlas/Show), so we clear it again afterwards.
local function HideDecoration(texture, onTexture)
    if not texture then return end
    texture:SetTexture(nil)
    texture:Hide()
    if not texture.muiHidden then
        texture.muiHidden = true
        -- after every set/show by Blizzard, clear and hide it again; the new texture goes to
        -- our rebuild (onTexture)
        for _, method in ipairs({ "SetTexture", "SetAtlas", "Show" }) do
            ns.Hook("Hook ActionBars.lua:866", texture, method, function(self, file)
                if self.muiHiding then return end
                if onTexture and method ~= "Show" and file then onTexture(method, file) end
                self.muiHiding = true
                self:SetTexture(nil)
                self:Hide()
                self.muiHiding = false
            end)
        end
    end
end

-- Extra button: Blizzard's cloud art rebuilt BEHIND the button; the button is sized to exactly
-- cover the square drawn into Blizzard's art. Parented to ExtraActionBarFrame so it shows/hides
-- with it.
local BOSS_BUTTON_SIZE = 60

local function BuildBossDecoration(button)
    local bar = button:GetParent()
    local deco = CreateFrame("Frame", nil, bar)
    deco:SetFrameLevel(math.max(button:GetFrameLevel() - 2, 0))
    deco:SetSize(256, 128)
    deco:SetPoint("CENTER", button, "CENTER")
    deco.art = deco:CreateTexture(nil, "BACKGROUND")
    deco.art:SetAllPoints()
    button:SetSize(ns.Snap(BOSS_BUTTON_SIZE), ns.Snap(BOSS_BUTTON_SIZE)) -- out of combat only (setup)
    local function SetArt(method, file)
        if method == "SetAtlas" then deco.art:SetAtlas(file) else deco.art:SetTexture(file) end
    end
    -- take over the current art (Blizzard sets it whenever an ability appears)
    SetArt("SetTexture", C_ActionBar.GetOverrideBarSkin and C_ActionBar.GetOverrideBarSkin() or "Interface\\ExtraButton\\Default") -- Blizzard's default (local there)
    return SetArt
end

local SkinZoneButtons
function SkinZoneButtons(frame)
    local container = frame and frame.SpellButtonContainer
    if not (container and container.EnumerateActive) then return end
    if InCombatLockdown() then return ns.AfterCombat(function() SkinZoneButtons(frame) end) end
    for button in container:EnumerateActive() do
        if not button.muiStyled then
            button.icon = button.icon or button.Icon -- StyleButton expects .icon
            StyleButton(button)
        end
        -- for zone abilities the cloud already sits BEHIND the buttons (frame art) and stays;
        -- the button covers the drawn square like the extra button
        button:SetSize(ns.Snap(BOSS_BUTTON_SIZE), ns.Snap(BOSS_BUTTON_SIZE))
    end
    if container.MarkDirty then container:MarkDirty() end
end

local function SkinExtraButtons()
    if ExtraActionButton1 then
        StyleButton(ExtraActionButton1)
        HideDecoration(ExtraActionButton1.style, BuildBossDecoration(ExtraActionButton1))
    end
    if ZoneAbilityFrame and ZoneAbilityFrame.UpdateDisplayedZoneAbilities then
        ns.Hook("Hook ActionBars.lua:923", ZoneAbilityFrame, "UpdateDisplayedZoneAbilities", SkinZoneButtons)
        SkinZoneButtons(ZoneAbilityFrame)
    end
end

local function Setup()
    -- Bartender4/Dominos (or the switch) take over: no mUI bars at all (Core/OtherAddons.lua)
    if ns.ModuleOn and not ns.ModuleOn("actionBarModule") then return end
    HideBlizzard()
    local gap = GAP_PIXELS * ns.PixelSize()
    -- Stacked (healer or chosen): main bar as one row of 12 at extra-bar size (bottom, above Alt/Shift)
    local healer = ns.StackedBars()
    local noClassBar = ns.LayoutFlag("healerBars") -- no Forever healer has a class bar
    if healer then
        BARS[1].cols, BARS[1].size = 12, SIZE
    end

    for _, def in ipairs(BARS) do bars[#bars + 1] = CreateBar(def) end
    -- remove Blizzard's golden flyout rail behind the buttons (exists only after the first button)
    local flyout = LAB:GetSpellFlyoutFrame()
    if flyout and flyout.Background then flyout.Background:SetAlpha(0) end
    local main, shift, alt, right, inner, third, leftBlock, rightBlock = unpack(bars)

    -- Positions from screen size - rerun on size/scale changes
    ns.OnLayout(function()
        local halfW, halfH = UIParent:GetWidth() / 2, UIParent:GetHeight() / 2
        local margin = ns.Snap(ns.SCREEN_MARGIN)
        local bottom = ns.Snap(ns.BottomMargin()) -- room for the info bar below the bottom rows
        local size, barGap = ns.Snap(SIZE), GAP_PIXELS * ns.PixelSize()
        local classBar = ns.layoutFrames.classpower
        if healer then
            -- bottom three rows: Shift, Alt, main bar (see below); class bar above the group
            Place(main, "bar1", "BOTTOM", 0, -halfH + bottom + 2 * (size + barGap))
            if classBar and noClassBar then
                classBar:SetAlpha(0)
            elseif classBar then
                -- stacked without healer: class bar stays above the unit frames (like centered layout)
                local player = ns.frames and ns.frames.player
                local top = player and player:GetTop() and (player:GetTop() - halfH) or -ns.Snap(ns.FRAME_TOP_Y)
                classBar:SetAlpha(1)
                ns.PlaceFromCenter(classBar, "BOTTOM", 0, top + ns.Snap(12))
            end
        else
            -- main bar centered, top edge level with the player frame
            local player = ns.frames and ns.frames.player
            local mainTop = player and player:GetTop() and (player:GetTop() - halfH) or -ns.Snap(ns.FRAME_TOP_Y)
            Place(main, "bar1", "TOP", 0, mainTop)
            -- class bar above it with a gap
            if classBar then
                classBar:SetAlpha(1)
                ns.PlaceFromCenter(classBar, "BOTTOM", 0, main:GetTop() - halfH + ns.Snap(12))
            end
        end
        -- bottom: Shift at the very bottom, Alt above it
        Place(shift, "bar2", "BOTTOM", 0, -halfH + bottom)
        Place(alt, "bar3", "BOTTOM", 0, -halfH + bottom + size + barGap)
        -- right: first bar at the edge, second inside next to it (vertically centered)
        Place(right, "bar4", "RIGHT", halfW - margin, 0)
        Place(inner, "bar5", "RIGHT", halfW - margin - size - barGap, 0)
        -- extra bars: third vertical on the right; at the bottom a 6 x 2 block left and right of
        -- the 12-button rows, bottom-aligned
        Place(third, "bar6", "RIGHT", halfW - margin - 2 * (size + barGap), 0)
        local sideGap = ns.Snap(12)
        local half = ns.WidestBottomBar():GetWidth() / 2
        Place(leftBlock, "bar7", "BOTTOMRIGHT", -half - sideGap, -halfH + bottom)
        Place(rightBlock, "bar8", "BOTTOMLEFT", half + sideGap, -halfH + bottom)
    end)

    -- pet bar below the pet frame, same width
    local pet = ns.smallFrames and ns.smallFrames.pet
    if PetActionBar and pet and ns.FrameWidth then
        local petSize = (ns.FrameWidth() - 9 * gap) / 10
        AdoptBlizzardBar(PetActionBar, petHolder, "PetActionButton", 10, 10, petSize, "petbar")
        -- clear of the pet frame's deep shell (4 lines + 2 units band)
        local shell = 4 * ns.PixelSize() + ns.Snap(2)
        petHolder:SetPoint("TOPLEFT", pet, "BOTTOMLEFT", 0, -(gap + shell))
        -- buttons are rounded to whole pixels, so the row ends up a few pixels off the pet frame width;
        -- match the frame to the row so both end flush
        ns.AfterCombat(function() pet:SetWidth(petHolder:GetWidth()) end)
        ns.layoutFrames.petbar = petHolder
        framesByKey.petbar = petHolder
    end

    -- stance bar above the Alt bar, one button in from the left, grows right (default: mouseover)
    if StanceBar then
        AdoptBlizzardBar(StanceBar, stanceHolder, "StanceButton", 10, 10, SMALL_SIZE, "stancebar")
        if healer then
            -- healer: left of the bottom rows, level with the main bar (cast bar sits above)
            stanceHolder:SetPoint("BOTTOMRIGHT", main, "BOTTOMLEFT", -ns.Snap(12), 0)
        else
            -- one button in from the bar's left end: clear of the end cap's paws
            stanceHolder:SetPoint("BOTTOMLEFT", alt, "TOPLEFT", ns.Snap(SIZE) + gap, gap)
        end
        ns.layoutFrames.stancebar = stanceHolder
        framesByKey.stancebar = stanceHolder
        -- Blizzard hides its whole bar when a class has no forms (hunter) and never touches the buttons
        -- then; ours sit in our holder, so unused ones are hidden here (out of combat: secure buttons).
        -- Blizzard shows the needed ones again on its own update.
        local function HideUnusedStances()
            if InCombatLockdown() then return ns.AfterCombat(HideUnusedStances) end
            local count = StanceBar:IsShown() and GetNumShapeshiftForms() or 0
            for i, button in ipairs(adopted.stancebar or {}) do
                if i > count and button:IsShown() then button:Hide() end
            end
            if ns.PlaceTotemBar then ns.PlaceTotemBar(count) end
        end
        local function QueueStances() ns.After("Timer ActionBars.lua:1029", 0, HideUnusedStances) end -- after Blizzard's handler
        for _, event in ipairs({ "UPDATE_SHAPESHIFT_FORMS", "PLAYER_ENTERING_WORLD", "UPDATE_BONUS_ACTIONBAR",
            "ACTIONBAR_HIDEGRID", "PLAYER_REGEN_ENABLED" }) do
            ns:On(event, "ActionBars.lua:1032", QueueStances)
        end
        HideUnusedStances()
    end

    -- Totem bar (shaman): Blizzard's whole block (call spell, 4 slots, recall, flyout) moves into our
    -- holder at the stance bar's spot and follows the stance bar setting. Blizzard re-anchors its parts
    -- to GetParent(), so its own layout keeps working in the holder. The bar itself is an Edit Mode
    -- system (see pet/stance above): it stays in place, invisible and click-through.
    local totemBar = MultiCastActionBarFrame
    if totemBar and MultiCastSummonSpellButton then
        local width, height = totemBar:GetSize()
        totemHolder:SetSize(width, height)
        local parts = { MultiCastSummonSpellButton, MultiCastRecallSpellButton, MultiCastFlyoutFrame }
        for i = 1, 4 do parts[#parts + 1] = _G["MultiCastSlotButton" .. i] end
        for i = 1, 3 do parts[#parts + 1] = _G["MultiCastActionPage" .. i] end
        -- Blizzard only hides the bar itself (no totems known, other classes), its buttons stay shown:
        -- they sit in an inner frame that is shown exactly when Blizzard's bar is
        local inner = CreateFrame("Frame", nil, totemHolder)
        inner:SetAllPoints()
        local function SyncShown()
            if InCombatLockdown() then return ns.AfterCombat(SyncShown) end
            inner:SetShown(totemBar:IsShown())
        end
        hooksecurefunc(totemBar, "SetShown", SyncShown)
        hooksecurefunc(totemBar, "Show", SyncShown)
        hooksecurefunc(totemBar, "Hide", SyncShown)
        SyncShown()
        for _, part in ipairs(parts) do part:SetParent(inner) end
        -- XML anchors still point at Blizzard's bar: same offsets, now on the holder
        -- (as MultiCastSummonSpellButton_Update does; the recall button follows the slots)
        MultiCastSummonSpellButton:SetPoint("BOTTOMLEFT", inner, "BOTTOMLEFT", 3, 3)
        local x = MultiCastSummonSpellButton:IsShown() and MultiCastSummonSpellButton:GetWidth() + 8 + 3 or 3
        for i = 1, 3 do _G["MultiCastActionPage" .. i]:SetPoint("BOTTOMLEFT", inner, "BOTTOMLEFT", x, 3) end
        MultiCastSlotButton1:SetPoint("BOTTOMLEFT", inner, "BOTTOMLEFT", x, 3)
        MultiCastFlyoutFrame:SetPoint("BOTTOM", inner, "BOTTOM", 0, 0)
        totemBar:SetAlpha(0)
        totemBar:EnableMouse(false)
        -- Blizzard's buttons sit 3 units in from the bar's edge: pull the holder out by that, so
        -- the first button starts where the first stance button does. Classes with forms: right of them.
        function ns.PlaceTotemBar(forms)
            if InCombatLockdown() then return ns.AfterCombat(function() ns.PlaceTotemBar(forms) end) end
            totemHolder:ClearAllPoints()
            if healer then
                totemHolder:SetPoint("BOTTOMRIGHT", main, "BOTTOMLEFT", -ns.Snap(12), -3)
            else
                local offset = (forms or 0) > 0 and forms * (ns.Snap(SMALL_SIZE) + gap) + ns.Snap(12) or 0
                totemHolder:SetPoint("BOTTOMLEFT", stanceHolder, "BOTTOMLEFT", offset - 3, -3)
            end
        end
        ns.PlaceTotemBar(StanceBar and StanceBar:IsShown() and GetNumShapeshiftForms() or 0)
        ns.layoutFrames.totembar = totemHolder
        framesByKey.totembar = totemHolder
    end

    -- Leave vehicle / land early: own button right of the main bar. Blizzard's button is an Edit Mode
    -- system that Blizzard re-anchors in the same frame it shows it; moving it back without a hook
    -- made it twitch, a hook taints Blizzard's bar layout. Blizzard's stays invisible and parked.
    local leave = MainMenuBarVehicleLeaveButton
    if leave then
        leave:SetAlpha(0)
        leave:EnableMouse(false)
        ns.KeepPlaced(function() return leave:GetParent() == hidden end, function() leave:SetParent(hidden) end)
    end
    local land = CreateFrame("Button", "MeredanUIVehicleLeaveButton", UIParent)
    local size = ns.Snap(ns.MAIN_BAR.size or SIZE)
    land:SetSize(size, size)
    land:SetPoint("LEFT", main, "RIGHT", gap, 0)
    land:SetFrameStrata("MEDIUM")
    land:RegisterForClicks("AnyUp")
    ns.AddSlotBackground(land)
    ns.AddItemFrame(land)
    local pushed = land:CreateTexture(nil, "ARTWORK", nil, 2)
    pushed:SetAllPoints()
    pushed:SetColorTexture(1, 1, 1, 0.25)
    land:SetPushedTexture(pushed)
    local highlight = land:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.15)
    -- the icon turns accent while the landing request is pending (like Blizzard disabling its button)
    local icon = ns.UI.Icon(land, "Landing", math.floor(size * 0.6))
    icon:SetPoint("CENTER")
    local pending = false
    -- same rule as Blizzard's button (MainMenuBarVehicleLeaveButtonMixin:CanExitVehicle)
    local function CanLeave()
        return CanExitVehicle() and (not ActionBarController_GetCurrentActionBarState
            or ActionBarController_GetCurrentActionBarState() == LE_ACTIONBAR_STATE_MAIN)
    end
    local function UpdateLand()
        local show = CanLeave()
        if not show then pending = false end
        land:SetShown(show)
        icon:SetVertexColor(unpack(pending and ns.UI.ACCENT or ns.UI.TEXT))
    end
    ns.SetScript(land, "OnClick", "OnClick ActionBars.lua:1114", function()
        if pending then return end
        if UnitOnTaxi("player") then
            TaxiRequestEarlyLanding()
            pending = true
            UpdateLand()
        else
            VehicleExit()
        end
    end)
    ns.SetScript(land, "OnEnter", "OnEnter ActionBars.lua:1124", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if UnitOnTaxi("player") then
            GameTooltip_SetTitle(GameTooltip, TAXI_CANCEL)
            GameTooltip:AddLine(TAXI_CANCEL_DESCRIPTION, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
        else
            GameTooltip_SetTitle(GameTooltip, VEHICLE_LEAVE or LEAVE_VEHICLE)
        end
        GameTooltip:Show()
    end)
    ns.SetScript(land, "OnLeave", "OnLeave ActionBars.lua:1134", GameTooltip_Hide)
    -- Blizzard's events for its button, plus taxi start/end; state settles after the event
    local function QueueLand() ns.After("Timer ActionBars.lua:1136", 0, UpdateLand) end
    for _, event in ipairs({ "UPDATE_BONUS_ACTIONBAR", "UPDATE_MULTI_CAST_ACTIONBAR", "UNIT_ENTERED_VEHICLE",
        "UNIT_EXITED_VEHICLE", "VEHICLE_UPDATE", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
        "UPDATE_OVERRIDE_ACTIONBAR", "PLAYER_ENTERING_WORLD" }) do
        ns:On(event, "ActionBars.lua:1140", QueueLand)
    end
    UpdateLand()

    UpdateBindings()
    ns.ApplyActionBarVisibility()
    ns.ApplyActionBarTexts() -- pet/stance buttons per setting
    SkinExtraButtons()
end

ns:On("UPDATE_BINDINGS", "ActionBars.lua:1150", UpdateBindings)
ns:On("CVAR_UPDATE", "ActionBars.lua:1151", function(_, name) if name == "ActionButtonUseKeyHeldSpell" then UpdateBindings() end end)
-- Mouseover healing: Blizzard's toggle (Options > Combat) follows the mUI setting
function ns.ApplyMouseoverCast()
    if GetCVar("enableMouseoverCast") == nil then return end
    SetCVar("enableMouseoverCast", ns.db.mouseoverHeal and "1" or "0")
end

ns:On("PLAYER_LOGIN", "ActionBars.lua:1158", function()
    if ns.db.mouseoverHeal then ns.ApplyMouseoverCast() end -- off: don't override Blizzard's own choice
    -- Cooldown numbers are part of the mUI look: keep Blizzard's toggle on.
    ns.LookCVar("countdownForCooldowns", "1")
    -- Right at login (oUF has built its frames by then): after a /reload in combat the lockdown only
    -- applies after loading - a later timer would leave the bars missing until combat ends.
    ns.AfterCombat(Setup)
end)
