-- Junk in the bags (module Bags, Comfort): protect items, mark items as junk, delete junk.
--   All marks are per character (a warrior sells the milk a mage keeps), set in the item's
--   Alt+right-click menu. Protect and junk exclude each other; favorites count as protected.
--   Protected = marked "Protect", a favorite or a profession tool: never deleted, never sold as junk.
--   Junk = grey items plus items marked as junk.
--   Delete: a button in the bag opens a list of the junk (cheapest first, with its worth); each
--   click on "Delete" removes the next one - WoW lets addons delete one item per click.
--   Selling: Blizzard's "sell all junk" sells grey items only and can't skip single ones, only
--   whole bags: the bags holding protected grey items are left out for that call and set back
--   right after. Marked non-grey junk is sold one click each (Bags.lua: button at merchants).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

-- per character; the old account-wide protect marks are taken over once
local function Marked()
    local char = ns.char
    if not char then return {} end
    if not char.bagProtected then
        char.bagProtected = {}
        for itemID in pairs(ns.root.bagProtected or {}) do char.bagProtected[itemID] = true end
    end
    return char.bagProtected
end
local function JunkMarks()
    local char = ns.char
    if not char then return {} end
    char.bagJunk = char.bagJunk or {}
    return char.bagJunk
end

-- marked with "Protect" (the lock on the slot)
function ns.BagItemMarked(itemID)
    return itemID ~= nil and Marked()[itemID] == true
end

-- never deleted or sold as junk
function ns.BagItemProtected(itemID)
    if not itemID then return false end
    if Marked()[itemID] then return true end
    if ns.BagFavorite and ns.BagFavorite(itemID) then return true end
    return ns.IsProfessionTool and ns.IsProfessionTool(itemID) and true or false
end

function ns.ToggleBagProtect(itemID)
    if not itemID then return end
    Marked()[itemID] = not Marked()[itemID] or nil
    if Marked()[itemID] then JunkMarks()[itemID] = nil end -- protect and junk exclude each other
end

-- marked as junk on this character (never while protected)
function ns.BagJunkMarked(itemID)
    return itemID ~= nil and JunkMarks()[itemID] == true and not ns.BagItemProtected(itemID)
end
function ns.SetBagJunk(itemID, on)
    if not itemID then return end
    JunkMarks()[itemID] = on or nil
    if on then Marked()[itemID] = nil end
end

local function LastBag() return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 end

local function IsQuestItem(bag, slot)
    local quest = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    return quest and (quest.isQuestItem or quest.questID) and true or false
end

-- grey items that may go: { bag, slot, itemID, count, value, link, icon }, cheapest first
function ns.DeletableJunk()
    local list = {}
    for bag = 0, LastBag() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local junk = info and (info.quality == Enum.ItemQuality.Poor or JunkMarks()[info.itemID])
            if junk and not info.isLocked and not ns.BagItemProtected(info.itemID) and not IsQuestItem(bag, slot) then
                local count = info.stackCount or 1
                local price = select(11, C_Item.GetItemInfo(info.itemID)) or 0
                list[#list + 1] = { bag = bag, slot = slot, itemID = info.itemID, count = count,
                    value = price * count, link = info.hyperlink, icon = info.iconFileID }
            end
        end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value < b.value end
        return (a.link or "") < (b.link or "")
    end)
    return list
end

function ns.BagJunkEnabled() return ns.db and ns.db.bagsDeleteJunk ~= false end

