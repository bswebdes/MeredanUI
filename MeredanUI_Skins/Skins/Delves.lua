-- Delve entrance (DelvesDifficultyPickerFrame, Retail) in mUI style. Not rebuilt: tier choice, rewards,
-- affixes and entering stay Blizzard's. Blizzard's picture of the delve stays as the background (it is
-- what makes the window), under a light veil; around it the mUI window frame.
--
--   +----------------------------------------------------------- [x]-+
--   |           DELVE                    | Ogre-driven               |
--   |      The Dark Path                 | The Twilight Blade ...    |
--   |      [ Tier 5            v ]       |                           |
--   |                                    | Loot chance:              |
--   |        Delve modifiers             | [#] Treasure seeker ...   |
--   |        [#] [#] [#]                 | [#] Bountiful coffer      |
--   |          [ Enter ]                 | [#] ...                   |
--   +----------------------------------------------------------------+
--
-- Visuals only: hide Blizzard's frame art, mUI frame, Kit buttons/dropdown, square affix icons with a
-- 1 px border, reward rows as item slots. No fields on Blizzard's tables beyond the skin markers.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local PAD = 18
local VEIL_ALPHA = 0.35

local skinned = setmetatable({}, { __mode = "k" })
local Kit = ns.SkinKit

local function Enabled()
    return ns.IS_RETAIL and ns.db and ns.db.delvesSkin ~= false
end

local function Once(object)
    if type(object) ~= "table" or skinned[object] then return false end
    if object.IsForbidden and object:IsForbidden() then return false end
    skinned[object] = true
    return true
end

local function Fade(region)
    if type(region) == "table" and region.SetAlpha then region:SetAlpha(0) end
end

-- Affix icon (UIWidgetBaseSpellTemplate): square, cropped, 1 px border instead of ring and round mask
local function SkinSpell(spell)
    if type(spell) ~= "table" or not spell.Icon then return end
    if Once(spell) then
        for _, mask in ipairs({ spell.IconMask, spell.CircleMask }) do
            if mask then spell.Icon:RemoveMaskTexture(mask) end
        end
        pcall(spell.Icon.SetTexCoord, spell.Icon, 0.08, 0.92, 0.08, 0.92)
        local border = CreateFrame("Frame", nil, spell)
        border:SetAllPoints(spell.Icon)
        ns.AddBorder(border, true)
    end
    Fade(spell.Border)       -- Blizzard resets the ring on every Setup
    Fade(spell.DebuffBorder)
end

local function SkinWidgets(container)
    for _, widget in pairs(container and container.widgetFrames or {}) do
        SkinSpell(widget.Spell)
        for spell in (widget.spellPool and widget.spellPool:EnumerateActive() or nop) do SkinSpell(spell) end
    end
    if container and container.ModifiersLabel then
        container.ModifiersLabel:SetTextColor(unpack(ns.UI.TEXT))
    end
end

-- Reward row (DelveRewardItemButtonTemplate / LargeItemButtonTemplate): item frame around the icon only
-- (the button is the whole row: a slot on it would stretch the icon over the name), flat name plate
local function SkinReward(button)
    if type(button) ~= "table" then return end
    local icon = button.Icon or button.icon
    if Once(button) and icon then
        local point, rel, relPoint, x, y = icon:GetPoint(1)
        local w, h = icon:GetSize()
        local holder = CreateFrame("Frame", nil, button)
        holder:SetFrameLevel(math.max(button:GetFrameLevel() - 1, 0))
        if point then holder:SetPoint(point, rel, relPoint, x, y) else holder:SetPoint("LEFT") end
        holder:SetSize(w, h)
        ns.AddSlotBackground(holder)
        ns.AddItemFrame(holder, nil, 2)
        ns.InsetItemIcon(holder, icon, nil, 2)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local plate = button:CreateTexture(nil, "BACKGROUND")
        plate:SetPoint("TOPLEFT", holder, "TOPRIGHT", 3, 0)
        plate:SetPoint("BOTTOMLEFT", holder, "BOTTOMRIGHT", 3, 0)
        plate:SetPoint("RIGHT", button, "RIGHT")
        plate:SetColorTexture(0.04, 0.035, 0.03, 0.6)
    end
    Fade(button.NameFrame)
    Fade(button.IconBorder) -- the name keeps the quality colour
end

local function HookScrollBox(box, fn)
    if type(box) ~= "table" or not box.ForEachFrame or not Once(box) then return end
    -- the list has no view until Blizzard fills it the first time (ForEachFrame would error)
    local function Each() if not box.GetView or box:GetView() then box:ForEachFrame(fn) end end
    if box.Update then ns.Hook("Hook Delves.lua:Rewards", box, "Update", Each) end
    Each()
end

local function SkinFrame(f)
    if not Once(f) then return end
    local UI = ns.UI
    -- Blizzard's inset and dialog border off, mUI window frame on; the delve picture stays behind
    Fade(f.Bg)
    Fade(f.NineSlice)
    if f.Border then f.Border:SetAlpha(0) end
    local veil = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    veil:SetAllPoints()
    veil:SetColorTexture(0.03, 0.025, 0.02, VEIL_ALPHA)
    ns.RuneFrame(f)

    if f.CloseButton then
        Kit.IconButton(f.CloseButton, "Close", 18)
        f.CloseButton:SetSize(34, 34)
        f.CloseButton:ClearAllPoints()
        f.CloseButton:SetPoint("TOPRIGHT", -(PAD - 4), -(PAD - 4))
    end
    Kit.Dropdown(f.Dropdown)
    Kit.Button(f.EnterDelveButton)
    if f.EnterDelveButton then f.EnterDelveButton:SetSize(150, 28) end

    if f.Title then
        local _, size = f.Title:GetFont()
        f.Title:SetFont(ns.DisplayFont(), math.max(size or 22, 22), "")
        f.Title:SetTextColor(unpack(UI.TEXT))
        f.Title:SetShadowOffset(1, -1)
    end
    if f.ScenarioLabel then
        f.ScenarioLabel:SetText((DELVE_LABEL or f.ScenarioLabel:GetText() or ""):upper())
        f.ScenarioLabel:SetTextColor(unpack(UI.MUTED))
    end
    if f.Description then f.Description:SetTextColor(unpack(UI.TEXT)) end

    local modifiers = f.DelveModifiersWidgetContainer
    if modifiers and modifiers.UpdateWidgetLayout then
        ns.Hook("Hook Delves.lua:Modifiers", modifiers, "UpdateWidgetLayout", SkinWidgets)
    end
    SkinWidgets(modifiers)

    local rewards = f.DelveRewardsContainerFrame
    if rewards then
        if rewards.RewardText then rewards.RewardText:SetTextColor(unpack(UI.TEXT)) end
        HookScrollBox(rewards.ScrollBox, SkinReward)
        if rewards.ScrollBar then Kit.ScrollBar(rewards.ScrollBar) end
    end
end

local function Setup()
    local f = _G.DelvesDifficultyPickerFrame
    if not f or not Enabled() then return end
    SkinFrame(f)
    -- the widgets and rewards are rebuilt per tier: skin again once Blizzard has filled them
    ns.HookScript(f, "OnShow", "OnShow Delves.lua", function()
        ns.After("Timer Delves.lua", 0, function() SkinWidgets(f.DelveModifiersWidgetContainer) end)
    end)
end

if C_AddOns.IsAddOnLoaded("Blizzard_DelvesDifficultyPicker") then
    ns:On("PLAYER_LOGIN", "Delves.lua:login", Setup)
else
    ns:On("ADDON_LOADED", "Delves.lua:loaded", function(_, name)
        if name == "Blizzard_DelvesDifficultyPicker" then Setup() end
    end)
end
