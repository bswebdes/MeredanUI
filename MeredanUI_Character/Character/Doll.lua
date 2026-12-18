-- Character tab: gear slots around the model on the left (item name, item level and enchant next
-- to each slot), four sub-views on the right (icons on top): stats, equipment sets, titles, pet.
--
--   [Head] Name       +-------+       Name [Hands]    [S][E][T][P]  Stats
--          Level      | Model |      Level            General ...
--   ...               +-------+         ...           resistances as color chips
--     [Main] Name   [Off] Name   [Ranged] Name   [Ammo]
--
-- Slots: left click/drag = pick up/equip (PickupInventoryItem), shift/ctrl click = link/dress up.
-- Right click "use" (on-use trinkets etc.): UseInventoryItem is protected, so a secure overlay
-- does it out of combat (see "Using gear" below).
-- In the sets view each slot has an arrow opening matching bag items to swap in.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L
local Char = ns.Char
local UI

local SLOT, SLOT_GAP = 40, 6
local LEFT_W = 580
local LABEL_W = 170      -- item text next to the side slots (over the model's edge)
local RIGHT_X = LEFT_W + 14
local SUB = 30

local LEFT_SLOTS = { "HEADSLOT", "NECKSLOT", "SHOULDERSLOT", "BACKSLOT", "CHESTSLOT", "SHIRTSLOT", "TABARDSLOT", "WRISTSLOT" }
local RIGHT_SLOTS = { "HANDSSLOT", "WAISTSLOT", "LEGSSLOT", "FEETSLOT", "FINGER0SLOT", "FINGER1SLOT", "TRINKET0SLOT", "TRINKET1SLOT" }
local BOTTOM_SLOTS = { "MAINHANDSLOT", "SECONDARYHANDSLOT", "RANGEDSLOT", "AMMOSLOT" }
local NO_LEVEL = { [INVSLOT_BODY or 4] = true, [INVSLOT_TABARD or 19] = true } -- shirt, tabard

local view
local slots = {}
local sub = "stats"
local selectedSet

local function IsHunterPet()
    local hasUI, isHunter = HasPetUI()
    return hasUI, isHunter
end

-- Slots ------------------------------------------------------------------------------------------

local function SlotTooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    if GetInventoryItemLink("player", button.slot) then
        GameTooltip:SetInventoryItem("player", button.slot)
    else
        GameTooltip:SetText(_G[button.slotName] or button.slotName, 1, 1, 1)
    end
    GameTooltip:Show()
end

local Flyout -- defined below

-- TEMP diagnostics (#233): where does the right click go?
local function UseLog(fmt, ...)
    if DevLog then DevLog("MeredanUI", ("[use] " .. fmt):format(...)) end
end
local function FocusNames()
    local names = {}
    for _, f in ipairs(GetMouseFoci and GetMouseFoci() or {}) do
        names[#names + 1] = (f.GetDebugName and f:GetDebugName() or tostring(f)) .. "@" .. tostring(f.GetFrameStrata and f:GetFrameStrata()) .. "/" .. tostring(f.GetFrameLevel and f:GetFrameLevel())
    end
    return table.concat(names, ", ")
end

local function SlotClick(self, mouse)
    if mouse == "RightButton" then UseLog("slot %s got the right click itself; foci: %s", tostring(self.slot), FocusNames()) end
    -- A spell awaiting an item target (lure, oil, enchant) is handled by the secure overlay
    if SpellIsTargeting() then return end
    local link = GetInventoryItemLink("player", self.slot)
    if link and HandleModifiedItemClick(link) then return end
    if mouse == "LeftButton" then PickupInventoryItem(self.slot) end
end

local function CreateSlot(parent, slotName, side)
    local slot, texture = C_PaperDollInfo.GetInventorySlotInfo(slotName)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(SLOT, SLOT)
    button.slot, button.slotName, button.emptyTexture, button.side = slot, slotName, texture, side
    ns.AddSlotBackground(button)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.border = ns.AddItemFrame(button)
    ns.InsetItemIcon(button, button.icon)
    -- cooldown swipe for on-use items, as on Blizzard's slots
    button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.cooldown:SetAllPoints(button.icon)
    button.count = ns.CreateText(button, 12, "RIGHT", "OUTLINE")
    button.count:SetPoint("BOTTOMRIGHT", -2, 2)
    local hover = button:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.12)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    ns.SetScript(button, "OnClick", "OnClick Doll.lua:71", SlotClick)
    ns.SetScript(button, "OnDragStart", "OnDragStart Doll.lua:78", function(self) PickupInventoryItem(self.slot) end)
    ns.SetScript(button, "OnReceiveDrag", "OnReceiveDrag Doll.lua:79", function(self) PickupInventoryItem(self.slot) end)
    ns.SetScript(button, "OnEnter", "OnEnter Doll.lua:80", SlotTooltip)
    ns.SetScript(button, "OnLeave", "OnLeave Doll.lua:81", function() GameTooltip:Hide() end)
    -- Swap button for the sets view (not for ammo): a thin strip along the full slot height
    -- (bottom row: width) so it is easy to hit
    if slotName ~= "AMMOSLOT" then
        local arrow = CreateFrame("Button", nil, parent)
        UI.Bevel(arrow)
        local icon = UI.Icon(arrow, "ChevronDown", 12, UI.ACCENT)
        icon:SetPoint("CENTER")
        if side == "left" then
            arrow:SetSize(11, SLOT)
            arrow:SetPoint("LEFT", button, "RIGHT", 2, 0)
            icon:SetRotation(math.pi / 2)
        elseif side == "right" then
            arrow:SetSize(11, SLOT)
            arrow:SetPoint("RIGHT", button, "LEFT", -2, 0)
            icon:SetRotation(-math.pi / 2)
        else
            arrow:SetSize(SLOT, 11)
            arrow:SetPoint("BOTTOM", button, "TOP", 0, 2)
            icon:SetRotation(math.pi)
        end
        ns.SetScript(arrow, "OnEnter", "OnEnter Doll.lua:102", function(self)
            self.muiBevel("hover")
            icon:SetVertexColor(1, 1, 1)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Swap item"], 1, 1, 1)
            GameTooltip:Show()
        end)
        ns.SetScript(arrow, "OnLeave", "OnLeave Doll.lua:109", function(self)
            self.muiBevel("normal")
            icon:SetVertexColor(unpack(UI.ACCENT))
            GameTooltip:Hide()
        end)
        ns.SetScript(arrow, "OnClick", "OnClick Doll.lua:114", function() Flyout(button) end)
        arrow:Hide()
        button.arrow = arrow
    end
    slots[#slots + 1] = button
    return button
end

local function UpdateCooldown(button)
    if not button.cooldown then return end
    if GetInventoryItemTexture("player", button.slot) then
        CooldownFrame_Set(button.cooldown, GetInventoryItemCooldown("player", button.slot))
    else
        CooldownFrame_Clear(button.cooldown)
    end
end

local function UpdateSlot(button)
    UpdateCooldown(button)
    local slot = button.slot
    local texture = GetInventoryItemTexture("player", slot)
    local quality = GetInventoryItemQuality("player", slot)
    if texture then
        button.icon:SetTexture(texture)
        button.icon:SetDesaturated(IsInventoryItemLocked(slot) and true or false)
        local broken = GetInventoryItemBroken("player", slot)
        button.icon:SetVertexColor(1, broken and 0.3 or 1, broken and 0.3 or 1)
        button.icon:SetAlpha(1)
    else
        button.icon:SetTexture(button.emptyTexture)
        button.icon:SetDesaturated(true)
        button.icon:SetVertexColor(1, 1, 1)
        button.icon:SetAlpha(0.35)
    end
    local r, g, b
    if texture and quality and quality > 1 then r, g, b = C_Item.GetItemQualityColor(quality) end
    ns.PaintItemEdges(button.border, r, g, b, 1) -- plain: material edge
    -- name, item level (same option as Upgrades/ItemLevels.lua) and enchant next to the slot
    local level
    if texture and ns.db.characterItemLevels ~= false and not NO_LEVEL[slot] and button.slotName ~= "AMMOSLOT" then
        level = C_Item.GetCurrentItemLevel(ItemLocation:CreateFromEquipmentSlot(slot))
        if issecretvalue(level) or not level or level <= 1 then level = nil end
    end
    local link = texture and GetInventoryItemLink("player", slot)
    if issecretvalue(link) then link = nil end
    Char.UpdateSlotLabel(button, "player", link, quality, level)
    local count = button.slotName == "AMMOSLOT" and texture and GetInventoryItemCount("player", slot) or 0
    button.count:SetText(count > 0 and (count > 999 and "*" or count) or "")
end

-- Spells on gear (fishing lure, weapon oil, sharpening stone, enchant) ---------------------------
-- Only allowed from secure code: PickupInventoryItem with a pending targeting spell is protected
-- for addons. So secure buttons are laid over the slots while targeting: no action, just
-- "target-slot" - SecureActionButton applies the pending spell to that slot (SecureTemplates.lua).
-- They are parented to UIParent (parenting to our window would lock it in combat) and are only
-- shown out of combat.
local targets = {}

local function TargetButton(button)
    local overlay = targets[button]
    if overlay then return overlay end
    overlay = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    overlay:SetFrameStrata("DIALOG")
    overlay:RegisterForClicks("AnyUp", "AnyDown")
    overlay:SetAttribute("target-slot", button.slot)
    local glow = overlay:CreateTexture(nil, "OVERLAY")
    glow:SetAllPoints()
    glow:SetColorTexture(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 0.18)
    ns.SetScript(overlay, "OnEnter", "OnEnter Doll.lua:172", function() SlotTooltip(button) end)
    ns.SetScript(overlay, "OnLeave", "OnLeave Doll.lua:173", function() GameTooltip:Hide() end)
    overlay:Hide()
    targets[button] = overlay
    return overlay
end

local function HideTargets()
    if InCombatLockdown() then return end
    for _, overlay in pairs(targets) do overlay:Hide() end
end

local function UpdateTargets()
    if InCombatLockdown() then return end
    local want = view and view:IsVisible() and sub ~= "pet" and SpellCanTargetItem()
    if not want then return HideTargets() end
    local scale = UIParent:GetEffectiveScale()
    for _, button in ipairs(slots) do
        local overlay = TargetButton(button)
        if button:IsVisible() and button:GetLeft() then
            local s = button:GetEffectiveScale() / scale
            overlay:ClearAllPoints()
            overlay:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", button:GetLeft() * s, button:GetTop() * s)
            overlay:SetSize(button:GetWidth() * s, button:GetHeight() * s)
            overlay:Show()
        else
            overlay:Hide()
        end
    end
end

-- Using gear (on-use trinkets, engineering items) ------------------------------------------------
-- Same idea as the targeting overlays: a secure button over each slot whose item has a use effect,
-- right click = /use <slot>. Left click, drag and tooltip are passed on to the slot. Out of combat
-- only (parented to UIParent, hidden when combat starts).
local users = {}

local function UseButton(button)
    local overlay = users[button]
    if overlay then return overlay end
    overlay = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    overlay:RegisterForClicks("AnyUp", "AnyDown") -- addon secure buttons fire on key down
    overlay:RegisterForDrag("LeftButton")
    overlay:SetAttribute("type2", "item")
    overlay:SetAttribute("item2", tostring(button.slot))
    -- modified right clicks link/dress up instead of using
    for _, mod in ipairs({ "shift-", "ctrl-", "alt-" }) do overlay:SetAttribute(mod .. "type2", "none") end
    local hover = overlay:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.12)
    ns.SetScript(overlay, "PreClick", "PreClick Doll.lua:use", function(_, mouse, down)
        -- down and up both arrive: pass on only the release, like a normal button
        UseLog("PreClick slot %s %s down=%s type=%s item=%s", tostring(button.slot), tostring(mouse), tostring(down),
            tostring(overlay:GetAttribute("type2")), tostring(overlay:GetAttribute("item2")))
        if down then return end
        if mouse == "LeftButton" or IsModifiedClick() then SlotClick(button, mouse) end
    end)
    ns.SetScript(overlay, "PostClick", "PostClick Doll.lua:use", function(_, mouse, down)
        UseLog("PostClick slot %s %s down=%s", tostring(button.slot), tostring(mouse), tostring(down))
    end)
    ns.SetScript(overlay, "OnDragStart", "OnDragStart Doll.lua:use", function() PickupInventoryItem(button.slot) end)
    ns.SetScript(overlay, "OnReceiveDrag", "OnReceiveDrag Doll.lua:use", function() PickupInventoryItem(button.slot) end)
    ns.SetScript(overlay, "OnEnter", "OnEnter Doll.lua:use", function() SlotTooltip(button) end)
    ns.SetScript(overlay, "OnLeave", "OnLeave Doll.lua:use", function() GameTooltip:Hide() end)
    overlay:Hide()
    users[button] = overlay
    return overlay
end

local function HideUsers()
    if InCombatLockdown() then return end
    for _, overlay in pairs(users) do overlay:Hide() end
end

local loggedUse = {}
local function HasUse(slot)
    local link = GetInventoryItemLink("player", slot)
    local has = link and C_Item.GetItemSpell and C_Item.GetItemSpell(link) ~= nil
    if link and loggedUse[slot] ~= link then
        loggedUse[slot] = link
        UseLog("slot %s %s use=%s", tostring(slot), link, tostring(has))
    end
    return has
end

-- The overlay sits in DIALOG like mUI's other secure overlays (on the window's own strata the slot
-- still won the click, DevLog 2026-12-18). So it only shows while the slot itself is the top frame
-- under the mouse (and stays while the mouse is on it): never pokes through windows above.
local function UpdateUsers()
    if InCombatLockdown() then return end
    if not (view and view:IsVisible() and sub ~= "pet") or SpellIsTargeting() then return HideUsers() end
    local scale = UIParent:GetEffectiveScale()
    local focus = GetMouseFoci and GetMouseFoci()[1] or GetMouseFocus and GetMouseFocus()
    for _, button in ipairs(slots) do
        local overlay = users[button]
        local hovered = focus == button or (overlay and overlay:IsShown() and overlay:IsMouseOver())
        if hovered and button:IsVisible() and button:GetLeft() and HasUse(button.slot) then
            overlay = UseButton(button)
            local s = button:GetEffectiveScale() / scale
            overlay:SetFrameStrata("DIALOG")
            overlay:ClearAllPoints()
            overlay:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", button:GetLeft() * s, button:GetTop() * s)
            overlay:SetSize(button:GetWidth() * s, button:GetHeight() * s)
            if not overlay:IsShown() then
                UseLog("overlay shown slot %s: %s/%s, slot button %s/%s, size %.0fx%.0f, scale %.2f",
                    tostring(button.slot), overlay:GetFrameStrata(), overlay:GetFrameLevel(),
                    button:GetFrameStrata(), button:GetFrameLevel(), overlay:GetWidth(), overlay:GetHeight(), s)
            end
            overlay:Show()
        elseif overlay then
            overlay:Hide()
        end
    end
end

-- Swap flyout (sets view): matching items from the bags ------------------------------------------

local flyout
local FLY = 34

local function CreateFlyout()
    flyout = CreateFrame("Frame", nil, view)
    flyout:SetFrameStrata("DIALOG")
    UI.Box(flyout, ns.STYLE.panelColor, true)
    ns.RuneFrame(flyout, { small = true })
    flyout.buttons = {}
    flyout:EnableMouse(true)
    ns.SetOnUpdate(flyout, "OnUpdate Doll.lua:215", function(self)
        if not self:IsMouseOver(8, -8, -8, 8) and not (self.owner and self.owner:IsMouseOver())
            and not (self.owner and self.owner.arrow and self.owner.arrow:IsMouseOver()) then
            self:Hide()
        end
    end)
end

local function FlyoutButton(i)
    local button = flyout.buttons[i]
    if button then return button end
    button = CreateFrame("Button", nil, flyout)
    button:SetSize(FLY, FLY)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.border = ns.AddItemFrame(button)
    ns.InsetItemIcon(button, button.icon)
    -- Upgrade arrow as in the bags (Upgrades.lua), percentage below
    button.upgrade = CreateFrame("Frame", nil, button)
    button.upgrade:SetSize(16, 16)
    button.upgrade:SetPoint("TOPLEFT", 1, -1)
    button.upgrade:SetFrameLevel(button:GetFrameLevel() + 5)
    local shadow = UI.Icon(button.upgrade, "Upgrade", 16, { 0, 0, 0, 0.9 })
    shadow:SetPoint("CENTER", 1, -1)
    shadow:SetDrawLayer("OVERLAY", 1)
    local arrow = UI.Icon(button.upgrade, "Upgrade", 16, ns.UPGRADE_COLOR)
    arrow:SetPoint("CENTER")
    arrow:SetDrawLayer("OVERLAY", 2)
    button.percent = ns.CreateText(button.upgrade, 10, "CENTER", "OUTLINE")
    button.percent:SetPoint("BOTTOM", button, "BOTTOM", 0, 2)
    button.percent:SetTextColor(unpack(ns.UPGRADE_COLOR))
    button.upgrade:Hide()
    local hover = button:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.15)
    ns.SetScript(button, "OnEnter", "OnEnter Doll.lua:251", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.setTooltip then self.setTooltip() else GameTooltip:SetText(self.label or "", 1, 1, 1) end
        GameTooltip:Show()
    end)
    ns.SetScript(button, "OnLeave", "OnLeave Doll.lua:256", function() GameTooltip:Hide() end)
    ns.SetScript(button, "OnClick", "OnClick Doll.lua:257", function(self)
        if InCombatLockdown() and not (INVSLOTS_EQUIPABLE_IN_COMBAT and INVSLOTS_EQUIPABLE_IN_COMBAT[flyout.owner.slot]) then
            UIErrorsFrame:AddMessage(ERR_CLIENT_LOCKED_OUT, 1, 0.1, 0.1)
            return
        end
        local action
        if self.location then
            action = EquipmentManager_EquipItemByLocation(self.location, flyout.owner.slot)
        else
            action = EquipmentManager_UnequipItemInSlot(flyout.owner.slot)
        end
        if action then EquipmentManager_RunAction(action) end
        flyout:Hide()
    end)
    flyout.buttons[i] = button
    return button
