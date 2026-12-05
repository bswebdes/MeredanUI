-- RareScanner's alert ("rare found") in the toast look, at the top of the toast column (#125).
-- Only the look and the place change: the button stays RareScanner's own secure button, so
-- "click to target" works as before, also in combat. Nothing of its logic is touched.
-- Placed like the buff button (UnitFrames/BuffHelper.lua): anchored to UIParent at the toast
-- holder's position, re-placed out of combat only (a secure button can't move in combat).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
-- integration: only while RareScanner itself is loaded (OptionalDeps loads it first), else stay asleep
if not C_AddOns.IsAddOnLoaded("RareScanner") then return end
ns.RegisterModule("RareScanner") -- module MeredanUI_RareScanner

local NAME = "RARESCANNER_BUTTON"
-- textures of RareScanner's backdrop (BackdropTemplate): hidden, mUI's frame replaces them
local BACKDROP = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center" }

local button

-- needs mUI's toasts (Toasts module) for the column and the look
local function Enabled() return ns.db and ns.db.toasts ~= false and ns.ModuleLoaded("Toasts") end

-- Own height in UIParent units plus the gap: toasts start below it while it shows
local function ReserveHeight()
    local scale = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return button:GetHeight() * scale + ns.Snap(ns.TOAST_GAP)
end

local function UpdateReserve()
    if not ns.SetToastReserve then return end
    ns.SetToastReserve("rarescanner", (button:IsShown() and Enabled()) and ReserveHeight() or 0)
end

-- RareScanner ignores the UI scale and uses its own ("scale" setting): frame, fonts and X came out
-- bigger than the other toasts. In the toast column it takes the UI's scale, like every toast.
local function MatchScale()
    local ui = UIParent:GetEffectiveScale()
    if math.abs(button:GetScale() - ui) > 0.001 then button:SetScale(ui) end
end

-- Toast size, and below the queue entry and the buff button
local function Place() -- mui:needs Toasts
    if not button or not Enabled() or InCombatLockdown() then return end
    local holder = ns.ToastHolder
    if not (holder and holder:GetLeft()) then return end
    MatchScale()
    button:SetSize(ns.Snap(ns.TOAST_WIDTH), ns.Snap(ns.TOAST_HEIGHT))
    local above = (ns.ToastReserveOf("queue") or 0) + (ns.ToastReserveOf("buff") or 0)
    -- same scale as the holder now: its coordinates fit directly (not anchored to the holder: a
    -- secure button anchored to a frame that moves in combat would block it)
    local x, y = holder:GetLeft(), holder:GetTop() - above
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    -- the 3D miniature sat above the button (off screen at the top of the column): beside it now
    if button.ModelView then
        button.ModelView:ClearAllPoints()
        button.ModelView:SetPoint("TOPLEFT", button, "TOPRIGHT", ns.Snap(8), 0)
    end
end

-- Kind of find (rare, treasure, event) as the toast's icon: RareScanner's own vignette atlas
local function UpdateIcon()
    local icon = button.muiIcon
    if not icon then return end
    local atlas = button.atlasName
    if type(atlas) == "string" and C_Texture.GetAtlasInfo(atlas) then
        icon.tex:SetAtlas(atlas)
    else
        icon.tex:SetAtlas("VignetteKill")
    end
end

