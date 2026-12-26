-- Vendor restock (Forever): tops up ammo and class reagents to a target amount
-- (320 arrows owned, 1000 wanted -> buy 680). Toggle and amounts: Settings > Bags.
--
-- Ammo: type follows the equipped ranged weapon (bow/crossbow -> arrows, gun -> bullets). Buys the
-- best ammo the vendor has that the player can use (highest required level <= player level), but
-- nothing below the merchant tier for that level - except a small reserve when no fitting ammo is left.
-- ALL ammo of that type in the bags counts toward the target, not just the new kind. The best
-- kind gets equipped. Reagents: list from ClassReagents.lua (own class, vendor items only).
-- Buys in Blizzard's steps (e.g. 200 arrows), rounded up to reach the target, capped by gold.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

ns.AUTOBUY_AMMO_DEFAULT = 1000

local function Enabled() return ns.IS_FOREVER and ns.db.autoBuy == true end

-- target amount per entry ("ammo" or item ID); 0 = don't buy
function ns.AutoBuyAmount(key, default)
    local amount = ns.db.autoBuyAmounts and ns.db.autoBuyAmounts[key]
    if amount == nil then return default or 0 end
    return amount
end

local function WantedAmmoClass() return ns.WantedAmmoClass() end -- Core/Shared.lua

local function MinLevel(itemID)
    local _, _, _, itemLevel, minLevel = C_Item.GetItemInfo(itemID)
    return minLevel, itemLevel
end

-- best usable ammo at the vendor; missing = item data not loaded yet
local function BestAmmo(ammoClass)
    local best, bestLevel, bestItemLevel, missing
    local myLevel = UnitLevel("player")
    for index = 1, GetMerchantNumItems() do
        local itemID = GetMerchantItemID(index)
        local info = itemID and C_MerchantFrame.GetItemInfo(index)
        if info and info.isPurchasable and not info.hasExtendedCost then
            local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
            if classID == Enum.ItemClass.Projectile and subClassID == ammoClass then
                local minLevel, itemLevel = MinLevel(itemID)
                if not minLevel then
                    missing = true
                    C_Item.RequestLoadItemDataByID(itemID)
                elseif minLevel <= myLevel and (not best or minLevel > bestLevel
                    or (minLevel == bestLevel and (itemLevel or 0) > bestItemLevel)) then
                    best, bestLevel, bestItemLevel = index, minLevel, itemLevel or 0
                end
            end
        end
    end
    return best, missing
end

-- Required levels of the ammo sold by ordinary merchants (Rough, Sharp, Razor, Jagged Arrow and the
-- matching bullets)
local AMMO_TIERS = { 40, 25, 10, 1 }
local AMMO_RESERVE = 200
local function FittingLevel()
    local level = UnitLevel("player")
    for _, tier in ipairs(AMMO_TIERS) do
        if level >= tier then return tier end
    end
    return 1
end