end

Flyout = function(owner)
    if not flyout then CreateFlyout() end
    if flyout:IsShown() and flyout.owner == owner then flyout:Hide() return end
    flyout.owner = owner
    local items = {}
    GetInventoryItemsForSlot(owner.slot, items)
    local entries = {}
    for location in pairs(items) do
        local _, name, texture, _, _, _, _, _, _, _, _, setTooltip, quality = EquipmentManager_GetItemInfoByLocation(location)
        -- Bags and other equipped slots only (e.g. ring 2 -> ring 1), not the bank
        local data = EquipmentManager_GetLocationData(location)
        if texture and not data.isBank and (data.isBags or (data.isPlayer and data.slot ~= owner.slot)) then
            local link = data.isBags and C_Container.GetContainerItemLink(data.bag, data.slot) or GetInventoryItemLink("player", data.slot)
            local upgrade = link and ns.UpgradePercent and ns.UpgradePercent(link)
            entries[#entries + 1] = { location = location, texture = texture, setTooltip = setTooltip, quality = quality, name = name,
                upgrade = (upgrade and upgrade > 0) and upgrade or nil }
        end
    end
    -- Upgrades first (largest first), then by quality
    table.sort(entries, function(a, b)
        if (a.upgrade ~= nil) ~= (b.upgrade ~= nil) then return a.upgrade ~= nil end
        if a.upgrade and b.upgrade and a.upgrade ~= b.upgrade then return a.upgrade > b.upgrade end
        return (a.quality or 0) > (b.quality or 0)
    end)
    if GetInventoryItemLink("player", owner.slot) then
        entries[#entries + 1] = { texture = "Interface\\PaperDollInfoFrame\\UI-GearManager-ItemIntoBag", label = Char.G("EQUIPMENT_MANAGER_PLACE_IN_BAGS", "Put in bags") }
    end
    if #entries == 0 then
        entries[1] = { texture = 134400, label = L["No matching items in your bags"], disabled = true }
    end
    local perRow = 5
    for i, entry in ipairs(entries) do
        local button = FlyoutButton(i)
        button.location, button.setTooltip, button.label = entry.location, entry.setTooltip, entry.label
        button.icon:SetTexture(entry.texture)
        button:SetEnabled(not entry.disabled)
        button.upgrade:SetShown(entry.upgrade ~= nil)
        if entry.upgrade then
            local text = (entry.upgrade < 1 and "%.1f" or "%.0f"):format(entry.upgrade):gsub("%.", L["DECIMAL_SEPARATOR"])
            button.percent:SetText("+" .. text)
        end
        local r, g, b
        if entry.quality and entry.quality > 1 then r, g, b = C_Item.GetItemQualityColor(entry.quality) end
        ns.PaintItemEdges(button.border, r, g, b, 1) -- plain: material edge
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", 6 + ((i - 1) % perRow) * (FLY + 4), -6 - math.floor((i - 1) / perRow) * (FLY + 4))
        button:Show()
    end
    for i = #entries + 1, #flyout.buttons do flyout.buttons[i]:Hide() end
    local cols, rows = math.min(#entries, perRow), math.ceil(#entries / perRow)
    flyout:SetSize(12 + cols * FLY + (cols - 1) * 4, 12 + rows * FLY + (rows - 1) * 4)
    flyout:ClearAllPoints()
    if owner.side == "bottom" then
        -- Bottom weapon slots: open upwards above the arrow (otherwise it covers neighboring slots)
        flyout:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 17)
    elseif owner.side == "right" then
        flyout:SetPoint("TOPRIGHT", owner, "TOPLEFT", -14, 0) -- right column: open to the left, into the window
    else
        flyout:SetPoint("TOPLEFT", owner, "TOPRIGHT", 14, 0)
    end
    flyout:Show()
end

-- Model -------------------------------------------------------------------------------------------

local function CreateModel(parent)
    local model = CreateFrame("PlayerModel", nil, parent)
    model.zoom = 1
    model:EnableMouse(true)
    model:EnableMouseWheel(true)
    ns.SetScript(model, "OnMouseDown", "OnMouseDown Doll.lua:345", function(self) self.dragX = GetCursorPosition() end)
    ns.SetScript(model, "OnMouseUp", "OnMouseUp Doll.lua:346", function(self) self.dragX = nil end)
    ns.SetOnUpdate(model, "OnUpdate Doll.lua:347", function(self)
        if not self.dragX then return end
        local x = GetCursorPosition()
        self:SetFacing(self:GetFacing() + (x - self.dragX) * 0.012)
        self.dragX = x
    end)
    ns.SetScript(model, "OnMouseWheel", "OnMouseWheel Doll.lua:353", function(self, delta)
        self.zoom = math.min(math.max(self.zoom - delta * 0.1, 0.5), 1.4)
        self:SetCamDistanceScale(self.zoom)
    end)
    -- Dropping an item on the model equips it
    ns.SetScript(model, "OnReceiveDrag", "OnReceiveDrag Doll.lua:358", function()
        if C_PaperDollInfo.CanAutoEquipCursorItem() then AutoEquipCursorItem() end
    end)
    return model
end

local function ShowUnit(unit)
    local model = view.model
    model:ClearModel()
    model:SetUnit(unit)
    model:SetCamDistanceScale(model.zoom)
    model.unit = unit
end

-- Sub-views --------------------------------------------------------------------------------------

-- Stats (player or pet): rows + a row of resistance chips
local function CreateStats(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame.list = UI.ScrollArea(frame)
    frame.list:SetPoint("TOPLEFT")
    frame.list:SetPoint("BOTTOMRIGHT", -10, 34)
    frame.rows = {}
    frame.resist = {}
    for i = 1, 5 do
        local chip = CreateFrame("Frame", nil, frame)
        chip:SetHeight(26)
        UI.Card(chip)
        chip.color = chip:CreateTexture(nil, "ARTWORK")
        chip.color:SetSize(12, 12)
        chip.color:SetPoint("LEFT", 7, 0)
        chip.text = UI.Text(chip, 12, "LEFT")
        chip.text:SetPoint("LEFT", chip.color, "RIGHT", 6, 0)
        ns.SetScript(chip, "OnEnter", "OnEnter Doll.lua:392", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.name or "", 1, 1, 1)
            if self.tip then GameTooltip:AddLine(self.tip, 0.8, 0.8, 0.8, true) end
            GameTooltip:Show()
        end)
        ns.SetScript(chip, "OnLeave", "OnLeave Doll.lua:398", function() GameTooltip:Hide() end)
        frame.resist[i] = chip
    end
    ns.SetScript(frame, "OnSizeChanged", "OnSizeChanged Doll.lua:401", function(self, width)
        local w = (width - 4 * 6) / 5
        for i, chip in ipairs(self.resist) do
            chip:ClearAllPoints()
            chip:SetPoint("BOTTOMLEFT", (i - 1) * (w + 6), 0)
            chip:SetWidth(w)
        end
    end)
    return frame
end

local STAT_INSET = 8 -- text inside the tinted group boxes

local function StatRow(frame, i)
    local row = frame.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, frame.list.child)
    row:SetPoint("RIGHT", frame.list.child, "RIGHT")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(13, 13)
    row.icon:SetPoint("LEFT", STAT_INSET, 0)
    row.label = UI.Text(row, 13, "LEFT")
    row.value = UI.Text(row, 13, "RIGHT")
    row.value:SetPoint("RIGHT", -STAT_INSET, 0)
    ns.SetScript(row, "OnEnter", "OnEnter Doll.lua:425", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.tip()
        GameTooltip:Show()
    end)
    ns.SetScript(row, "OnLeave", "OnLeave Doll.lua:431", function()
        GameTooltip:SetMinimumWidth(0) -- long explanations set one (Stats.lua Tip)
        GameTooltip:Hide()
    end)
    frame.rows[i] = row
    return row