-- Built like a toast (Toasts/Toasts.lua): icon left, title in Cinzel at the top, the text below it,
-- the close X top right, shown while hovered (like the toasts; right-click closes as well)
local function Style() -- mui:needs Toasts
    local UI = ns.UI
    MatchScale() -- sizes below are toast sizes in UI units
    local U = ns.Snap
    local normal = button:GetNormalTexture()
    if normal then normal:SetAlpha(0) end -- parchment
    for _, key in ipairs(BACKDROP) do
        if button[key] then button[key]:SetAlpha(0) end
    end
    for _, region in ipairs({ button:GetRegions() }) do
        if region:IsObjectType("Texture") and region:GetDrawLayer() == "BORDER" then
            region:SetAlpha(0) -- title band
        elseif region:IsObjectType("FontString") and region ~= button.Title and region ~= button.Description_text then
            region:SetAlpha(0) -- RareScanner's tiny extra line under the band
        end
    end
    local bg = button:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.RuneFrame(button, { small = true })
    -- hover: a soft accent glow from the left (it's a button: click targets the rare) instead of
    -- RareScanner's light grey backdrop edge, which it sets on enter and we keep invisible
    local glow = button:CreateTexture(nil, "BACKGROUND", nil, -7)
    glow:SetAllPoints()
    glow:SetColorTexture(1, 1, 1, 1)
    local a = UI.ACCENT
    glow:SetGradient("HORIZONTAL", CreateColor(a[1], a[2], a[3], 0.30), CreateColor(a[1], a[2], a[3], 0.04))
    glow:Hide()
    local function ShowClose(on)
        if button.CloseButton then button.CloseButton:SetAlpha(on and 1 or 0) end
    end
    button:HookScript("OnEnter", function(self)
        glow:Show()
        ShowClose(true)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0, 0, 0, 0) end
    end)
    local function Leave()
        if button:IsMouseOver() then return end -- moved onto the X or another child
        glow:Hide()
        ShowClose(false)
    end
    if button.CloseButton then button.CloseButton:HookScript("OnLeave", Leave) end
    button:HookScript("OnLeave", function(self)
        Leave()
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0, 0, 0, 0) end
    end)

    local size = ns.Snap(ns.TOAST_HEIGHT - 8)
    local icon = CreateFrame("Frame", nil, button)
    icon:SetSize(U(size), U(size))
    icon:SetPoint("TOPLEFT", U(4), -U(4))
    ns.AddSlotBackground(icon)
    ns.AddItemFrame(icon, nil, 2)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetPoint("TOPLEFT", U(4), -U(4))
    icon.tex:SetPoint("BOTTOMRIGHT", -U(4), U(4))
    button.muiIcon = icon

    if button.CloseButton then
        if ns.SkinKit then ns.SkinKit.IconButton(button.CloseButton, "Close", 16) end
        button.CloseButton:ClearAllPoints()
        button.CloseButton:SetSize(U(18), U(18))
        button.CloseButton:SetPoint("TOPRIGHT", -U(4), -U(4))
        button.CloseButton:SetAlpha(0)
    end
    -- filter / unfilter (stop icon): left of the X instead of on the icon
    for _, key in ipairs({ "FilterEntityButton", "UnFilterEntityButton" }) do
        local b = button[key]
        if b then
            b:ClearAllPoints()
            b:SetPoint("RIGHT", button.CloseButton or button, "LEFT", -U(2), 0)
        end
    end

    local title = button.Title
    if title then
        title:SetFont(ns.FontFor("display"), ns.FontPx(10), "")
        title:SetTextColor(unpack(UI.HEADING))
        title:SetJustifyH("LEFT")
        title:SetNonSpaceWrap(false)
        title:SetWordWrap(false)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", icon, "TOPRIGHT", U(8), -1)
        title:SetPoint("RIGHT", button, "RIGHT", -U(44), 0)
    end
    local text = button.Description_text
    if text then
        ns.StyleToastText(text)
        text:SetMaxLines(1)
        text:ClearAllPoints()
        text:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", U(8), 1)
        text:SetPoint("RIGHT", button, "RIGHT", -U(8), 0)
    end
end

local function Setup()
    button = _G[NAME]
    if not button or button.muiToast then return end
    if InCombatLockdown() then return ns.AfterCombat(Setup) end
    button.muiToast = true
    Style()
    button:HookScript("OnShow", function()
        UpdateIcon()
        Place() -- RareScanner may have set its own place again (out of combat only)
        UpdateReserve()
    end)
    button:HookScript("OnHide", UpdateReserve)
    -- RareScanner restores its saved place at PLAYER_LOGIN; ours comes after it
    C_Timer.After(1, Place)
    if ns.OnToastReserve then ns.OnToastReserve(Place) end
    if ns.ToastHolder then hooksecurefunc(ns.ToastHolder, "SetPoint", Place) end
    ns:On("PLAYER_REGEN_ENABLED", Place)
    ns:On("UI_SCALE_CHANGED", function() C_Timer.After(0, Place) end)
    UpdateReserve()
end

ns:On("PLAYER_LOGIN", function()
    if not Enabled() then return end
    if C_AddOns.IsAddOnLoaded("RareScanner") then
        Setup()
    else
        EventUtil.ContinueOnAddOnLoaded("RareScanner", Setup)
    end
end)
