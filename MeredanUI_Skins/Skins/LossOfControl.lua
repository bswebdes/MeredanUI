-- Loss of control alert (stunned, feared, silenced …) in the mUI look (WoW Forever).
--
-- Blizzard's LossOfControlFrame keeps all logic: which effect, time left, cooldown swipe, the
-- Edit Mode position and its pop-in. It is an Edit Mode system, so nothing is hooked, moved or
-- resized there: its own art (red lines, dark band, icon) is only made invisible, its texts get the
-- mUI fonts. mUI draws a box behind it and its own icon in an item frame on a LOW-strata layer that
-- follows the frame's regions by anchors (Blizzard's icon animates on pop-in, ours stays still, so
-- the frame never slides). Switch: ns.db.lossOfControlSkin (Skins page, after a reload).
--
--   +-[icon]  Stunned ---------+   <- mUI box with the small rune frame
--   |  [    ]  0.3 seconds     |
--   +---------------------------+
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local PAD_X, PAD_Y = 10, 8
local ICON = 48 -- Blizzard's icon size (its resting size; the pop-in scales it briefly)

local function Enabled() return ns.IS_FOREVER and ns.db and ns.db.lossOfControlSkin ~= false end

-- Our visuals for any "alert" frame: box + icon. Used for Blizzard's frame and the preview.
-- texts = list of font strings whose right edges the box must cover
local function Build(anchorIcon, texts)
    local layer = CreateFrame("Frame", nil, UIParent)
    layer:SetFrameStrata("LOW") -- below Blizzard's MEDIUM frame: its texts and cooldown stay on top
    layer:SetFrameLevel(5)
    layer:Hide()
    local box = CreateFrame("Frame", nil, layer)
    box:SetFrameLevel(5)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.RuneFrame(box, { small = true })
    box:SetPoint("TOP", anchorIcon, "TOP", 0, PAD_Y)
    box:SetPoint("BOTTOM", anchorIcon, "BOTTOM", 0, -PAD_Y)
    box:SetPoint("LEFT", anchorIcon, "LEFT", -PAD_X, 0)
    -- icon in the mUI item frame at the icon's resting place
    local holder = CreateFrame("Frame", nil, layer)
    holder:SetFrameLevel(10)
    holder:SetAllPoints(anchorIcon)
    ns.AddSlotBackground(holder)
    ns.AddItemFrame(holder, nil, 2)
    layer.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, layer.icon, nil, 2)
    layer.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- The box reaches past the longest text (texts change width with the effect and the time).
    -- In combat Forever hands the alert's text out as a secret value: never read or compare the
    -- text, only the text edge, and only when that number is readable; otherwise a fixed width.
    local right = 0
    local FALLBACK = 230
    ns.SetOnUpdate(layer, "OnUpdate LossOfControl.lua:52", function()
        local edge
        for _, fs in ipairs(texts) do
            -- issecretvalue first: even a nil test on a secret errors
            local r = fs:IsVisible() and fs:GetRight()
            if not issecretvalue(r) and r and (not edge or r > edge) then edge = r end
        end
        local left = anchorIcon:GetLeft()
        local width = FALLBACK
        if edge and not issecretvalue(left) and left then width = math.floor(edge - left + PAD_X * 2 + 6 + 0.5) end
        if width ~= right then
            right = width
            box:SetWidth(width)
        end
    end)
    return layer
end

local function StyleText(fs, size, color, bold)
    local UI = ns.UI
    fs:SetFont(ns.FontFor(bold and "bold" or nil), ns.FontPx(size), "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetTextColor(unpack(color or UI.TEXT))
end

local function Skin()
    local frame = _G["LossOfControlFrame"]
    if not frame or frame.muiSkinned then return end
    frame.muiSkinned = true
    local UI = ns.UI
    -- Blizzard's art invisible (alpha only: its pop-in animation scales, never fades them)
    for _, key in ipairs({ "blackBg", "RedLineTop", "RedLineBottom", "Icon" }) do
        if frame[key] then frame[key]:SetAlpha(0) end
    end
    StyleText(frame.AbilityName, 22, UI.HEADING, true)
    StyleText(frame.TimeLeft.NumberText, 20, UI.TEXT)
    StyleText(frame.TimeLeft.SecondsText, 20, UI.TEXT)
    local layer = Build(frame.Icon, { frame.AbilityName, frame.TimeLeft.SecondsText })
    -- shown, hidden and faded with Blizzard's frame; the icon follows Blizzard's icon texture
    local function Sync()
        layer:SetShown(frame:IsShown())
        layer:SetAlpha(frame:GetAlpha())
        layer.icon:SetTexture(frame.Icon:GetTexture()) -- a secret texture may be passed on, not compared
    end
    ns.HookScript(frame, "OnShow", "OnShow LossOfControl.lua:97", Sync)
    ns.HookScript(frame, "OnHide", "OnHide LossOfControl.lua:98", function() layer:Hide() end)
    ns.HookOnUpdate(layer, "OnUpdate LossOfControl.lua:99", function()
        layer:SetAlpha(frame:GetAlpha())
        local texture = frame.Icon:GetTexture()
        if issecretvalue(texture) then
            layer.icon:SetTexture(texture) -- secret: pass it on every frame, never compare
        elseif texture ~= layer.texture then
            layer.texture = texture
            layer.icon:SetTexture(texture)
        end
    end)
    Sync()
end

ns:On("PLAYER_LOGIN", "LossOfControl.lua:112", function()
    if Enabled() then Skin() end
end)

-- Preview (/mui t): the same look with sample text where Blizzard's frame sits ---------------------

local preview
local function Preview()
    if preview then return preview end
    local UI = ns.UI
    local frame = _G["LossOfControlFrame"]
    local anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(256, 58)
    if frame then anchor:SetPoint("CENTER", frame, "CENTER") else anchor:SetPoint("CENTER", 0, 120) end
    local icon = anchor:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ICON, ICON)
    icon:SetPoint("CENTER", -60, 0)
    icon:SetAlpha(0)
    local name = anchor:CreateFontString(nil, "OVERLAY")
    StyleText(name, 22, UI.HEADING, true)
    name:SetPoint("BOTTOMLEFT", icon, "RIGHT", 10, 1)
    name:SetText(LOSS_OF_CONTROL_DISPLAY_STUN or L["Stunned"])
    local time = anchor:CreateFontString(nil, "OVERLAY")
    StyleText(time, 20, UI.TEXT)
    time:SetPoint("TOPLEFT", icon, "RIGHT", 10, -3)
    time:SetText(("4.2 %s"):format(LOSS_OF_CONTROL_SECONDS or L["seconds"]))
    local layer = Build(icon, { name, time })
    layer.icon:SetTexture(135860) -- Blizzard's stun icon (its own Edit Mode sample)
    -- texts above the box: their own frame on top of the layer
    local textLayer = CreateFrame("Frame", nil, layer)
    textLayer:SetFrameLevel(20)
    name:SetParent(textLayer)
    time:SetParent(textLayer)
    preview = { anchor = anchor, layer = layer }
    anchor:Hide()
    return preview
end

ns.LossOfControlDemo = {
    Start = function()
        if not Enabled() then return end
        local p = Preview()
        p.anchor:Show()
        p.layer:Show()
    end,
    Stop = function()
        if not preview then return end
        preview.anchor:Hide()
        preview.layer:Hide()
    end,
    IsActive = function() return preview and preview.layer:IsShown() or false end,
}
