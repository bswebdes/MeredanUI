-- Confirmation dialogs (StaticPopup1-4) in mUI style: "Destroy item?", timed trades, group invites ...
-- No replacement frames possible - the buttons partly trigger protected actions (resurrect, bind
-- item ...). So visuals only: Blizzard's border/background hidden, our background with a Surf Green
-- edge underneath, flat buttons, edit box and timer bar. Nothing is written to Blizzard's tables,
-- only textures/fonts plus HookScript/hooksecurefunc - keeps everything taint-free.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local WHITE = "Interface\\Buttons\\WHITE8X8"
local skinned = {} -- frame -> true (don't store as a field on Blizzard's frame)

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.skinDialogs ~= false
end

-- flat button: Blizzard's art hidden, background + 1 px border underneath, brightens on hover
local function SkinButton(button) ns.SkinKit.Button(button) end -- rune look (Skins/Kit.lua)

local function SkinCloseButton(button)
    if not button or skinned[button] then return end
    skinned[button] = true
    local UI = ns.UI
    for _, texture in ipairs({ button:GetNormalTexture(), button:GetPushedTexture(), button:GetDisabledTexture(),
        button:GetHighlightTexture() }) do
        if texture then texture:SetAlpha(0) end
    end
    local bg = button:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", -4, 4)
    bg:SetColorTexture(unpack(UI.FIELD))
    local icon = UI.Icon(button, "Close", 14)
    icon:SetPoint("CENTER")
    ns.HookScript(button, "OnEnter", "OnEnter Dialogs.lua:33", function() icon:SetVertexColor(unpack(UI.ACCENT)) end)
    ns.HookScript(button, "OnLeave", "OnLeave Dialogs.lua:34", function() icon:SetVertexColor(unpack(UI.TEXT)) end)
end

-- sunk field (groove) with an accent outline on focus (Skins/Kit.lua)
local function SkinEditBox(editBox)
    if not editBox or skinned[editBox] then return end
    skinned[editBox] = true
    ns.SkinKit.EditField(editBox, 0, 0, 0, 0)
end

-- Timer bar (e.g. trades): Blizzard's border removed, flat Surf Green bar
local function SkinProgressBar(popup)
    local border, fill = popup.ProgressBarBorder, popup.ProgressBarFill
    if not (border and fill) or skinned[border] then return end
    skinned[border] = true
    local UI = ns.UI
    border:SetAlpha(0)
    fill:SetTexture(ns.STYLE.barTexture or WHITE)
    fill:SetVertexColor(unpack(UI.ACCENT))
    local back = CreateFrame("Frame", nil, popup)
    back:SetPoint("TOPLEFT", border, "TOPLEFT", 4, -4)
    back:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -4, 4)
    back:SetFrameLevel(popup:GetFrameLevel())
    local bg = back:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.04, 0.05, ns.PanelAlpha(1))
    ns.AddBorder(back)
    local function Sync() back:SetShown(border:IsShown()) end
    for _, method in ipairs({ "Show", "Hide", "SetShown" }) do ns.Hook("Hook Dialogs.lua:62", border, method, Sync) end
    Sync()
end

local function ApplyText(popup)
    for _, region in ipairs({ popup.Text, popup.ConfirmText, popup.SubText }) do
        if region then
            local _, size = region:GetFont()
            region:SetFont(ns.STYLE.font, math.max(math.floor((size or 13) + 0.5), 12), "")
        end
    end
end

-- StaticPopups are ResizeLayoutFrames: they size themselves around every shown child and region.
-- Our frame reaches beyond the edge, so each relayout (e.g. the logout countdown, every second)
-- would grow the popup further. Everything we add opts out of that layout.
local function Snapshot(frame)
    local set = {}
    for _, child in ipairs({ frame:GetChildren() }) do set[child] = true end
    for _, region in ipairs({ frame:GetRegions() }) do set[region] = true end
    return set
end

local function IgnoreNew(frame, before)
    for _, child in ipairs({ frame:GetChildren() }) do
        if not before[child] then child.ignoreInLayout = true end
    end
    for _, region in ipairs({ frame:GetRegions() }) do
        if not before[region] then region.ignoreInLayout = true end
    end
end