-- marked junk that Blizzard's "sell all junk" won't sell (not grey) and a vendor buys:
-- { bag, slot, itemID } in bag order (the merchant button sells one per click)
function ns.MarkedJunkToSell()
    local list = {}
    for bag = 0, LastBag() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.quality ~= Enum.ItemQuality.Poor and not info.hasNoValue and not info.isLocked
                and ns.BagJunkMarked(info.itemID) and not IsQuestItem(bag, slot) then
                list[#list + 1] = { bag = bag, slot = slot, itemID = info.itemID }
            end
        end
    end
    return list
end

-- Selling ---------------------------------------------------------------------------------------

-- Leaves the bags with protected grey items out of Blizzard's "sell all junk" and returns the
-- function that sets them back (nil when nothing had to be left out).
local function SellableGrey(info)
    return info and info.quality == Enum.ItemQuality.Poor and not info.hasNoValue
end
function ns.ExcludeProtectedBags()
    local bags = {}
    for bag = 0, LastBag() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if SellableGrey(info) and ns.BagItemProtected(info.itemID) then bags[bag] = true end
        end
    end
    if not next(bags) then return nil end
    local restore, kept = {}, 0
    for bag in pairs(bags) do
        if bag == 0 then
            local was = C_Container.GetBackpackSellJunkDisabled()
            C_Container.SetBackpackSellJunkDisabled(true)
            restore[#restore + 1] = function() C_Container.SetBackpackSellJunkDisabled(was) end
        else
            local flag = Enum.BagSlotFlags.ExcludeJunkSell
            local was = C_Container.GetBagSlotFlag(bag, flag)
            C_Container.SetBagSlotFlag(bag, flag, true)
            restore[#restore + 1] = function() C_Container.SetBagSlotFlag(bag, flag, was) end
        end
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if SellableGrey(info) and not ns.BagItemProtected(info.itemID) then kept = kept + 1 end
        end
    end
    if kept > 0 then ns.Print(L["%d junk items stay: they share a bag with protected ones."]:format(kept)) end
    return function()
        for _, fn in ipairs(restore) do pcall(fn) end
    end
end

-- Delete window ---------------------------------------------------------------------------------

local ROW_H, ROW_GAP = 34, 4
local dialog

local function Money(copper)
    if not copper or copper <= 0 then return "–" end
    return (ns.AH and ns.AH.Money or GetMoneyString)(copper)
end

local function Row(i)
    local list = dialog.list
    if dialog.rows[i] then return dialog.rows[i] end
    local UI = ns.UI
    local row = CreateFrame("Button", nil, list.child)
    row:SetHeight(ROW_H)
    UI.Card(row)
    local holder = CreateFrame("Frame", nil, row)
    holder:SetSize(26, 26)
    holder:SetPoint("LEFT", 5, 0)
    ns.AddItemFrame(holder, nil, 2)
    row.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, row.icon, nil, 2)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.value = UI.Text(row, 11, "RIGHT", UI.MUTED)
    row.value:SetPoint("RIGHT", -8, 0)
    row.name = UI.Text(row, 12, "LEFT", { 0.62, 0.62, 0.62 }) -- grey: Blizzard's poor quality colour
    row.name:SetPoint("LEFT", holder, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.value, "LEFT", -8, 0)
    row.name:SetWordWrap(false)
    ns.SetScript(row, "OnEnter", "OnEnter Junk.lua:177", function(self)
        if not self.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    ns.SetScript(row, "OnLeave", "OnLeave Junk.lua:183", function() GameTooltip:Hide() end)
    dialog.rows[i] = row
    return row
end

local function Refresh()
    if not (dialog and dialog:IsShown()) then return end
    local junk = ns.DeletableJunk()
    if #junk == 0 then return dialog:Hide() end
    local total = 0
    local y = 0
    for i, item in ipairs(junk) do
        total = total + item.value
        local row = Row(i)
        row.link = item.link
        row.icon:SetTexture(item.icon)
        row.name:SetText((item.count > 1 and (item.count .. "× ") or "") .. (C_Item.GetItemNameByID(item.itemID) or "?"))
        row.value:SetText(Money(item.value))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", dialog.list.child, "RIGHT")
        row:Show()
        y = y + ROW_H + ROW_GAP
    end
    for i = #junk + 1, #dialog.rows do dialog.rows[i]:Hide() end
    dialog.list:SetContentHeight(y)
    dialog.sub:SetText(L["%d grey items · worth %s"]:format(#junk, Money(total)))
    dialog.delete.Text:SetText(L["Delete (%d)"]:format(#junk))
end

-- one item per click (WoW's rule for addons): the cheapest left, checked on the cursor first
local function DeleteNext()
    if InCombatLockdown() then return end
    local first = ns.DeletableJunk()[1]
    if not first then return dialog:Hide() end
    ClearCursor()
    C_Container.PickupContainerItem(first.bag, first.slot)
    local kind, id = GetCursorInfo()
    if kind == "item" and id == first.itemID then DeleteCursorItem() else ClearCursor() end
end

local function Create()
    local UI = ns.UI
    dialog = CreateFrame("Frame", "MeredanUIJunkDelete", UIParent)
    if ns.Motion then ns.Motion.Window(dialog) end -- opens with a short rise and fade (Core/Motion.lua)
    dialog:SetSize(340, 400)
    dialog:SetFrameStrata("DIALOG")
    dialog:SetToplevel(true)
    dialog:EnableMouse(true)
    dialog:SetClampedToScreen(true)
    dialog:Hide()
    UI.Box(dialog, ns.STYLE.panelColor, true)
    ns.RuneFrame(dialog)
    tinsert(UISpecialFrames, "MeredanUIJunkDelete") -- Esc closes
    dialog.rows = {}
    local title = UI.Heading(dialog, 15, "LEFT")
    title:SetPoint("TOPLEFT", 18, -18)
    title:SetText(L["Delete junk"])
    local close = UI.IconButton(dialog, "Close", function() dialog:Hide() end, 22)
    close:SetPoint("TOPRIGHT", -14, -14)
    dialog.sub = UI.Text(dialog, 12, "LEFT", UI.MUTED)
    dialog.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    dialog.list = UI.ScrollArea(dialog)
    dialog.list:SetPoint("TOPLEFT", 14, -64)
    dialog.list:SetPoint("BOTTOMRIGHT", -14, 104)
    dialog.list.child:SetWidth(340 - 28 - 8)
    local hint = UI.Text(dialog, 11, "LEFT", UI.MUTED)
    hint:SetPoint("BOTTOMLEFT", 18, 58)
    hint:SetPoint("RIGHT", -18, 0)
    hint:SetWordWrap(true)
    hint:SetText(L["Each click deletes the cheapest one. Protected items, favorites, tools and quest items stay."])
    dialog.delete = UI.Button(dialog, "", DeleteNext, 150)
    dialog.delete:SetHeight(30)
    dialog.delete:SetPoint("BOTTOMRIGHT", -16, 16)
    dialog.delete.Text:SetTextColor(1, 0.45, 0.38) -- deleting is final: warm red, not the accent
    ns.HookScript(dialog.delete, "OnLeave", "OnLeave Junk.lua:258", function(self) self.Text:SetTextColor(1, 0.45, 0.38) end)
    local cancel = UI.Button(dialog, CANCEL or L["Cancel"], function() dialog:Hide() end, 110)
    cancel:SetHeight(30)
    cancel:SetPoint("RIGHT", dialog.delete, "LEFT", -8, 0)
    ns.HookScript(dialog, "OnShow", "OnShow Junk.lua:262", Refresh)
    ns:On("BAG_UPDATE_DELAYED", "Junk.lua:263", Refresh)
    ns:On("PLAYER_REGEN_DISABLED", "Junk.lua:264", function() dialog:Hide() end)
end

-- next to the bag window (left of it), else in the middle of the screen
function ns.OpenJunkDelete()
    if InCombatLockdown() then return end
    if not dialog then Create() end
    dialog:ClearAllPoints()
    local bags = _G.MeredanUIBags
    if bags and bags:IsShown() then
        dialog:SetPoint("TOPRIGHT", bags, "TOPLEFT", -(16 + 2 * ns.WindowFrameReach()), 0)
    else
        dialog:SetPoint("CENTER")
    end
    dialog:Show()
end