-- Ammo of one type (arrows/bullets) in the bags; with except: everything but that item.
-- Returns the total and the slots (for discarding old ammo).
local function AmmoInBags(ammoClass, except)
    local total, slots = 0, {}
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and info.itemID ~= except then
                local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(info.itemID)
                if classID == Enum.ItemClass.Projectile and subClassID == ammoClass then
                    total = total + (info.stackCount or 0)
                    slots[#slots + 1] = { bag, slot, info.itemID, info.stackCount or 0 }
                end
            end
        end
    end
    return total, slots
end

-- How much of the merchant's too weak ammo to buy: only when no fitting ammo is left, up to the
-- reserve. short = fitting ammo is below the target (worth a message).
local function WeakAmmoNeed(ammoClass, target)
    local total, slots = AmmoInBags(ammoClass)
    local tier, fitting = FittingLevel(), 0
    for _, entry in ipairs(slots) do
        if (MinLevel(entry[3]) or 0) >= tier then fitting = fitting + entry[4] end
    end
    local need = fitting == 0 and math.max(math.min(AMMO_RESERVE, target) - total, 0) or 0
    return need, fitting < target
end

-- ammo in the bags worse than best (lower required level)
local function OldAmmo(ammoClass, best)
    local bestLevel = MinLevel(best) or 0
    local total, list = 0, {}
    local _, slots = AmmoInBags(ammoClass, best)
    for _, entry in ipairs(slots) do
        if (MinLevel(entry[3]) or 0) < bestLevel then
            total = total + entry[4]
            list[#list + 1] = entry
        end
    end
    return total, list
end

-- ask before discarding old ammo (it can't be sold, vendor price 0); only on Yes
local discardClass, discardBest
local function OfferDiscard(ammoClass, best)
    local total, list = OldAmmo(ammoClass, best)
    if total == 0 then return end
    local names = {}
    for _, entry in ipairs(list) do
        local name = C_Item.GetItemNameByID(entry[3]) or ("Item " .. entry[3])
        if not tContains(names, name) then names[#names + 1] = name end
    end
    discardClass, discardBest = ammoClass, best
    StaticPopup_Show("MEREDANUI_DISCARD_AMMO", ("%d× %s"):format(total, table.concat(names, ", ")))
end

local function DiscardOldAmmo()
    if not (discardClass and discardBest) or InCombatLockdown() then return end
    local _, list = OldAmmo(discardClass, discardBest)
    local i = 0
    local function Next()
        i = i + 1
        local entry = list[i]
        if not entry or CursorHasItem() then return end
        C_Container.PickupContainerItem(entry[1], entry[2])
        if CursorHasItem() then DeleteCursorItem() end
        ns.After("Timer AutoBuy.lua:137", 0.2, Next)
    end
    Next()
end

StaticPopupDialogs["MEREDANUI_DISCARD_AMMO"] = {
    text = L["Throw away old ammo? (%s)"],
    button1 = YES, button2 = NO,
    OnAccept = DiscardOldAmmo,
    showAlert = 1, timeout = 0, hideOnEscape = 1, whileDead = 1,
}

local function MerchantIndex(itemID)
    for index = 1, GetMerchantNumItems() do
        if GetMerchantItemID(index) == itemID then return index end
    end
end

-- purchase quantity: round up to Blizzard's step, cap by gold and vendor stock
local function Quantity(index, need) -- also used by the crafting queue (NPC/Merchant.lua)
    local info = C_MerchantFrame.GetItemInfo(index)
    if not info or need <= 0 then return 0 end
    local step = math.max(info.stackCount or 1, 1)
    local quantity = math.ceil(need / step) * step
    if info.price and info.price > 0 then
        local affordable = math.floor(GetMoney() / (info.price / step) / step) * step
        quantity = math.min(quantity, affordable)
    end
    if info.numAvailable and info.numAvailable >= 0 then
        quantity = math.min(quantity, info.numAvailable * step)
    end
    return quantity, info.price / step
end

-- buy in portions (at most one stack per purchase, staggered)
local function Buy(index, quantity)
    local maxStack = math.max(GetMerchantItemMaxStack(index) or quantity, 1)
    local delay = 0
    while quantity > 0 do
        local portion = math.min(quantity, maxStack)
        ns.After("Timer AutoBuy.lua:177", delay, function()
            if MerchantFrame and MerchantFrame:IsShown() then BuyMerchantItem(index, portion) end
        end)
        quantity = quantity - portion
        delay = delay + 0.3
    end
end

ns.MerchantQuantity, ns.MerchantBuy = Quantity, Buy

local equipAfter   -- item ID of new ammo to equip after purchase
local discardAfter -- ammo class: after equipping, offer to discard the old ammo

local function Run(retry)
    if not Enabled() or not (MerchantFrame and MerchantFrame:IsShown()) then return end
    local bought = {}
    local spent = 0
    local function Purchase(index, itemID, need)
        local quantity, unitPrice = Quantity(index, need)
        if quantity <= 0 then return end
        Buy(index, quantity)
        spent = spent + quantity * (unitPrice or 0)
        bought[#bought + 1] = ("%d× %s"):format(quantity, C_Item.GetItemNameByID(itemID) or ("Item " .. itemID))
    end

    -- ammo
    local _, class = UnitClass("player")
    local target = ns.AutoBuyAmount("ammo", ns.AUTOBUY_AMMO_DEFAULT)
    local ammoClass = class == "HUNTER" and target > 0 and WantedAmmoClass()
    if ammoClass then
        local index, missing = BestAmmo(ammoClass)
        if missing and not retry then
            ns.After("Timer AutoBuy.lua:209", 0.6, function() Run(true) end) -- wait for item data, then rerun everything
            return
        end
        local itemID = index and GetMerchantItemID(index)
        if itemID and (MinLevel(itemID) or 0) < FittingLevel() then
            -- missing: a better kind may be on sale, its data just hasn't arrived
            local need, short = 0, false
            if not missing then need, short = WeakAmmoNeed(ammoClass, target) end
            if need > 0 then
                Purchase(index, itemID, need)
                local ok, slot = pcall(GetInventorySlotInfo, "AmmoSlot")
                if ok and slot and not GetInventoryItemID("player", slot) then equipAfter = itemID end
            elseif short then
                ns.Print(L["This merchant has no ammunition for your level."])
            end
        elseif itemID then
            -- worse ammo in the bags doesn't count (it can be discarded)
            local old = OldAmmo(ammoClass, itemID)
            local have = old > 0 and C_Item.GetItemCount(itemID) or AmmoInBags(ammoClass)
            Purchase(index, itemID, target - have)
            if old > 0 then equipAfter, discardAfter = itemID, ammoClass end
            -- better than the equipped ammo -> equip after purchase
            local ok, slot = pcall(GetInventorySlotInfo, "AmmoSlot")
            local equipped = ok and slot and GetInventoryItemID("player", slot)
            if equipped ~= itemID and (not equipped or (MinLevel(itemID) or 0) >= (MinLevel(equipped) or 0)) then
                equipAfter = itemID
            end
        end
    end

    -- reagents of the player's class
    for _, reagent in ipairs(ns.CLASS_REAGENTS[class] or {}) do
        if reagent.item and reagent.buy then
            local wanted = ns.AutoBuyAmount(reagent.item, reagent.buy)
            local index = wanted > 0 and MerchantIndex(reagent.item)
            if index then Purchase(index, reagent.item, wanted - C_Item.GetItemCount(reagent.item)) end
        end
    end

    -- enough of the better kind already (nothing bought): equip right away
    if equipAfter and C_Item.GetItemCount(equipAfter) > 0 and not InCombatLockdown() and #bought == 0 then
        C_Item.EquipItemByName(equipAfter)
        if discardAfter then OfferDiscard(discardAfter, equipAfter) end
        equipAfter, discardAfter = nil, nil
    end

    if #bought > 0 then
        ns.Print(L["Restocked: %s (%s)."]:format(table.concat(bought, ", "), GetMoneyString(math.floor(spent), true)))
    end
end

-- only once per vendor visit (a second run would not count purchases still in transit)
local ranThisVisit
ns:On("MERCHANT_SHOW", "AutoBuy.lua:262", function()
    if not Enabled() or ranThisVisit then return end
    ranThisVisit = true
    ns.After("Timer AutoBuy.lua:265", 0.3, function() Run(false) end)
end)
ns:On("MERCHANT_CLOSED", "AutoBuy.lua:267", function() ranThisVisit = nil end)

-- equip new ammo once it arrives in the bags (out of combat)
ns:On("BAG_UPDATE_DELAYED", "AutoBuy.lua:270", function()
    if not equipAfter or InCombatLockdown() or C_Item.GetItemCount(equipAfter) == 0 then return end
    local itemID, ammoClass = equipAfter, discardAfter
    equipAfter, discardAfter = nil, nil
    C_Item.EquipItemByName(itemID)
    if ammoClass then ns.After("Timer AutoBuy.lua:275", 0.5, function() OfferDiscard(ammoClass, itemID) end) end
end)