end

-- soft tint behind one stat group (whole box, no edge accent)
local function StatBox(frame, i, group, top, bottom)
    frame.boxes = frame.boxes or {}
    local box = frame.boxes[i]
    if not box then
        box = frame.list.child:CreateTexture(nil, "BACKGROUND")
        frame.boxes[i] = box
    end
    local c = group.tint or group.text
    box:SetColorTexture(c[1], c[2], c[3], 0.075)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 0, -top)
    box:SetPoint("RIGHT", frame.list.child, "RIGHT")
    box:SetHeight(bottom - top)
    box:Show()
end

local function FillStats(frame, unit)
    local y = 0
    local entries = Char.StatRows(unit)
    local boxes, group, top = 0, nil, 0
    local function CloseBox()
        if not group then return end
        boxes = boxes + 1
        StatBox(frame, boxes, group, top, y + 2)
    end
    for i, entry in ipairs(entries) do
        local row = StatRow(frame, i)
        local header = entry.header ~= nil
        local gap = header and i > 1 and 8 or 0
        if header then
            CloseBox()
            group = Char.STAT_GROUPS[entry.group] or Char.STAT_GROUPS.general
            top = y + gap
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(y + gap))
        row:SetPoint("RIGHT", frame.list.child, "RIGHT")
        row:SetHeight(header and 24 or 21)
        row.label:SetText(header and entry.header or entry.label)
        ns.SetFont(row.label, header and 12 or 13, "", header and "display" or nil)
        row.label:ClearAllPoints()
        if header then
            ns.SetIcon(row.icon, group.icon)
            row.icon:SetVertexColor(unpack(group.text))
            row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.label:SetTextColor(unpack(group.text))
        else
            row.label:SetPoint("LEFT", STAT_INSET, 0)
            row.label:SetTextColor(0.79, 0.78, 0.75)
        end
        row.icon:SetShown(header)
        row.value:SetText(entry.value or "")
        row.value:SetTextColor(unpack(entry.color or UI.TEXT))
        row.tip = entry.tip
        row:EnableMouse(entry.tip ~= nil)
        row:Show()
        y = y + gap + (header and 24 or 21) + 2
    end
    CloseBox()
    for i = #entries + 1, #frame.rows do frame.rows[i]:Hide() end
    for i = boxes + 1, #(frame.boxes or {}) do frame.boxes[i]:Hide() end
    frame.list:SetContentHeight(y + 2)
    for i, data in ipairs(Char.Resistances(unit)) do
        local chip = frame.resist[i]
        chip.name = data.name
        chip.tip = data.tip
        chip.color:SetColorTexture(data.color[1], data.color[2], data.color[3], 1)
        chip.text:SetText(data.value)
    end
