-- RareScanner's alert ("rare found") in the toast look, at the top of the toast column (#125).
-- Only the look and the place change: the button stays RareScanner's own secure button, so
-- "click to target" works as before, also in combat. Nothing of its logic is touched.
-- Placed like the buff button (UnitFrames/BuffHelper.lua): anchored to UIParent at the toast
-- holder's position, re-placed out of combat only (a secure button can't move in combat).
local _, ns = ...

local NAME = "RARESCANNER_BUTTON"
-- textures of RareScanner's backdrop (BackdropTemplate): hidden, mUI's frame replaces them
local BACKDROP = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center" }

local button

local function Enabled() return ns.db and ns.db.toasts ~= false end

-- Own height in UIParent units plus the gap: toasts start below it while it shows
local function ReserveHeight()
    local scale = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return button:GetHeight() * scale + ns.Snap(ns.TOAST_GAP)
end

local function UpdateReserve()
    if not ns.SetToastReserve then return end
    ns.SetToastReserve("rarescanner", (button:IsShown() and Enabled()) and ReserveHeight() or 0)
end

-- Toast width, and below the queue entry and the buff button. RareScanner ignores the UI scale and
-- keeps its own (its "scale" setting), so pixels are converted with both scales.
local function Place()
    if not button or not Enabled() or InCombatLockdown() then return end
    local holder = ns.ToastHolder
    if not (holder and holder:GetLeft()) then return end
    local own, ui = button:GetEffectiveScale(), UIParent:GetEffectiveScale()
    button:SetWidth(ns.Snap(ns.TOAST_WIDTH) * ui / own)
    local above = (ns.ToastReserveOf("queue") or 0) + (ns.ToastReserveOf("buff") or 0)
    local hs = holder:GetEffectiveScale()
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", holder:GetLeft() * hs / own,
        (holder:GetTop() - above) * hs / own)
    -- the 3D miniature sat above the button (off screen at the top of the column): beside it now
    if button.ModelView then
        button.ModelView:ClearAllPoints()
        button.ModelView:SetPoint("TOPLEFT", button, "TOPRIGHT", ns.Snap(8), 0)
    end
end

local function Style()
    local UI = ns.UI
    local normal = button:GetNormalTexture()
    if normal then normal:SetAlpha(0) end -- parchment
    for _, key in ipairs(BACKDROP) do
        if button[key] then button[key]:SetAlpha(0) end
    end
    for _, region in ipairs({ button:GetRegions() }) do
        if region:IsObjectType("Texture") and region:GetDrawLayer() == "BORDER" then
            region:SetAlpha(0) -- title band
        elseif region:IsObjectType("FontString") and region ~= button.Title then
            region:SetFont(ns.STYLE.font, ns.FontPx(region == button.Description_text and 11 or 9), "")
            region:SetShadowOffset(1, -1)
            region:SetShadowColor(0, 0, 0, 1)
        end
    end
    local bg = button:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.RuneFrame(button, { small = true })
    if button.Title then
        button.Title:SetFont(ns.FontFor and ns.FontFor("display") or ns.STYLE.font, ns.FontPx(12), "")
        button.Title:SetTextColor(unpack(UI.HEADING))
    end
    if button.CloseButton and ns.SkinKit then ns.SkinKit.IconButton(button.CloseButton, "Close", 16) end
end

local function Setup()
    button = _G[NAME]
    if not button or button.muiToast then return end
    if InCombatLockdown() then return ns.AfterCombat(Setup) end
    button.muiToast = true
    Style()
    button:HookScript("OnShow", UpdateReserve)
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