local function SkinPopup(popup)
    if not popup or skinned[popup] then return end
    skinned[popup] = true
    local before = Snapshot(popup)
    if popup.BG then popup.BG:SetAlpha(0) end -- Blizzard's border and background (atlas)
    local bg = popup:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    local c = ns.STYLE.panelColor
    bg:SetColorTexture(c[1], c[2], c[3], ns.WindowAlpha(0.96))
    ns.RuneFrame(popup, { small = true })
    local container = popup.ButtonContainer
    for _, button in ipairs(container and container.Buttons or {}) do SkinButton(button) end
    SkinButton(popup.ExtraButton)
    SkinCloseButton(popup.CloseButton)
    SkinEditBox(popup.EditBox)
    SkinProgressBar(popup)
    if popup.ItemFrame and popup.ItemFrame.NameFrame then popup.ItemFrame.NameFrame:SetAlpha(0) end
    IgnoreNew(popup, before)
    ns.HookScript(popup, "OnShow", "OnShow Dialogs.lua:112", ApplyText)
    -- Wider edit boxes: Blizzard's default (130 px) is too narrow for names and notes
    -- (e.g. "Add guild member"). Applied one frame after Blizzard's setup.
    ns.HookScript(popup, "OnShow", "OnShow Dialogs.lua:115", function(self)
        ns.After("Timer Dialogs.lua:116", 0, function()
            local edit = self.EditBox
            if self:IsShown() and edit and edit:IsShown() and edit:GetWidth() < 240 then
                edit:SetWidth(260)
                if self:GetWidth() < 300 then self:SetWidth(320) end
            end
        end)
    end)
    if popup:IsShown() then ApplyText(popup) end
end

-- Quantity dialog (buy more at a merchant, split a stack): Blizzard's money-frame art and NineSlice
-- border hidden (alpha only - Blizzard toggles the two backgrounds with Show/Hide), our panel, a
-- value field between the arrows, chevron arrows, flat buttons.
local function SkinStackSplit(frame)
    if not frame or skinned[frame] then return end
    skinned[frame] = true
    local UI = ns.UI
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:IsObjectType("Texture") then region:SetAlpha(0) end
    end
    for _, child in ipairs({ frame:GetChildren() }) do -- a NineSlice border frame, if any
        if child.TopLeftCorner or child.Center then child:SetAlpha(0) end
    end
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    local c = ns.STYLE.panelColor
    bg:SetColorTexture(c[1], c[2], c[3], ns.WindowAlpha(0.96))
    ns.RuneFrame(frame, { small = true })
    local left, right = frame.LeftButton, frame.RightButton
    if left and right then
        local field = CreateFrame("Frame", nil, frame)
        field:SetFrameLevel(frame:GetFrameLevel())
        field:SetPoint("LEFT", left, "RIGHT", 4, 0)
        field:SetPoint("RIGHT", right, "LEFT", -4, 0)
        field:SetHeight(22)
        local fbg = field:CreateTexture(nil, "BACKGROUND")
        fbg:SetAllPoints()
        fbg:SetColorTexture(unpack(UI.FIELD))
        ns.AddBorder(field)
        for _, pair in ipairs({ { left, -math.pi / 2 }, { right, math.pi / 2 } }) do
            local button, rotation = pair[1], pair[2]
            for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture" }) do
                local t = button[get](button)
                if t then
                    ns.SetIcon(t, "ChevronDown")
                    t:SetRotation(rotation)
                    t:SetVertexColor(unpack(get == "GetDisabledTexture" and UI.MUTED or UI.TEXT))
                    if get == "GetDisabledTexture" then t:SetAlpha(0.4) end
                end
            end
        end
    end
    -- OK with text, cancel as a red X (the German "Abbrechen" doesn't fit); both centred
    local okay, cancel = frame.OkayButton, frame.CancelButton
    SkinButton(okay)
    SkinButton(cancel)
    if okay and cancel then
        cancel:SetSize(24, 24)
        cancel:SetText("") -- hiding the label isn't enough: the highlight font shows it again on hover
        local x = cancel:CreateTexture(nil, "ARTWORK")
        ns.SetIcon(x, "Close")
        x:SetSize(14, 14)
        x:SetPoint("CENTER")
        local red = { 0.85, 0.35, 0.35 }
        x:SetVertexColor(unpack(red))
        ns.HookScript(cancel, "OnEnter", "OnEnter Dialogs.lua:182", function() x:SetVertexColor(1, 0.5, 0.5) end)
        ns.HookScript(cancel, "OnLeave", "OnLeave Dialogs.lua:183", function() x:SetVertexColor(unpack(red)) end)
        okay:SetSize(72, 24)
        local function Place()
            okay:ClearAllPoints()
            okay:SetPoint("BOTTOM", frame, "BOTTOM", -15, 12)
            cancel:ClearAllPoints()
            cancel:SetPoint("LEFT", okay, "RIGHT", 6, 0)
        end
        Place()
        -- Blizzard re-anchors both buttons for single/multi stack mode
        if frame.ChooseFrameType then ns.Hook("Hook Dialogs.lua:193", frame, "ChooseFrameType", Place) end
    end
end

ns:On("PLAYER_LOGIN", "Dialogs.lua:197", function()
    if not Enabled() then return end
    for i = 1, 4 do SkinPopup(_G["StaticPopup" .. i]) end
    SkinStackSplit(_G.StackSplitFrame)
end)