end

-- Equipment sets
local function SetPopup(which, text, onAccept, withName, default)
    local key = "MEREDANUI_EQUIPSET_" .. which
    StaticPopupDialogs[key] = {
        text = text, button1 = ACCEPT, button2 = CANCEL, hasEditBox = withName, maxLetters = 16,
        OnShow = function(self)
            if withName then
                local box = self.EditBox or self.editBox
                box:SetText(default or "")
                box:HighlightText()
            end
        end,
        OnAccept = function(self)
            local box = self.EditBox or self.editBox
            onAccept(withName and strtrim(box:GetText() or "") or nil)
        end,
        EditBoxOnEnterPressed = function(box)
            local parent = box:GetParent()
            onAccept(strtrim(box:GetText() or ""))
            parent:Hide()
        end,
        EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show(key)
end

local function NewSet() Char.EditSet(nil) end
local function RenameSet(id) Char.EditSet(id) end
function Char.SelectSet(id)
    selectedSet = id
    Char.Refresh()
end

local function DeleteSet(id)
    local name = C_EquipmentSet.GetEquipmentSetInfo(id)
    SetPopup("DELETE", (CONFIRM_DELETE_EQUIPMENT_SET or "%s?"):format(name or ""), function()
        C_EquipmentSet.DeleteEquipmentSet(id)
        if selectedSet == id then selectedSet = nil end
    end)
end

local function SaveSet(id)
    local name = C_EquipmentSet.GetEquipmentSetInfo(id)
    SetPopup("SAVE", (CONFIRM_SAVE_EQUIPMENT_SET or "%s?"):format(name or ""), function()
        C_EquipmentSet.SaveEquipmentSet(id)
    end)
end

local function EquipSet(id)
    if not id then return end
    if C_EquipmentSet.EquipmentSetContainsLockedItems(id) or UnitCastingInfo("player") then
        UIErrorsFrame:AddMessage(ERR_CLIENT_LOCKED_OUT, 1, 0.1, 0.1)
        return
    end
    C_EquipmentSet.UseEquipmentSet(id)
end

local function CreateSets(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame.list = Char.List(frame)
    frame.list:SetPoint("TOPLEFT")
    frame.list:SetPoint("BOTTOMRIGHT", -10, 40)
    local function Button(icon, tip, onClick, color)
        local b = UI.IconButton(frame, icon, onClick, 30)
        if color then b.icon:SetVertexColor(unpack(color)) end
        ns.HookScript(b, "OnEnter", "OnEnter Doll.lua:578", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end)
        ns.HookScript(b, "OnLeave", "OnLeave Doll.lua:583", function(self)
            GameTooltip:Hide()
            if color then self.icon:SetVertexColor(unpack(color)) end
        end)
        return b
    end
    frame.equip = Button("Check", Char.G("EQUIPSET_EQUIP", "Equip"), function() EquipSet(selectedSet) end, UI.ACCENT)
    frame.equip:SetPoint("BOTTOMRIGHT")
    frame.save = Button("Save", Char.G("SAVE", "Save"), function() if selectedSet then SaveSet(selectedSet) end end)
    frame.save:SetPoint("RIGHT", frame.equip, "LEFT", -6, 0)
    frame.edit = Button("Edit", Char.G("EQUIPMENT_SET_EDIT", "Edit"), function() if selectedSet then RenameSet(selectedSet) end end)
    frame.edit:SetPoint("RIGHT", frame.save, "LEFT", -6, 0)
    frame.new = Button("Plus", Char.G("PAPERDOLL_NEWEQUIPMENTSET", "New set"), NewSet, UI.ACCENT)
    frame.new:SetPoint("RIGHT", frame.edit, "LEFT", -6, 0)
    frame.empty = UI.Text(frame, 13, "CENTER", { 0.47, 0.46, 0.43 })
    frame.empty:SetPoint("CENTER", 0, 20)
    frame.empty:SetText(L["No equipment sets yet."])
    return frame
end

local function FillSets(frame)
    local ids = C_EquipmentSet.GetEquipmentSetIDs() or {}
    local entries = {}
    local selectedExists = false
    for _, id in ipairs(ids) do
        local name, icon, _, equipped, _, _, _, missing = C_EquipmentSet.GetEquipmentSetInfo(id)
        if id == selectedSet then selectedExists = true end
        entries[#entries + 1] = {
            text = name, icon = icon or 134400, height = 34, selected = id == selectedSet,
            color = (missing and missing > 0) and { 0.88, 0.38, 0.38 } or nil,
            right = equipped and UI.IconMarkup("Check", 14, UI.ACCENT) or ((missing and missing > 0) and (L["%d missing"]):format(missing) or ""),
            onClick = function(_, mouse)
                selectedSet = id
                if mouse == "RightButton" then
                    MenuUtil.CreateContextMenu(frame, function(_, root)
                        root:CreateButton(Char.G("EQUIPSET_EQUIP", "Equip"), function() EquipSet(id) end)
                        root:CreateButton(Char.G("EQUIPMENT_SET_EDIT", "Edit"), function() RenameSet(id) end)
                        root:CreateButton("|cffff6060" .. DELETE .. "|r", function() DeleteSet(id) end)
                    end)
                end
                Char.Refresh()
            end,
            onEnter = function(row)
                GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                GameTooltip:SetEquipmentSet(id)
                GameTooltip:Show()
            end,
        }
    end
    if not selectedExists then selectedSet = nil end
    frame.list:SetData(entries)
    frame.empty:SetShown(#entries == 0)
    local has = selectedSet ~= nil
    local equipped = has and select(4, C_EquipmentSet.GetEquipmentSetInfo(selectedSet))
    frame.equip:SetEnabled(has and not equipped)
    frame.save:SetEnabled(has)
    frame.edit:SetEnabled(has)
    for _, b in ipairs({ frame.equip, frame.save, frame.edit }) do b:SetAlpha(b:IsEnabled() and 1 or 0.4) end
end

-- Titles
local function CreateTitles(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame.list = Char.List(frame)
    frame.list:SetPoint("TOPLEFT")
    frame.list:SetPoint("BOTTOMRIGHT", -10, 0)
    return frame
end

local function FillTitles(frame)
    local current = GetCurrentTitle()
    local titles = {}
    for i = 1, GetNumTitles() do
        if IsTitleKnown(i) then
            local name = GetTitleName(i)
            if name and name ~= "" then titles[#titles + 1] = { name = strtrim(name), id = i } end
        end
    end
    table.sort(titles, function(a, b) return a.name < b.name end)
    table.insert(titles, 1, { name = Char.G("PLAYER_TITLE_NONE", "No title"), id = -1 })
    local entries = {}
    for _, title in ipairs(titles) do
        local active = title.id == current or (title.id == -1 and (current == 0 or current == -1))
        entries[#entries + 1] = {
            text = title.name, selected = active, color = active and UI.ACCENT or nil,
            right = active and UI.IconMarkup("Check", 14, UI.ACCENT) or "",
            onClick = function() SetCurrentTitle(title.id) end,
        }
    end
    frame.list:SetData(entries)
end

-- Class quests (Forever): every class quest chain of the character with its state; ability chains
-- (totems, forms, pets ...) first. Click on one not done sets the map pin on its quest giver.
local function CreateClassQuests(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame.list = Char.List(frame)
    frame.list:SetPoint("TOPLEFT")
    frame.list:SetPoint("BOTTOMRIGHT", -10, 0)
    return frame
end

local QUEST_STATE_COLOR = { done = { 0.47, 0.46, 0.43 }, later = { 0.47, 0.46, 0.43 } }
local questGroupCollapsed = {} -- group label -> true (header click)

local function ClassQuestTooltip(row, quest)
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetText(quest.name, 1, 1, 1)
    GameTooltip:AddLine(L["Level %d"]:format(quest.level), unpack(UI.MUTED))
    if quest.rewardName then GameTooltip:AddLine(L["Unlocks: %s"]:format(quest.rewardName), unpack(UI.ACCENT)) end
    if quest.where then GameTooltip:AddLine(quest.where, 0.85, 0.85, 0.85) end
    -- alternative starts: only one of them can be done
    if quest.alternatives and #quest.alternatives > 0 and quest.state ~= "done" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Or instead (only one of them):"], unpack(UI.MUTED))
        for _, alt in ipairs(quest.alternatives) do
            GameTooltip:AddDoubleLine(alt.name, alt.where or "", 0.85, 0.85, 0.85, unpack(UI.MUTED))
        end
    end
    if quest.state ~= "done" and quest.start and quest.start.m then
        GameTooltip:AddLine(L["Click: open map with a pin"], unpack(UI.MUTED))
    end
    GameTooltip:Show()
end

local FillClassQuests
function FillClassQuests(frame)
    local info = ns.TrainerInfo
    local quests = info and info.ClassQuests(UnitLevel("player")) or {}
    local _, class = UnitClass("player")
    local classIcon = "Interface\\Icons\\ClassIcon_" .. class:sub(1, 1) .. class:sub(2):lower()
    local groups = { { ability = true, label = L["Abilities"] }, { ability = false, label = L["More class quests"] } }
    local entries = {}
    for _, group in ipairs(groups) do
        local rows, done = {}, 0
        for _, quest in ipairs(quests) do
            if quest.ability == group.ability then
                if quest.state == "done" then done = done + 1 end
                local right
                if quest.state == "done" then
                    right = UI.IconMarkup("Check", 14, UI.ACCENT)
                elseif quest.state == "active" then
                    right = "|cff8ecbb4" .. L["In quest log"] .. "|r"
                elseif quest.state == "later" then
                    right = L["Level %d"]:format(quest.level)
                else
                    right = quest.start and quest.start.m and C_Map.GetMapInfo(quest.start.m)
                    right = right and right.name or quest.start and quest.start.z or ""
                end
                rows[#rows + 1] = {
                    icon = quest.icon or classIcon,
                    text = group.ability and quest.rewardName or quest.name,
                    color = QUEST_STATE_COLOR[quest.state], right = right,
                    onEnter = function(row) ClassQuestTooltip(row, quest) end,
                    onClick = quest.state ~= "done" and function() info.SetPin(quest) end or nil,
                }
            end
        end
        if #rows > 0 then
            local collapsed = questGroupCollapsed[group.label]
            entries[#entries + 1] = { header = true, text = group.label, right = ("%d/%d"):format(done, #rows),
                collapsed = collapsed, onClick = function()
                    questGroupCollapsed[group.label] = not collapsed or nil
                    FillClassQuests(frame)
                end }
            if not collapsed then
                for _, row in ipairs(rows) do entries[#entries + 1] = row end
            end
        end
    end
    frame.list:SetData(entries)
end

-- Layout ------------------------------------------------------------------------------------------

local SUBS = {
    { key = "stats", tip = function() return Char.G("PAPERDOLL_SIDEBAR_STATS", "Attributes") end, icon = 8197104 },
    { key = "sets", tip = function() return Char.G("PAPERDOLL_EQUIPMENTMANAGER", "Equipment sets") end,
      icon = "Interface\\PaperDollInfoFrame\\PaperDollSidebarTabs", coords = { 0.0156, 0.5312, 0.4687, 0.6054 } },
    { key = "titles", tip = function() return Char.G("PAPERDOLL_SIDEBAR_TITLES", "Titles") end, icon = 8197118 },
    { key = "pet", tip = function() return PET end, pet = true },
    { key = "classquests", tip = function() return L["Class quests"] end, classIcon = true },
}

local function SubAvailable(key)
    if key == "pet" then return HasPetUI() and true or false end
    if key == "classquests" then return ns.TrainerInfo and ns.TrainerInfo.Has() or false end
    return true
end

local function Layout()
    local pet = sub == "pet"
    for _, button in ipairs(slots) do
        button:SetShown(not pet)
        if button.arrow then button.arrow:SetShown(not pet and sub == "sets") end
    end
    if pet then
        view.ammo:SetShown(false)
    end
    view.petInfo:SetShown(pet)
    if flyout and sub ~= "sets" then flyout:Hide() end
    local target = pet and "pet" or "player"
    if view.model.unit ~= target or not view.model:GetModelFileID() then ShowUnit(target) end
    for key, frame in pairs(view.subs) do frame:SetShown(key == sub) end
    for _, button in ipairs(view.subButtons) do
        local active = button.def.key == sub
        for _, edge in ipairs(button.active) do edge:SetShown(active) end
        button:SetAlpha(SubAvailable(button.def.key) and 1 or 0.35)
    end
    for _, def in ipairs(SUBS) do
        if def.key == sub then view.subName:SetText(def.tip()) end
    end
end

local function UpdatePetInfo()
    local info = view.petInfo
    if not UnitExists("pet") then
        info.line:SetText(Char.G("ERR_NO_PET", "No pet"))
        info.xp:Hide()
        info.happy:Hide()
        return
    end
    local family = UnitCreatureFamily("pet") or ""
    local name = UnitName("pet") or ""
    local loyalty = C_PetInfo.GetPetLoyalty and C_PetInfo.GetPetLoyalty()
    if loyalty and not issecretvalue(loyalty) then loyalty = loyalty:gsub("^%((.*)%)$", "%1") end -- Blizzard already wraps it in parentheses
    info.line:SetText(("%s · %s %d %s"):format(name, LEVEL, UnitLevel("pet"), family))
    info.loyalty:SetText(loyalty or "")
    local current, nextXP = GetPetExperience()
    if nextXP and nextXP > 0 then
        info.xp:Set(current, nextXP, { 0.56, 0.44, 0.77 }, ("EP %s/%s"):format(BreakUpLargeNumbers(current), BreakUpLargeNumbers(nextXP)))
        info.xp:Show()
    else
        info.xp:Hide()
    end
    local _, isHunter = IsHunterPet()
    local happiness = isHunter and C_PetInfo.GetPetHappiness and C_PetInfo.GetPetHappiness()
    if happiness and not issecretvalue(happiness) then
        info.happy:SetAtlas(({ "UI-PetMad", "UI-PetNeutral", "UI-PetHappiness" })[happiness] or "UI-PetNeutral")
        info.happy.level = happiness
        info.happy:Show()
    else
        info.happy:Hide()
    end
end

local function Refresh()
    if not view then return end
    if sub ~= "stats" and not SubAvailable(sub) then sub = "stats" end
    if sub ~= "pet" then
        for _, button in ipairs(slots) do UpdateSlot(button) end
        view.ranged:SetShown(not C_PaperDollInfo.IsRangedSlotShown or C_PaperDollInfo.IsRangedSlotShown())
        local ammo = (not C_PaperDollInfo.AmmoNeeded or C_PaperDollInfo.AmmoNeeded() ~= false) and (not UnitUsesAmmo or UnitUsesAmmo("player"))
        view.ammo:SetShown(ammo and true or false)
    end
    view.enchants:Update(sub ~= "pet" and "player" or nil)
    Layout()
    if sub == "stats" then
        FillStats(view.subs.stats, "player")
    elseif sub == "pet" then
        UpdatePetInfo()
        FillStats(view.subs.stats, "pet")
        view.subs.stats:Show()
    elseif sub == "sets" then
        FillSets(view.subs.sets)
    elseif sub == "titles" then
        FillTitles(view.subs.titles)
    elseif sub == "classquests" then
        FillClassQuests(view.subs.classquests)
    end
end

local function Create(frame)
    UI = ns.UI
    view = frame
    local left = CreateFrame("Frame", nil, frame)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(LEFT_W)
    view.left = left

    -- Model between the slot columns
    local stage = CreateFrame("Frame", nil, left)
    stage:SetPoint("TOPLEFT", SLOT + 14, 0)
    stage:SetPoint("BOTTOMRIGHT", -(SLOT + 14), SLOT + 22)
    UI.Inset(stage)
    Char.RaceBackdrop(stage):SetUnit("player")
    view.model = CreateModel(stage)
    view.model:SetPoint("TOPLEFT", 1, -1)
    view.model:SetPoint("BOTTOMRIGHT", -1, 1)

    -- item texts on their own layer above the model
    local labels = CreateFrame("Frame", nil, left)
    labels:SetAllPoints()
    labels:SetFrameLevel(view.model:GetFrameLevel() + 5)
    for i, name in ipairs(LEFT_SLOTS) do
        local b = CreateSlot(left, name, "left")
        b:SetPoint("TOPLEFT", 0, -(i - 1) * (SLOT + SLOT_GAP))
        Char.AddSlotLabel(b, "left", LABEL_W, labels)
    end
    for i, name in ipairs(RIGHT_SLOTS) do
        local b = CreateSlot(left, name, "right")
        b:SetPoint("TOPRIGHT", 0, -(i - 1) * (SLOT + SLOT_GAP))
        Char.AddSlotLabel(b, "right", LABEL_W, labels)
    end
    -- bottom row: weapons with text to the right, ammo as a bare slot at the end; the weapon
    -- texts share the full width
    local weapons = #BOTTOM_SLOTS - 1
    local BOTTOM_LABEL_W = math.floor((LEFT_W - SLOT - #BOTTOM_SLOTS * 14) / weapons) - SLOT - 8
    local bottom, widths, total = {}, {}, 0
    for i, name in ipairs(BOTTOM_SLOTS) do
        bottom[i] = CreateSlot(left, name, "bottom")
        widths[i] = name == "AMMOSLOT" and SLOT or SLOT + 8 + BOTTOM_LABEL_W
        if name ~= "AMMOSLOT" then Char.AddSlotLabel(bottom[i], "bottom", BOTTOM_LABEL_W, labels) end
        total = total + widths[i] + (i > 1 and 14 or 0)
    end
    local x = (LEFT_W - total) / 2
    for i, b in ipairs(bottom) do
        b:SetPoint("BOTTOMLEFT", x, 0)
        x = x + widths[i] + 14
    end
    view.ranged, view.ammo = bottom[3], bottom[4]
    view.enchants = Char.EnchantCounter(labels, slots)
    view.enchants:SetPoint("BOTTOM", stage, "BOTTOM", 0, 16)

    -- Pet info row below the model (replaces the bottom slots)
    local petInfo = CreateFrame("Frame", nil, left)
    petInfo:SetPoint("BOTTOMLEFT", SLOT + 14, 0)
    petInfo:SetPoint("BOTTOMRIGHT", -(SLOT + 14), 0)
    petInfo:SetHeight(SLOT + 14)
    petInfo.happy = petInfo:CreateTexture(nil, "ARTWORK")
    petInfo.happy:SetSize(18, 18)
    petInfo.happy:SetPoint("TOPLEFT")
    local happyHit = CreateFrame("Frame", nil, petInfo)
    happyHit:SetAllPoints(petInfo.happy)
    ns.SetScript(happyHit, "OnEnter", "OnEnter Doll.lua:920", function(self)
        local level, damage, loyaltyRate = C_PetInfo.GetPetHappiness()
        if not level or issecretvalue(level) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(_G["PET_HAPPINESS" .. level] or "", 1, 1, 1)
        if damage and PET_DAMAGE_PERCENTAGE then GameTooltip:AddLine(PET_DAMAGE_PERCENTAGE:format(damage), 0.8, 0.8, 0.8) end
        if loyaltyRate and loyaltyRate ~= 0 then
            GameTooltip:AddLine(loyaltyRate < 0 and LOSING_LOYALTY or GAINING_LOYALTY, 0.8, 0.8, 0.8)
        end
        local foods = C_PetInfo.GetPetFoodTypes and C_PetInfo.GetPetFoodTypes()
        if foods and #foods > 0 and PET_DIET_TEMPLATE then
            GameTooltip:AddLine(PET_DIET_TEMPLATE:format(table.concat(foods, PET_FOOD_DELIMIT or ", ")), 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    ns.SetScript(happyHit, "OnLeave", "OnLeave Doll.lua:935", function() GameTooltip:Hide() end)
    petInfo.line = UI.Text(petInfo, 13, "LEFT")
    petInfo.line:SetPoint("LEFT", petInfo.happy, "RIGHT", 8, 0)
    petInfo.loyalty = UI.Text(petInfo, 12, "RIGHT", UI.MUTED)
    petInfo.loyalty:SetPoint("TOPRIGHT")
    petInfo.xp = Char.Bar(petInfo, 16)
    petInfo.xp:SetPoint("BOTTOMLEFT")
    petInfo.xp:SetPoint("BOTTOMRIGHT")
    petInfo:Hide()
    view.petInfo = petInfo

    -- Right side: sub-views
    local right = CreateFrame("Frame", nil, frame)
    right:SetPoint("TOPLEFT", RIGHT_X, 0)
    right:SetPoint("BOTTOMRIGHT")
    view.subButtons = {}
    for i, def in ipairs(SUBS) do
        local button = CreateFrame("Button", nil, right)
        button:SetSize(SUB, SUB)
        button:SetPoint("TOPLEFT", (i - 1) * (SUB + 6), 0)
        ns.AddSlotBackground(button)
        ns.AddItemFrame(button, nil, 2)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        ns.InsetItemIcon(button, button.icon, nil, 2)
        if def.pet then
            ns.SetIcon(button.icon, "Pet")
            button.icon:SetVertexColor(unpack(UI.TEXT))
        elseif def.classIcon then
            local _, class = UnitClass("player")
            button.icon:SetTexture("Interface\\Icons\\ClassIcon_" .. class:sub(1, 1) .. class:sub(2):lower())
            button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        else
            button.icon:SetTexture(def.icon)
            if def.coords then button.icon:SetTexCoord(unpack(def.coords)) else button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        end
        button.active = ns.AddBorder(button, true, 2)
        for _, edge in ipairs(button.active) do edge:SetVertexColor(unpack(UI.ACCENT)) end
        button.def = def
        ns.SetScript(button, "OnEnter", "OnEnter Doll.lua:973", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(def.tip(), 1, 1, 1)
            if not SubAvailable(def.key) then GameTooltip:AddLine(Char.G("ERR_NO_PET", "No pet"), 1, 0.3, 0.3) end
            GameTooltip:Show()
        end)
        ns.SetScript(button, "OnLeave", "OnLeave Doll.lua:979", function() GameTooltip:Hide() end)
        ns.SetScript(button, "OnClick", "OnClick Doll.lua:980", function()
            if not SubAvailable(def.key) then return end
            sub = def.key
            Char.Refresh()
        end)
        view.subButtons[i] = button
    end
    view.subName = UI.Text(right, 12, "RIGHT", UI.MUTED)
    view.subName:SetPoint("TOPRIGHT", 0, -8)
    local content = CreateFrame("Frame", nil, right)
    content:SetPoint("TOPLEFT", 0, -(SUB + 12))
    content:SetPoint("BOTTOMRIGHT")
    view.subs = {
        stats = CreateStats(content),
        sets = CreateSets(content),
        titles = CreateTitles(content),
        classquests = CreateClassQuests(content),
    }
    -- Poll for targeting spells while the tab is open (every 0.1 s, a single call)
    local elapsed = 0
    ns.HookOnUpdate(frame, "OnUpdate Doll.lua:1000", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        elapsed = 0
        UpdateTargets()
        UpdateUsers()
    end)
    ns.HookScript(frame, "OnHide", "OnHide Doll.lua:1006", function()
        HideTargets()
        HideUsers()
    end)
end

Char.AddTab({
    key = "character", order = 1, tip = Char.G("CHARACTER_FRAME_TAB_CHARACTER", "Character"),
    icon = function(texture)
        SetPortraitTexture(texture, "player")
        texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end,
    Create = Create, Refresh = Refresh,
    OnHide = function() if flyout then flyout:Hide() end end,
    events = {
        "PLAYER_EQUIPMENT_CHANGED", "UNIT_INVENTORY_CHANGED", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED",
        "UNIT_STATS", "UNIT_DAMAGE", "UNIT_ATTACK_SPEED", "UNIT_RANGEDDAMAGE", "UNIT_ATTACK", "UNIT_RANGED_ATTACK_POWER",
        "UNIT_ATTACK_POWER", "UNIT_SPELL_HASTE", "UNIT_MAXHEALTH", "UNIT_MAXPOWER", "UNIT_AURA", "UNIT_RESISTANCES",
        "COMBAT_RATING_UPDATE", "SPEED_UPDATE", "PLAYER_DAMAGE_DONE_MODS", "SPELL_POWER_CHANGED", "SKILL_LINES_CHANGED",
        "PET_STATS_UPDATE", "UNIT_PET", "UNIT_PET_EXPERIENCE", "UNIT_HAPPINESS", "EQUIPMENT_SETS_CHANGED",
        "EQUIPMENT_SWAP_FINISHED", "KNOWN_TITLES_UPDATE", "UNIT_MODEL_CHANGED", "PLAYER_AVG_ITEM_LEVEL_UPDATE",
        "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", -- class quests sub-view
    },
})

-- Entering combat: hide secure overlays while still allowed (fires before lockdown)
ns:On("PLAYER_REGEN_DISABLED", "Doll.lua:1029", function()
    HideTargets()
    HideUsers()
end)

ns:On("BAG_UPDATE_COOLDOWN", "Doll.lua:cooldown", function()
    if not (view and view:IsVisible()) then return end
    for _, button in ipairs(slots) do UpdateCooldown(button) end
end)

-- Reload the model when appearance changes (shapeshift, gear)
ns:On("UNIT_MODEL_CHANGED", "Doll.lua:1032", function(_, unit)
    if view and view:IsVisible() and (unit == "player" or unit == "pet") and view.model.unit == unit then ShowUnit(unit) end
end)
