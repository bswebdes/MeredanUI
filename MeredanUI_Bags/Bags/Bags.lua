-- Bags: one window replacing Blizzard's individual bags. Category sections flow left to right,
-- "New" on top and every free slot at the bottom (like one big bag).
--
--   +- Bags --------------------------- [] 42  [x] -+
--   | [Search ..................................]   |
--   | New              Gear                          |
--   | [#][#]           [#][#][#][#]                  |
--   | Flasks           Herbs            Consumable    |
--   | [#][#]           [#][#][#]        [#][#]        |
--   | Junk                                            |
--   | [#]                                             |
--   | Free                                            |
--   | [ ][ ][ ][ ][ ][ ][ ][ ][ ][ ]                  |
--   | 12,345 g                                        |
--   +-------------------------------------------------+
--
-- Category priority: see CategoryFor. Bears database = BagsData.lua (herbs, ore, flasks ...).
-- Item buttons use Blizzard's ContainerFrameItemButtonTemplate, so use, drag, sell, tooltips and
-- comparisons work as usual - in combat too.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Bags") -- module MeredanUI_Bags
local L = ns.L

local SIZE = 36                  -- item buttons
local GAP, PAD = 6, 14
local HEADER = 16                -- section header height
local SECTION_GAP = 10           -- gap between sections
local FLOW_MAX_SLOTS = 20 -- category view width in slots: starts at the width setting, widens while too tall
local FLOW_WIDTHS = { narrow = 10, medium = 14, wide = 18 }
local BAGS = { 0, 1, 2, 3, 4, 5 } -- backpack, bags 1-4, reagent bag
local REAGENT_BAG = 5
-- Forever has the classic keyring (own tab, only while it holds keys)
local KEYRING = ns.IS_FOREVER and Enum.BagIndex and Enum.BagIndex.Keyring or nil
if KEYRING then BAGS[#BAGS + 1] = KEYRING end
local view = "bags" -- tab: "bags" (all bags incl. the reagent bag - categories sort it), "keys" (keyring)

local function ViewOf(bag)
    if bag == KEYRING then return "keys" end
    return "bags"
end

-- what sits in a bag slot decides, not the slot: Forever also takes a normal bag in the reagent slot
local function IsReagentBag(bag)
    local id = GetInventoryItemID("player", C_Container.ContainerIDToInventoryID(bag))
    if not id then return bag == REAGENT_BAG end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    return classID == Enum.ItemClass.Container and subclassID == Enum.ItemContainerSubclass.Reagent
end

local function HasKeys()
    if not (KEYRING and C_ActionBar.ShouldShowKeyring and C_ActionBar.ShouldShowKeyring()) then return false end
    for slot = 1, C_Container.GetContainerNumSlots(KEYRING) do
        if C_Container.GetContainerItemID(KEYRING, slot) then return true end
    end
    return false
end

-- special bags (quiver, ammo pouch, soul/herb bags ...): only accept matching items. The reagent bag
-- is not one of them here: its free slots count as normal free slots, so it just reads as part of
-- the bags.
local function IsSpecialBag(bag)
    if bag == 0 or bag == REAGENT_BAG or bag == KEYRING then return false end
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    return family ~= nil and family ~= 0
end

local NEW, JUNK, OTHER, FREE = "New", "Junk", "Other", "Free"
-- favorites live in the custom-category table under this key, so dropping onto the header works too
local FAV = "Favorites"
-- free slots in special bags (quiver, ammo pouch, soul/herb bags ...) are counted separately:
-- they only accept matching items, so they don't belong to "Free"
local QUIVER, SPECIAL = "Quiver", "Special bags"
local AMMO_FAMILIES = { [1] = true, [2] = true } -- quiver (arrows), ammo pouch (bullets)
-- heading for the empty slots of special bags: the bags' own names ("Small Ammo Pouch"), set by Collect
local specialLabel
local function SectionLabel(key)
    if (key == QUIVER or key == SPECIAL) and specialLabel then return specialLabel end
    return L[key]
end
local isEquipKey = {} -- gear sections (head, finger, two-hand ...): show item level, sorted early

local hidden = CreateFrame("Frame")
hidden:Hide()

local window, content, searchBox, freeText, goldText
local bagSlots = {} -- bag bar bottom right
local holders, buttons = {}, {}  -- holders[bag]: frame with ID = bag number; buttons[bag][slot]
local headers = {}               -- header pool
local categoryOf                 -- item ID -> Bears category (built on first open)
local dirty = true
local openedBy -- NPC window that opened the bags (only it closes them again)

local function Enabled() return ns.ModuleOn("bags") end

-- Categories ----------------------------------------------------------------------------------

local function BuildLookup()
    categoryOf = {}
    for key, ids in pairs(ns.BAG_CATEGORY_ITEMS or {}) do
        for _, id in ipairs(ids) do categoryOf[id] = key end
    end
end

local function CustomCategories()
    ns.root.bagCategories = ns.root.bagCategories or {}
    return ns.root.bagCategories
end

-- Favorites, protected and junk marks belong to the character (a warrior sells the milk a mage
-- keeps). Favorites used to sit in the account-wide categories: each character takes those over
-- once, then keeps its own.
local function Favorites()
    local char = ns.char
    if not char then return {} end
    char.bagFavorites = char.bagFavorites or {}
    if not char.bagFavoritesTaken then
        char.bagFavoritesTaken = true
        for itemID, category in pairs(CustomCategories()) do
            if category == FAV then char.bagFavorites[itemID] = true end
        end
    end
    return char.bagFavorites
end
function ns.BagFavorite(itemID) return itemID ~= nil and Favorites()[itemID] == true end
local function SetFavorite(itemID, on)
    Favorites()[itemID] = on or nil
    if on and ns.SetBagJunk then ns.SetBagJunk(itemID, false) end -- a favorite is never junk
end

-- New items (like BetterBags' "Recent Items"): each newly received item stays in "New" for
-- 5 minutes. Items are re-sorted only on close or via Sort, so nothing jumps while the bag is open.
local NEW_ITEM_TIME = 300
local recent = {}   -- item GUID -> time it became new
local known         -- GUIDs already in the bags (nil until the first scan)
local slotGUID = {} -- GUID per slot from the last scan (bag * 1000 + slot)

-- one reused location: CreateFromBagAndSlot builds a new table with every mixin method per call
local slotLocation = ItemLocation:CreateEmpty()
local function SlotLocation(bag, slot)
    slotLocation:SetBagAndSlot(bag, slot)
    return slotLocation
end
local function ItemGUID(bag, slot)
    local location = SlotLocation(bag, slot)
    return location:IsValid() and C_Item.GetItemGUID(location) or nil
end

-- scan bags: anything not seen before is new (even without Blizzard's new flag)
-- New item glow: Blizzard's soft round atlas glow (sized for its 37 px button) doesn't fit our
-- square item frame. Keep Blizzard's pulse animation, but on a square tint over the icon.
local function SquareNewItemGlow(button, quality)
    local glow, flash = button.NewItemTexture, button.flash
    if not (glow and button.icon) then return end
    if not button.muiSquareGlow then
        button.muiSquareGlow = true
        glow:ClearAllPoints()
        glow:SetAllPoints(button.icon)
        if flash then
            flash:ClearAllPoints()
            flash:SetAllPoints(button.icon)
            flash:SetColorTexture(1, 1, 1, 0.45)
        end
    end
    if not glow:IsShown() then return end
    local r, g, b = 1, 1, 1
    if quality and quality >= Enum.ItemQuality.Uncommon then
        r, g, b = C_Item.GetItemQualityColor(quality)
    end
    glow:SetColorTexture(r, g, b, 0.3)
end

local function ScanNewItems()
    local now, seen = time(), {}
    wipe(slotGUID)
    for _, bag in ipairs(BAGS) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local guid = ItemGUID(bag, slot)
            slotGUID[bag * 1000 + slot] = guid
            if guid then
                seen[guid] = true
                if not recent[guid] and ((known and not known[guid]) or C_NewItems.IsNewItem(bag, slot)) then
                    recent[guid] = now
                end
            end
        end
    end
    known = seen
end

local function ExpireNewItems()
    local now = time()
    for guid, since in pairs(recent) do
        if now - since >= NEW_ITEM_TIME or not (known and known[guid]) then recent[guid] = nil end
    end
end

-- Category of an item - priority like BetterBags with "Bears Ultimate":
-- favorite > New > equipment set > custom > tools > Bears > junk > equip slot > item type
local function CategoryFor(bag, slot, info)
    if ns.BagFavorite(info.itemID) then return FAV end
    if ns.BagJunkMarked and ns.BagJunkMarked(info.itemID) then return JUNK end -- marked as junk (Junk.lua)
    local guid = slotGUID[bag * 1000 + slot]
    if guid and recent[guid] then return NEW end
    local inSet, setList = C_Container.GetContainerItemEquipmentSetInfo(bag, slot)
    if inSet and setList and setList ~= "" then
        return L["Gear: %s"]:format(strsplit(",", setList))
    end
    local custom = CustomCategories()[info.itemID]
    if custom and custom ~= FAV then return custom end -- FAV: the old account-wide favorites
    -- profession tools (fishing pole, skinning knife, mining pick ...) always together rather than
    -- split by weapon type; detection shared with ToolGuard.lua
    if ns.IsProfessionTool and ns.IsProfessionTool(info.itemID) then return "Tools" end
    local bears = categoryOf[info.itemID]
    if bears then return bears end
    if info.quality == Enum.ItemQuality.Poor then return JUNK end
    local _, itemType, subType, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(info.itemID)
    if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
        local slotName = _G[equipLoc]
        if slotName and slotName ~= "" then
            if classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Weapon then isEquipKey[slotName] = true end
            return slotName
        end
    end
    -- consumables and trade goods by subtype (food & drink, potion, cloth, herb ...): the Bears list
    -- covers mostly new Retail items, so on Forever everything would land in one pile
    -- (not for generic/other subtypes: consumable 0 and 8, trade goods 11 - those keep the class)
    local generic = (classID == Enum.ItemClass.Consumable and (subClassID == 0 or subClassID == 8))
        or (classID == Enum.ItemClass.Tradegoods and subClassID == 11)
    if (classID == Enum.ItemClass.Consumable or classID == Enum.ItemClass.Tradegoods)
        and not generic and subType and subType ~= "" and subType ~= itemType then
        return subType
    end
    return itemType or (classID and C_Item.GetItemClassInfo(classID)) or OTHER
end

-- section order: favorites, New, gear, then alphabetical, junk and free at the end
local function SectionOrder(a, b)
    local function Rank(key)
        if key == FAV then return 0 elseif key == NEW then return 1 elseif isEquipKey[key] then return 2
        elseif key == JUNK then return 4 elseif key == FREE then return 5
        elseif key == QUIVER or key == SPECIAL then return 6 end
        return 3
    end
    local ra, rb = Rank(a), Rank(b)
    if ra ~= rb then return ra < rb end
    return L[a] < L[b]
end

-- Own order (#217, arranged by dragging): bagCategoryOrder lists category keys. Locked categories
-- (bagCategoryLocked[key] = place) keep their place while others come and go: a positive place counts
-- from the top, a negative one from the bottom (-1 = last). Shared by all characters, unless one
-- keeps its own (#244).
local ORDER_FIELDS = { "bagCategoryOrder", "bagCategoryMoved", "bagCategoryLocked" }
local function OrderStore()
    if ns.char and ns.char.bagOrderOwn then return ns.char end
    return ns.root or {}
end

local function PlaceLocked(out, present)
    local locked = OrderStore().bagCategoryLocked
    if not locked then return out end
    local top, bottom = {}, {}
    for key, place in pairs(locked) do
        if present[key] then
            for i = #out, 1, -1 do if out[i] == key then table.remove(out, i) end end
            local list = place > 0 and top or bottom
            list[#list + 1] = { key = key, n = math.abs(place) }
        end
    end
    table.sort(top, function(a, b) return a.n < b.n end)
    table.sort(bottom, function(a, b) return a.n < b.n end)
    for _, entry in ipairs(top) do table.insert(out, math.min(entry.n, #out + 1), entry.key) end
    for _, entry in ipairs(bottom) do table.insert(out, math.max(1, #out + 2 - entry.n), entry.key) end
    return out
end

-- Every category that exists in Forever, in the bags or not. The names come from the client, like in
-- CategoryFor; the subclasses are the ones Forever items really use.
local EQUIP_SLOTS = { "HEAD", "NECK", "SHOULDER", "BODY", "CHEST", "WAIST", "LEGS", "FEET", "WRIST", "HAND", "FINGER",
    "TRINKET", "CLOAK", "WEAPON", "SHIELD", "RANGED", "2HWEAPON", "TABARD", "WEAPONMAINHAND", "WEAPONOFFHAND",
    "HOLDABLE", "THROWN", "RANGEDRIGHT", "RELIC" }
local SUBCLASSES = {
    [Enum.ItemClass.Consumable] = { 1, 2, 3, 4, 5, 6, 7, 14 },
    [Enum.ItemClass.Tradegoods] = { 0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 12 },
}
local ITEM_CLASSES = { Enum.ItemClass.Consumable, Enum.ItemClass.Reagent, Enum.ItemClass.Tradegoods, Enum.ItemClass.Recipe,
    Enum.ItemClass.Questitem, Enum.ItemClass.Miscellaneous }
local catalog
local function Catalog()
    if catalog then return catalog end
    catalog = { [FAV] = true, [NEW] = true, [JUNK] = true, Tools = true, [SPECIAL] = true }
    local function Add(name)
        if name and name ~= "" then catalog[name] = true end
    end
    for key in pairs(ns.BAG_CATEGORY_ITEMS or {}) do Add(key) end
    for _, slot in ipairs(EQUIP_SLOTS) do
        local name = _G["INVTYPE_" .. slot]
        Add(name)
        if name and name ~= "" then isEquipKey[name] = true end
    end
    Add(_G.INVTYPE_AMMO)
    Add(_G.INVTYPE_BAG)
    for _, classID in ipairs(ITEM_CLASSES) do Add(C_Item.GetItemClassInfo(classID)) end
    for classID, subs in pairs(SUBCLASSES) do
        for _, subID in ipairs(subs) do
            local name = C_Item.GetItemSubClassInfo(classID, subID)
            if name and not name:find("(", 1, true) then Add(name) end -- "Trade Goods (OBSOLETE)"
        end
    end
    return catalog
end

-- categories that exist right now: the catalog, the player's own ones and the equipment sets
local function KnownCategories()
    local known = {}
    for key in pairs(Catalog()) do known[key] = true end
    for _, name in pairs(CustomCategories()) do known[name] = true end
    for _, id in ipairs(C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs() or {}) do
        local name = C_EquipmentSet.GetEquipmentSetInfo(id)
        if name then known[L["Gear: %s"]:format((strsplit(",", name)))] = true end
    end
    return known
end

-- puts the keys of full that out lacks right behind the one they follow in full
local function Weave(out, full)
    local has = {}
    for _, key in ipairs(out) do has[key] = true end
    for i, key in ipairs(full) do
        if not has[key] then
            local pos = 0
            for index, other in ipairs(out) do if other == full[i - 1] then pos = index break end end
            table.insert(out, pos + 1, key)
            has[key] = true
        end
    end
    return out
end

-- The order of all categories, also the ones that are empty right now: without them a category lost
-- its place as soon as another one was moved while it was empty (#243).
local fullOrder, fullHas
local function FullOrder(present)
    if fullOrder then
        local complete = true
        for key in pairs(present) do if not fullHas[key] then complete = false break end end
        if complete then return fullOrder end
    end
    local known = KnownCategories()
    for key in pairs(present) do known[key] = true end
    local default = {}
    local saved = OrderStore().bagCategoryOrder or {}
    for _, key in ipairs(saved) do known[key] = true end
    for key in pairs(known) do default[#default + 1] = key end
    table.sort(default, SectionOrder)
    local out, has = {}, {}
    for _, key in ipairs(saved) do
        if not has[key] then out[#out + 1], has[key] = key, true end
    end
    fullOrder, fullHas = #out > 0 and Weave(out, default) or default, known
    return fullOrder
end

local function OrderKeys(keys)
    local present, out = {}, {}
    for _, key in ipairs(keys) do present[key] = true end
    for _, key in ipairs(FullOrder(present)) do
        if present[key] then out[#out + 1] = key end
    end
    return PlaceLocked(out, present)
end

-- Item buttons --------------------------------------------------------------------------------

local function QualityColor(quality)
    if quality then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        if r then return r, g, b end
    end
    return 1, 1, 1
end

local BAG_SCALES = { small = 0.85, medium = 1, large = 1.2 }
function ns.BagScale() return BAG_SCALES[ns.db and ns.db.bagSize] or 1 end
function ns.ApplyBagSize()
    if ns.PlaceBagWindow then ns.PlaceBagWindow() end
    if ns.PlaceBankWindow then ns.PlaceBankWindow() end
end

local function StyleButton(button)
    button:SetSize(SIZE, SIZE)
    button.emptyBackgroundAtlas = nil -- empty slots: our slot background instead of Blizzard's art
    ns.AddSlotBackground(button)
    button.muiBorder = ns.AddItemFrame(button)
    -- inner 2px edge in the same color: with the outer edge a 3px frame for quality/quest items.
    -- On its own frame above the cooldown swipe, which would otherwise darken it.
    local edgeFrame = CreateFrame("Frame", nil, button)
    edgeFrame:SetAllPoints()
    edgeFrame:SetFrameLevel((button.Cooldown and button.Cooldown:GetFrameLevel() or button:GetFrameLevel()) + 1)
    button.muiBorderInner = ns.AddBorder(edgeFrame, true, 2)
    local normal = button:GetNormalTexture()
    if normal then normal:SetAlpha(0) end
    -- our border shows quality. Blizzard turns IconBorder back on for the reagent bag (light frame
    -- around cloth, ore ...), so keep it at zero alpha whatever sets it
    if button.IconBorder then
        button.IconBorder:SetAlpha(0)
        ns.Hook("Hook Bags.lua:408", button.IconBorder, "SetAlpha", function(border, alpha) if alpha ~= 0 then border:SetAlpha(0) end end)
    end
    ns.InsetItemIcon(button, button.icon)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- Forever resets tex coords to (0, 1, 0, 1) on every icon change (SetItemButtonTexture):
    -- crop again, otherwise the icons' beveled edge comes back
    ns.Hook("Hook Bags.lua:414", button.icon, "SetTexCoord", function(icon, left)
        if left ~= 0.08 then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    end)
    local pushed = button:GetPushedTexture()
    if pushed then
        pushed:SetColorTexture(1, 1, 1, 0.2)
        pushed:SetAllPoints()
    end
    local highlight = button:GetHighlightTexture()
    if highlight then
        highlight:SetColorTexture(1, 1, 1, 0.15)
        highlight:SetAllPoints()
    end
    -- search dimming: own texture instead of SetMatchesSearch (see UpdateButton)
    button.muiSearchDim = button:CreateTexture(nil, "OVERLAY", nil, 7)
    button.muiSearchDim:SetAllPoints()
    button.muiSearchDim:SetColorTexture(0, 0, 0, 0.8)
    button.muiSearchDim:Hide()
    if button.Count then
        button.Count:SetFont(ns.STYLE.font, ns.FontPx(12), "OUTLINE")
        button.Count:ClearAllPoints()
        -- on the icon, not the button edge: the inner border sits on its own higher frame
        -- (edgeFrame) and would cut off the bottom of the digits
        button.Count:SetPoint("BOTTOMRIGHT", button.icon, "BOTTOMRIGHT", 0, 1)
    end
    button.muiLevel = ns.CreateText(button, 11, "LEFT", "OUTLINE")
    button.muiLevel:SetPoint("BOTTOMLEFT", button.icon, "BOTTOMLEFT", 0, 1)
    -- upgrade arrow (Upgrades.lua) with a dark shadow so it stands out on any icon
    button.muiUpgrade = CreateFrame("Frame", nil, button)
    button.muiUpgrade:SetSize(18, 18)
    button.muiUpgrade:SetPoint("TOPLEFT", 1, -1)
    button.muiUpgrade:SetFrameLevel(button:GetFrameLevel() + 5)
    local shadow = ns.UI.Icon(button.muiUpgrade, "Upgrade", 18, { 0, 0, 0, 0.9 })
    shadow:SetPoint("CENTER", 1, -1)
    shadow:SetDrawLayer("OVERLAY", 1)
    local arrow = ns.UI.Icon(button.muiUpgrade, "Upgrade", 18, ns.UPGRADE_COLOR)
    arrow:SetPoint("CENTER")
    arrow:SetDrawLayer("OVERLAY", 2)
    button.muiUpgrade:Hide()
    -- "fills empty slot" (Upgrades.lua): Surf Green border, dot top left, gentle pulse
    local fill = CreateFrame("Frame", nil, button)
    fill:SetAllPoints()
    fill:SetFrameLevel(button:GetFrameLevel() + 4)
    local edges = ns.AddBorder(fill, true, 2)
    for _, edge in ipairs(edges) do edge:SetVertexColor(unpack(ns.UI.ACCENT)) end
    local dot = fill:CreateTexture(nil, "OVERLAY", nil, 2)
    dot:SetSize(7, 7)
    dot:SetPoint("TOPLEFT", 3, -3)
    dot:SetColorTexture(unpack(ns.UI.ACCENT))
    local dotShadow = fill:CreateTexture(nil, "OVERLAY", nil, 1)
    dotShadow:SetPoint("TOPLEFT", dot, -1, 1)
    dotShadow:SetPoint("BOTTOMRIGHT", dot, 1, -1)
    dotShadow:SetColorTexture(0, 0, 0, 1)
    local pulse = fill:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.35)
    fade:SetDuration(1.2)
    fade:SetSmoothing("IN_OUT")
    ns.SetScript(fill, "OnShow", "OnShow Bags.lua:474", function() pulse:Play() end)
    ns.SetScript(fill, "OnHide", "OnHide Bags.lua:475", function() pulse:Stop() end)
    fill:Hide()
    button.muiFill = fill
end

-- "BoE" in the top right corner: bind on equip and not bound yet (sell it at the auction house,
-- not to a vendor). The bind type comes with the item data (cached per item); guild bank items are
-- never bound, so there the bind type alone decides.
local BIND_ON_EQUIP = 2
local bindTypes = {}
local function BindType(itemID)
    local known = bindTypes[itemID]
    if known ~= nil then return known end
    local bindType = select(14, C_Item.GetItemInfo(itemID))
    if bindType then bindTypes[itemID] = bindType end -- nil while the item data loads: ask again
    return bindType
end
local function SetBoE(button, info)
    local show = ns.db.bagsBoE ~= false and info and info.itemID and not info.isBound
        and BindType(info.itemID) == BIND_ON_EQUIP or false
    if not show then
        if button.muiBoE then button.muiBoE:Hide() end
        return
    end
    if not button.muiBoE then
        button.muiBoE = ns.CreateText(button, 9, "RIGHT", "OUTLINE")
        button.muiBoE:SetPoint("TOPRIGHT", button.icon, "TOPRIGHT", -1, -2)
        button.muiBoE:SetTextColor(0.55, 0.85, 0.55) -- soft green: still yours to trade
        button.muiBoE:SetText(L["BoE"])
    end
    button.muiBoE:Show()
end

-- Badges of plugins (MeredanUI_API.AddBagBadge) on a layer of their own above the slot: the slot
-- button itself never gets plugin code. One text or icon per position, made on first use.
local BADGE_OFFSET = {
    TOPLEFT = { 2, -2 }, TOP = { 0, -2 }, TOPRIGHT = { -2, -2 }, LEFT = { 2, 0 }, CENTER = { 0, 0 },
    RIGHT = { -2, 0 }, BOTTOMLEFT = { 2, 2 }, BOTTOM = { 0, 2 }, BOTTOMRIGHT = { -2, 2 },
}
local badgeItem = {}

local function BadgeSpot(button, point)
    local layer = button.muiBadges
    if not layer then
        layer = CreateFrame("Frame", nil, button)
        layer:SetAllPoints(button.icon)
        layer:SetFrameLevel(button:GetFrameLevel() + 7)
        layer.spots = {}
        button.muiBadges = layer
    end
    local spot = layer.spots[point]
    if not spot then
        local x, y = BADGE_OFFSET[point][1], BADGE_OFFSET[point][2]
        spot = {}
        spot.text = ns.CreateText(layer, 10, "CENTER", "OUTLINE")
        spot.text:SetPoint(point, layer, point, x, y)
        spot.icon = layer:CreateTexture(nil, "OVERLAY")
        spot.icon:SetSize(12, 12)
        spot.icon:SetPoint(point, layer, point, x, y)
        layer.spots[point] = spot
    end
    return spot
end

local function PaintBadges(button, info, bag, slot)
    local layer = button.muiBadges
    if layer then
        for _, spot in pairs(layer.spots) do
            spot.text:Hide()
            spot.icon:Hide()
        end
    end
    local handlers = ns.bagBadgeHandlers
    if not (handlers and #handlers > 0 and info and info.itemID) then return end
    badgeItem.itemID, badgeItem.link, badgeItem.quality = info.itemID, info.hyperlink, info.quality
    badgeItem.count, badgeItem.bag, badgeItem.slot = info.stackCount or 1, bag, slot
    for _, handler in ipairs(handlers) do
        local badge = handler(badgeItem)
        if type(badge) == "table" and (badge.text ~= nil or badge.icon ~= nil) then
            local spot = BadgeSpot(button, BADGE_OFFSET[badge.position] and badge.position or "TOP")
            if badge.text ~= nil then -- text wins over an icon at the same place
                spot.text:SetText(tostring(badge.text))
                local color = type(badge.color) == "table" and badge.color or ns.UI.TEXT
                spot.text:SetTextColor(color[1] or 1, color[2] or 1, color[3] or 1)
                spot.text:Show()
            else
                spot.icon:SetTexture(badge.icon)
                spot.icon:Show()
            end
        end
    end
end

local QUEST_COLOR = { 1, 0.82, 0 }
local HEARTH_COLOR = { 0.48, 0.60, 0.42 } -- darker sage: stands out against the light hearthstone icon

-- Border: gold for quest items, sage for hearthstones, quality color from Uncommon up (all 3px),
-- else thin black.
-- Item level on gear and upgrade arrow. Used by the bag, bank and guild bank windows.
function ns.DecorateItemButton(button, info, showLevel, bag, slot)
    local quality = info and info.quality
    local r, g, b
    local strong = false
    if not categoryOf then BuildLookup() end
    if info and button.muiQuest then
        r, g, b, strong = QUEST_COLOR[1], QUEST_COLOR[2], QUEST_COLOR[3], true
    elseif info and categoryOf[info.itemID] == "Hearthstones" then
        r, g, b, strong = HEARTH_COLOR[1], HEARTH_COLOR[2], HEARTH_COLOR[3], true
    elseif quality and quality >= Enum.ItemQuality.Uncommon then
        r, g, b = QualityColor(quality)
        strong = true
    end
    ns.PaintItemEdges(button.muiBorder, r, g, b, 1) -- plain: material edge
    for _, edge in ipairs(button.muiBorderInner) do
        if strong then edge:SetVertexColor(r, g, b, 1) end
        edge:SetShown(strong)
    end

    button.muiLevel:SetText("")
    if info and showLevel then
        -- no bag slot (guild bank): item level from the link
        local level = bag and C_Item.GetCurrentItemLevel(SlotLocation(bag, slot))
            or (info.hyperlink and C_Item.GetDetailedItemLevelInfo(info.hyperlink))
        if level and level > 1 then
            button.muiLevel:SetText(level)
            button.muiLevel:SetTextColor(QualityColor(quality))
        end
    end
    local fills = info and info.hyperlink and ns.FillsEmptySlot and ns.FillsEmptySlot(info.hyperlink)
    if button.muiFill then button.muiFill:SetShown(fills and true or false) end
    -- empty slot: marker instead of arrow (no meaningful percentage against nothing)
    local upgrade = not fills and info and info.hyperlink and ns.UpgradePercent and ns.UpgradePercent(info.hyperlink) -- also in "New"
    -- any gain counts, also "slightly better" (more stamina/armor while leveling)
    button.muiUpgrade:SetShown(upgrade and upgrade > 0 or false)
    SetBoE(button, info)
    PaintBadges(button, info, bag, slot)
end

ns.StyleBagButton = StyleButton -- also used by the bank window (Bank.lua)

local CategoryMenu, Layout, StartArrange -- defined below

-- At a merchant a right-click sells. Slots with a protected item or profession tool (ToolGuard.lua)
-- don't take right-clicks there, so Blizzard's click handler never runs. OnMouseUp still fires and
-- shows the menu or the warning. RegisterForClicks writes no Lua field, so nothing gets tainted.
local atMerchant = false
local function SyncSaleLock(button)
    local lock = atMerchant and ns.SaleLocked ~= nil and ns.SaleLocked(button.muiItemID) or false
    if lock == (button.muiSaleLock or false) then return end
    button.muiSaleLock = lock
    if lock then
        button:RegisterForClicks("LeftButtonUp")
    else
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp") -- Blizzard's own (ContainerFrameItemButtonMixin:OnLoad)
    end
end
function ns.SyncSaleLocks()
    for _, list in pairs(buttons) do
        for _, button in pairs(list) do SyncSaleLock(button) end
    end
end
ns:On("MERCHANT_SHOW", "Bags.lua:636", function() atMerchant = true ns.SyncSaleLocks() end)
ns:On("MERCHANT_CLOSED", "Bags.lua:637", function() atMerchant = false ns.SyncSaleLocks() end)

-- Buttons are only ever created out of combat. Created in combat, the template's OnLoad runs in our
-- tainted execution and the button stays tainted until reload: every right-click on it is blocked
-- (UseContainerItem), in and after combat (taint.log, #118). So all slots get their buttons at login
-- and when a bag changes; a slot that still has none in combat is skipped until combat ends.
local missingInCombat = false
local function GetButton(bag, slot)
    buttons[bag] = buttons[bag] or {}
    local button = buttons[bag][slot]
    if button then return button end
    if InCombatLockdown() then
        missingInCombat = true
        return nil
    end
    local holder = holders[bag]
    if not holder then
        -- Blizzard's buttons read the bag number from the parent frame
        holder = CreateFrame("Frame", "MeredanUIBagHolder" .. bag, content)
        holder:SetID(bag)
        holder:SetAllPoints()
        holders[bag] = holder
    end
    button = CreateFrame("ItemButton", "MeredanUIBagItem" .. bag .. "_" .. slot, holder, "ContainerFrameItemButtonTemplate")
    -- No SetBagID: the value would come from addon code (taint) and Blizzard then blocks using the
    -- item in combat. Without bagID, GetBagID reads the parent's ID (holder:SetID), like Bagnon/Baganator.
    button:SetID(slot)
    -- Like Bagnon: drop the template's OnShow/OnEvent. They would run Blizzard code (item-context
    -- callback registration, item-info updates) in our tainted execution whenever we show the button;
    -- UpdateButton refreshes everything itself.
    ns.SetScript(button, "OnShow", "OnShow Bags.lua:667", nil)
    ns.SetScript(button, "OnEvent", "OnEvent Bags.lua:668", nil)
    StyleButton(button)
    -- Alt+right-click: custom category (Blizzard doesn't use Alt+right-click).
    -- PostClick, not HookScript("OnClick"): hooking OnClick from addon code taints Blizzard's click
    -- handler, so using items in combat gets blocked (UseContainerItem forbidden). Bagnon does the same.
    ns.SetScript(button, "PostClick", "PostClick Bags.lua:673", function(self, mouse)
        if mouse == "RightButton" and IsAltKeyDown() and self.muiItemID then CategoryMenu(self) end
    end)
    ns.HookScript(button, "OnMouseUp", "OnMouseUp Bags.lua:676", function(self, mouse)
        if mouse ~= "RightButton" or not self.muiSaleLock or not self:IsMouseOver() then return end
        local itemID = self.muiItemID
        if IsAltKeyDown() then
            CategoryMenu(self)
        elseif IsShiftKeyDown() and not ns.BagItemMarked(itemID) then
            ns.AllowToolSale(itemID)
        else
            ns.WarnSaleLocked(itemID)
        end
    end)
    buttons[bag][slot] = button
    return button
end

-- Create the buttons of every slot ahead of time, out of combat (see GetButton)
local function EnsureButtons()
    if not content or InCombatLockdown() then return end
    for _, bag in ipairs(BAGS) do
        buttons[bag] = buttons[bag] or {}
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            if not buttons[bag][slot] then GetButton(bag, slot):Hide() end
        end
    end
end

-- Protected (Junk.lua): a small lock in the top left corner
local function SetProtectLock(button, show)
    if not show then
        if button.muiLock then button.muiLock:Hide() end
        return
    end
    if not button.muiLock then
        local frame = CreateFrame("Frame", nil, button)
        frame:SetAllPoints()
        frame:SetFrameLevel(button:GetFrameLevel() + 6)
        local shade = frame:CreateTexture(nil, "OVERLAY", nil, 2)
        shade:SetSize(ns.Snap(14), ns.Snap(14))
        shade:SetPoint("TOPLEFT", ns.Snap(2), -ns.Snap(2))
        shade:SetColorTexture(0, 0, 0, 0.55)
        local lock = ns.UI.Icon(frame, "Lock", 10, { 0.95, 0.92, 0.85 })
        lock:SetDrawLayer("OVERLAY", 3)
        lock:SetPoint("CENTER", shade, "CENTER")
        button.muiLock = frame
    end
    button.muiLock:Show()
end

-- Favorites (setting bagFavCorners): short gold angles on all four corners, just outside the quality
-- border (it stays)
local FAV_COLOR = { 0.95, 0.81, 0.42, 0.8 }
local function SetFavoriteCorners(button, show)
    if not show then
        if button.muiFavCorners then button.muiFavCorners:Hide() end
        return
    end
    if not button.muiFavCorners then
        local frame = CreateFrame("Frame", nil, button)
        frame:SetAllPoints()
        frame:SetFrameLevel(button:GetFrameLevel() + 6)
        local len, thick, out = ns.Snap(6), ns.Snap(2), ns.Snap(2)
        for _, corner in ipairs({ { "TOPLEFT", -1, 1 }, { "TOPRIGHT", 1, 1 }, { "BOTTOMLEFT", -1, -1 }, { "BOTTOMRIGHT", 1, -1 } }) do
            local point, sx, sy = corner[1], corner[2], corner[3]
            local horizontal = frame:CreateTexture(nil, "OVERLAY", nil, 3)
            horizontal:SetColorTexture(unpack(FAV_COLOR))
            horizontal:SetSize(len, thick)
            horizontal:SetPoint(point, frame, point, sx * out, sy * out)
            -- below/above the horizontal one: overlapping see-through gold would be brighter
            local vertical = frame:CreateTexture(nil, "OVERLAY", nil, 3)
            vertical:SetColorTexture(unpack(FAV_COLOR))
            vertical:SetSize(thick, len - thick)
            vertical:SetPoint(point, frame, point, sx * out, sy * (out - thick))
        end
        button.muiFavCorners = frame
    end
    button.muiFavCorners:Show()
end

-- Cooldown swipe and gray icon, like ContainerFrameItemButtonMixin:UpdateCooldown
local function UpdateCooldown(button)
    if button.hasItem then
        local start, duration, enable = C_Container.GetContainerItemCooldown(button:GetBagID(), button:GetID())
        CooldownFrame_Set(button.Cooldown, start, duration, enable)
        local gray = duration and duration > 0 and enable == 0
        SetItemButtonTextureVertexColor(button, gray and 0.4 or 1, gray and 0.4 or 1, gray and 0.4 or 1)
    else
        button.Cooldown:Hide()
    end
end
ns.UpdateBagButtonCooldown = UpdateCooldown

function ns.SetBagButtonSearch(button, match)
    button.muiSearchDim:SetShown(not match)
end

-- showLevel: show item level (default: only in gear sections)
-- Like Bagnon: never run the template's own methods (SetHasItem, UpdateCooldown, UpdateNewItem,
-- SetMatchesSearch, CheckUpdateTooltip ...) from our code. They run Blizzard code in our tainted
-- execution and leave tainted state on the button; using items then got blocked now and then.
-- Only plain fields, textures and the global SetItemButton* helpers.
local UpdateButton
UpdateButton = function(button, info, showLevel)
    local bag, slot = button:GetBagID(), button:GetID()
    if button.muiFreeText then button.muiFreeText:Hide() end -- free-slot count of special bags
    local texture = info and info.iconFileID
    local quality = info and info.quality
    button.hasItem = texture and 1 or nil
    button.readable = info and info.isReadable or nil
    ClearItemButtonOverlay(button)
    SetItemButtonTexture(button, texture)
    -- empty: Blizzard sets its slot art here (bags-item-slot64); our slot background is enough
    if not texture then button.icon:Hide() end
    SetItemButtonQuality(button, quality, info and info.hyperlink, false, info and info.isBound)
    if button.IconBorder then button.IconBorder:SetAlpha(0) end
    SetItemButtonCount(button, info and info.stackCount)
    SetItemButtonDesaturated(button, info and info.isLocked)
    -- quest items get our gold border instead of Blizzard's glow; quest starters keep the "!" badge
    local quest = C_Container.GetContainerItemQuestInfo(bag, slot)
    local starter = quest.questID and not quest.isActive
    button.muiQuest = (quest.questID or quest.isQuestItem) and true or false
    if starter then
        -- only the "!" of Blizzard's badge, at its usual spot: its soft frame doubled our gold border
        local bang, w, h = button.IconQuestTexture, button:GetWidth(), button:GetHeight()
        bang:SetTexture(TEXTURE_ITEM_QUEST_BANG)
        bang:SetTexCoord(9 / 64, 23 / 64, 14 / 64, 57 / 64)
        bang:ClearAllPoints()
        bang:SetPoint("TOPLEFT", button, "TOPLEFT", w * 9 / 64, -h * 14 / 64)
        bang:SetSize(w * 14 / 64, h * 43 / 64)
    end
    button.IconQuestTexture:SetShown(starter and true or false)
    -- new item glow (Blizzard's textures and pulse, recolored by SquareNewItemGlow)
    local isNew = texture and C_NewItems.IsNewItem(bag, slot) or false
    button.BattlepayItemTexture:Hide()
    button.NewItemTexture:SetShown(isNew)
    if isNew then
        if not (button.flashAnim:IsPlaying() or button.newitemglowAnim:IsPlaying()) then
            button.flashAnim:Play()
            button.newitemglowAnim:Play()
        end
    elseif button.flashAnim:IsPlaying() or button.newitemglowAnim:IsPlaying() then
        button.flashAnim:Stop()
        button.newitemglowAnim:Stop()
    end
    SquareNewItemGlow(button, quality)
    button.muiPoor = texture and quality == Enum.ItemQuality.Poor and not info.hasNoValue or false
    button.JunkIcon:SetShown(button.muiPoor and MerchantFrame:IsShown() or false)
    UpdateCooldown(button)
    -- No Blizzard tooltip code from here: GameTooltip refreshes its owner itself every 0.2 s
    -- (owner:UpdateTooltip), outside our execution
    if not texture and GameTooltip:IsOwned(button) then GameTooltip:Hide() end

    if showLevel == nil then showLevel = isEquipKey[button.muiCategory] end
    ns.DecorateItemButton(button, info, showLevel, bag, slot)
    button.muiItemID = info and info.itemID
    SyncSaleLock(button)
    SetFavoriteCorners(button, info and ns.db.bagFavCorners ~= false and ns.BagFavorite(info.itemID) or false)
    SetProtectLock(button, info and ns.BagItemMarked and ns.BagItemMarked(info.itemID) or false)
    button.muiName = info and info.hyperlink and (C_Item.GetItemNameByID(info.itemID) or ""):lower() or ""
end

-- Plugins (MeredanUI_API.AddItemButtonDecoration): after mUI's own decoration, for every slot of the
-- bag, bank and guild bank windows (all three call ns.DecorateItemButton). One shared item table.
do
    local decorate = ns.DecorateItemButton
    local item = {}
    local function Where(button)
        local name = button:GetName() or ""
        if name:find("^MeredanUIGuildBank") then return "guildbank" end
        if name:find("^MeredanUIBank") then return "bank" end
        return "bags"
    end
    function ns.DecorateItemButton(button, info, showLevel, bag, slot)
        decorate(button, info, showLevel, bag, slot)
        local list = ns.itemButtonDecorators
        if not (list and #list > 0) then return end
        local data
        if info and info.itemID then
            item.itemID, item.link, item.quality = info.itemID, info.hyperlink, info.quality
            item.count, item.bag, item.slot, item.where = info.stackCount or 1, bag, slot, Where(button)
            data = item
        end
        for _, fn in ipairs(list) do fn(button, data) end
    end
end

UpdateButton = ns.PerfProbe("Bags: update slots", UpdateButton)
ns.UpdateBagButton = UpdateButton

-- Show/hide only on a real change (like Bagnon's and Baganator's pools): every Show/Hide from here
-- runs Blizzard's OnHide and the ItemButton's PostOnShow/PostOnHide in our tainted execution
-- (StackSplitFrame, item-context callback registry). Mark placed buttons, then hide the rest once.
local function PlaceButton(button)
    button.muiPlaced = true
    if not button:IsShown() then button:Show() end
end
ns.PlaceBagButton = PlaceButton

function ns.HideUnplacedBagButtons(list)
    for _, perBag in pairs(list) do
        for _, button in pairs(perBag) do
            if not button.muiPlaced and button:IsShown() then button:Hide() end
            button.muiPlaced = nil
        end
    end
end

-- search: dim non-matching items
local function ApplySearch()
    local query = searchBox and searchBox:GetText():lower() or ""
    for _, list in pairs(buttons) do
        for _, button in pairs(list) do
            if button:IsShown() then
                local match = query == "" or (button.muiName or ""):find(query, 1, true) ~= nil
                ns.SetBagButtonSearch(button, match)
            end
        end
    end
end

-- The reagent bag's free slots sit under "Free" like any other, but only take crafting reagents:
-- while the cursor holds anything else they fade, so it's clear where the item can't go
local function UpdateReagentSlots()
    local list = buttons[REAGENT_BAG]
    if not list then return end
    local kind, itemID = GetCursorInfo()
    local block = kind == "item" and itemID and IsReagentBag(REAGENT_BAG)
        and select(17, C_Item.GetItemInfo(itemID)) ~= true
    for _, button in pairs(list) do
        button:SetAlpha((block and button.muiCategory == FREE) and 0.25 or 1)
    end
end

-- Layout --------------------------------------------------------------------------------------

-- drop or click an item onto a header: the item belongs to that category from now on
local function DropOnHeader(header)
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" or not itemID or header.key == FREE or header.key == QUIVER or header.key == SPECIAL then return end
    if header.key == FAV then
        SetFavorite(itemID, true)
    else
        CustomCategories()[itemID] = header.key
        SetFavorite(itemID, false)
    end
    ClearCursor()
    Layout()
end

local function GetHeader(index)
    local header = headers[index]
    if not header then
        header = CreateFrame("Button", nil, content)
        header:SetHeight(HEADER - 2)
        header.text = ns.UI.Heading(header, 12, "LEFT")
        ns.SetFont(header.text, 12, nil, "displayLight") -- category names: thinner than window headings
        header.text:SetPoint("LEFT")
        header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        ns.SetScript(header, "OnClick", "OnClick Bags.lua:933", function(self, mouse)
            if mouse == "RightButton" and not GetCursorInfo() then
                MenuUtil.CreateContextMenu(self, function(_, root)
                    root:CreateTitle(SectionLabel(self.key))
                    root:CreateButton(L["Arrange categories…"], function() StartArrange() end)
                end)
                return
            end
            DropOnHeader(self)
        end)
        ns.SetScript(header, "OnReceiveDrag", "OnReceiveDrag Bags.lua:943", DropOnHeader)
        ns.SetScript(header, "OnEnter", "OnEnter Bags.lua:944", function(self)
            if GetCursorInfo() == "item" and self.key ~= FREE and self.key ~= QUIVER and self.key ~= SPECIAL then
                self.text:SetTextColor(1, 1, 1)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(L["Drop here to always sort this item into %s"]:format(L[self.key]), 1, 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        ns.SetScript(header, "OnLeave", "OnLeave Bags.lua:952", function(self)
            self.text:SetTextColor(unpack(ns.UI.HEADING))
            GameTooltip:Hide()
        end)
        headers[index] = header
    end
    return header
end

local measure -- measures headers so sections are at least as wide as their name
local function TextWidth(text)
    measure = measure or ns.CreateText(UIParent, 12, "LEFT", nil, "display") -- same font as the headings
    measure:Hide()
    measure:SetText(text)
    return math.ceil(measure:GetUnboundedStringWidth())
end

local function ItemSort(a, b)
    if a.quality ~= b.quality then return (a.quality or 0) > (b.quality or 0) end
    if a.name ~= b.name then return a.name < b.name end
    if a.itemID ~= b.itemID then return a.itemID < b.itemID end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

-- read all slots of visible bags: items (with category) and empty slots per bag
local function Collect()
    ScanNewItems()
    local items, empties, free = {}, {}, 0
    local special = { count = 0, key = nil }
    local names, seen = {}, {}
    for _, bag in ipairs(BAGS) do
        local numSlots = ViewOf(bag) == view and C_Container.GetContainerNumSlots(bag) or 0
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        local isSpecial = IsSpecialBag(bag)
        empties[bag] = {}
        for slot = 1, numSlots do
            local button = GetButton(bag, slot)
            local info = button and C_Container.GetContainerItemInfo(bag, slot)
            local entry = { button = button, info = info, bag = bag, slot = slot }
            if not button then -- luacheck: ignore 542
                -- no button yet (combat): the slot is left out until combat ends
            elseif info and info.itemID then
                entry.key = CategoryFor(bag, slot, info)
                button.muiCategory = entry.key
                entry.itemID, entry.quality = info.itemID, info.quality
                entry.name = C_Item.GetItemNameByID(info.itemID) or ""
                entry.isNew = entry.key == NEW
                entry.classID = select(6, C_Item.GetItemInfoInstant(info.itemID)) or 99
                items[#items + 1] = entry
            elseif isSpecial then
                special.count = special.count + 1
                local bagName = C_Container.GetBagName(bag)
                if bagName and bagName ~= "" and not seen[bagName] then
                    seen[bagName] = true
                    names[#names + 1] = bagName
                end
                local key = AMMO_FAMILIES[family] and QUIVER or SPECIAL
                special.key = (special.key == nil or special.key == key) and key or SPECIAL
                button.muiCategory = special.key
                empties[bag][#empties[bag] + 1] = entry
            else
                free = free + 1
                button.muiCategory = FREE
                empties[bag][#empties[bag] + 1] = entry
            end
        end
        -- slots that no longer exist (smaller bag) stay unplaced and are hidden after the layout
    end
    specialLabel = #names > 0 and table.concat(names, " / ") or nil
    return items, empties, free, special
end

-- empty slots split into normal ones ("Free") and those of special bags (quiver ...)
local function SplitEmpties(empties)
    local free, special = {}, {}
    for _, bag in ipairs(BAGS) do
        for _, entry in ipairs(empties[bag] or {}) do
            local list = entry.button.muiCategory == FREE and free or special
            list[#list + 1] = entry
        end
    end
    return free, special
end

-- in window units: a scaled window (bag size setting) has less room
local function MaxContentHeight() return (UIParent:GetHeight() - 2 * ns.SCREEN_MARGIN - 120) / ns.BagScale() end

local lastSections, lastOrder -- the last layout, for the arrange mode
local arranging = false

-- arrange mode with "Show all categories": the empty ones too, in their place between the others.
-- Names in the saved order that no longer exist (deleted own category or set) stay out.
local function AllCategories(keys)
    local known, present, list = KnownCategories(), {}, {}
    for _, key in ipairs(keys) do known[key], present[key] = true, true end
    for _, key in ipairs(FullOrder(present)) do
        if known[key] then list[#list + 1] = key end
    end
    return Weave(CopyTable(keys), list)
end

-- Empty slots are shown individually (like one big bag), so items can be dropped straight
-- onto a free slot; they keep bag order instead of being sorted.
local function LayoutCategories(items, empties, special)
    local sections, unsorted = {}, {}
    for _, entry in ipairs(items) do
        sections[entry.key] = sections[entry.key] or {}
        table.insert(sections[entry.key], entry)
    end
    local freeList, specialList = SplitEmpties(empties)
    if #freeList > 0 then sections[FREE], unsorted[FREE] = freeList, true end
    -- Special bags (quiver, ammo pouch ...) get no row of empty slots: one empty slot stands in for
    -- all of them, showing how many are free (items dropped on it go into that bag). Quiver and ammo
    -- pouch slots sit at the end of the ammo section.
    local tiles = {}
    if #specialList > 0 and special.key then
        local key = special.key == QUIVER and _G.INVTYPE_AMMO or special.key
        sections[key] = sections[key] or {}
        tiles[key] = { button = specialList[1].button, count = #specialList }
    end
    local keys = {}
    for key in pairs(sections) do
        if key ~= FREE then keys[#keys + 1] = key end
    end
    keys = OrderKeys(keys)
    lastSections, lastOrder = sections, keys
    if arranging and ns.root.bagArrangeAll then lastOrder = AllCategories(keys) end

    -- Flow layout: sections run left to right and wrap when the row is full; "New" (top),
    -- "Free" (bottom) and favorites (setting bagFavRow) take whole rows. Starts at the bag width setting, widens while too tall.
    local maxHeight = MaxContentHeight()
    local width, placed, placedHeight
    for slots = FLOW_WIDTHS[ns.db.bagWidth] or FLOW_WIDTHS.narrow, FLOW_MAX_SLOTS do
        width = slots * (SIZE + GAP) - GAP
        placed, placedHeight = {}, 0
        local x, y, rowHeight = 0, 0, 0
        local function NewRow()
            if x > 0 then y, x, rowHeight = y + rowHeight + SECTION_GAP, 0, 0 end
        end
        local function Place(key, fullRow)
            local count = #sections[key] + (tiles[key] and 1 or 0)
            local cols = math.min(count, slots)
            local w = math.max(cols * (SIZE + GAP) - GAP, TextWidth(SectionLabel(key)) + 4)
            local h = HEADER + math.ceil(count / cols) * (SIZE + GAP) - GAP
            if fullRow or x + w > width then NewRow() end
            placed[#placed + 1] = { key = key, x = x, y = y, cols = cols }
            x, rowHeight = x + w + SECTION_GAP, math.max(rowHeight, h)
            placedHeight = math.max(placedHeight, y + h)
            if fullRow then NewRow() end
        end
        for _, key in ipairs(keys) do Place(key, key == NEW or (key == FAV and ns.db.bagFavRow ~= false)) end
        if sections[FREE] then Place(FREE, true) end
        if placedHeight <= maxHeight then break end
    end

    for _, header in ipairs(headers) do header:Hide() end
    for index, section in ipairs(placed) do
        local header = GetHeader(index)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", content, "TOPLEFT", section.x, -section.y)
        header.key = section.key
        header.text:SetText(SectionLabel(section.key))
        header:SetWidth(math.max(header.text:GetUnboundedStringWidth(), 1))
        header:Show()
        local list = sections[section.key]
        if not unsorted[section.key] then table.sort(list, ItemSort) end
        for i, entry in ipairs(list) do
            local col, row = (i - 1) % section.cols, math.floor((i - 1) / section.cols)
            local button = entry.button ---@type table
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", content, "TOPLEFT",
                section.x + col * (SIZE + GAP), -(section.y + HEADER + row * (SIZE + GAP)))
            UpdateButton(button, entry.info)
            PlaceButton(button)
        end
        local tile = tiles[section.key]
        if tile then
            local i = #list + 1
            local col, row = (i - 1) % section.cols, math.floor((i - 1) / section.cols)
            local button = tile.button
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", content, "TOPLEFT",
                section.x + col * (SIZE + GAP), -(section.y + HEADER + row * (SIZE + GAP)))
            UpdateButton(button, nil)
            if not button.muiFreeText then
                button.muiFreeText = ns.CreateText(button, 15, "CENTER", "OUTLINE")
                button.muiFreeText:SetPoint("CENTER")
                button.muiFreeText:SetTextColor(unpack(ns.UI.MUTED))
            end
            button.muiFreeText:SetText(tile.count)
            button.muiFreeText:Show()
            PlaceButton(button)
        end
    end

    return width, placedHeight
end

-- steps named for the stutter recorder (a rebuild cost ~80 ms, measured)
Collect = ns.PerfProbe("Bags: collect", Collect)
LayoutCategories = ns.PerfProbe("Bags: place", LayoutCategories)

-- Arrange mode (#217) ----------------------------------------------------------------------------
-- The bags stay where they are; over them each category becomes a small block (handle, name,
-- number of items), flowing like the sections. Drag a block, a line shows where it lands.
-- The item buttons are only faded out (no Show/Hide on Blizzard's buttons), the layer over them
-- takes the mouse.

local arrangeLayer, arrangeBar
local blocks = {}
local BLOCK_PAD, BLOCK_H = 8, 28
local MOVED_COLOR = { 0.62, 0.75, 0.91, 1 }  -- moved by hand: blue
local LOCKED_COLOR = { 0.9, 0.58, 0.25, 1 }  -- locked in place: orange

-- 1px edges in the scaled window (bag size small = 0.85) fall below a screen pixel and vanish:
-- make them at least one screen pixel thick
local function EdgeThickness()
    return math.max(1, 1 / ns.BagScale()) * (ns.BORDER_PIXELS or 1)
end

local function Marks(field)
    local store = OrderStore()
    store[field] = store[field] or {}
    return store[field]
end

-- Place for a lock: counted among the categories in the bags (empty ones shown by "Show all
-- categories" take no place), from the top in the upper half, else from the bottom.
local function LockPlace(key, order)
    local index, count = 1, 0
    for _, other in ipairs(order) do
        if other == key or lastSections[other] then count = count + 1 end
        if other == key then index = count end
    end
    if index <= math.ceil(count / 2) then return index end
    return -(count - index + 1)
end

-- Saves the shown order. Categories that aren't shown keep their neighbour; the moved one goes right
-- behind the category it was dropped after, or to the very start or end.
local function SaveOrder(order, moved)
    local out, full, at = {}, {}, nil
    for i, key in ipairs(order) do
        if key == moved then at = i else out[#out + 1] = key end
    end
    for _, key in ipairs(fullOrder or {}) do
        if key ~= moved then full[#full + 1] = key end
    end
    Weave(out, full)
    if at then
        local pos = at == 1 and 1 or #out + 1
        if at > 1 and at < #order then
            for i, key in ipairs(out) do if key == order[at - 1] then pos = i + 1 break end end
        end
        table.insert(out, pos, moved)
    end
    OrderStore().bagCategoryOrder = out
    fullOrder = nil
end

-- "Only this character" (#244): starts with the shared order; unticked, the shared one is back and the
-- own one is kept for the next time
local function SetOwnOrder(on)
    if not ns.char then return end
    if on and not ns.char.bagOrderCopied then
        for _, field in ipairs(ORDER_FIELDS) do
            ns.char[field] = ns.root[field] and CopyTable(ns.root[field]) or nil
        end
        ns.char.bagOrderCopied = true
    end
    ns.char.bagOrderOwn = on or nil
    fullOrder = nil
end

local function GetBlock(index)
    local block = blocks[index]
    if block then return block end
    local UI = ns.UI
    block = CreateFrame("Button", nil, arrangeLayer)
    block.bg = block:CreateTexture(nil, "BACKGROUND")
    block.bg:SetAllPoints()
    block.bg:SetColorTexture(unpack(UI.FIELD))
    block.edges = ns.AddBorder(block, nil, EdgeThickness())
    block.grip = block:CreateTexture(nil, "ARTWORK")
    block.grip:SetSize(12, 12)
    block.grip:SetPoint("LEFT", BLOCK_PAD, 0)
    ns.SetIcon(block.grip, "Move")
    block.grip:SetVertexColor(unpack(UI.MUTED))
    block.text = UI.Heading(block, 11, "LEFT")
    ns.SetFont(block.text, 11, nil, "displayLight")
    block.text:SetPoint("LEFT", block.grip, "RIGHT", 6, 0)
    block.count = UI.Text(block, 11, "LEFT", UI.MUTED)
    block.count:SetPoint("LEFT", block.text, "RIGHT", 6, 0)
    block.lock = block:CreateTexture(nil, "ARTWORK")
    block.lock:SetSize(12, 12)
    block.lock:SetPoint("LEFT", block.count, "RIGHT", 5, 0)
    ns.SetIcon(block.lock, "Lock")
    block.lock:SetVertexColor(unpack(LOCKED_COLOR))
    block:RegisterForClicks("RightButtonUp")
    ns.SetScript(block, "OnClick", "OnClick Bags.lua:arrangeBlock", function(self)
        local key = self.key
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateTitle(SectionLabel(key))
            local lock = root:CreateCheckbox(L["Lock in place"], function() return Marks("bagCategoryLocked")[key] ~= nil end, function()
                local locked = Marks("bagCategoryLocked")
                if locked[key] then
                    locked[key] = nil
                else
                    locked[key] = LockPlace(key, lastOrder)
                end
                SaveOrder(lastOrder)
                Layout()
            end)
            if lock.SetTooltip then
                lock:SetTooltip(function(tooltip)
                    tooltip:SetText(L["Lock in place"], 1, 1, 1)
                    tooltip:AddLine(L["Keeps its place, also when other categories come and go."], 0.8, 0.8, 0.8, true)
                end)
            end
        end)
    end)
    block:RegisterForDrag("LeftButton")
    ns.SetScript(block, "OnEnter", "OnEnter Bags.lua:arrange", function(self)
        if not arrangeLayer.dragging then self.bg:SetColorTexture(unpack(UI.HOVER)) end
    end)
    ns.SetScript(block, "OnLeave", "OnLeave Bags.lua:arrange", function(self)
        if arrangeLayer.dragging ~= self then self.bg:SetColorTexture(unpack(UI.FIELD)) end
    end)
    ns.SetScript(block, "OnDragStart", "OnDragStart Bags.lua:arrange", function(self) arrangeLayer.StartDrag(self) end)
    ns.SetScript(block, "OnDragStop", "OnDragStop Bags.lua:arrange", function(self) arrangeLayer.StopDrag(self) end)
    blocks[index] = block
    return block
end

local function FillBlock(block, key)
    block.key = key
    block.text:SetText(SectionLabel(key))
    block.count:SetText(#(lastSections[key] or {}))
    local locked = Marks("bagCategoryLocked")[key] ~= nil
    local color = locked and LOCKED_COLOR or (Marks("bagCategoryMoved")[key] and MOVED_COLOR) or nil
    for _, edge in ipairs(block.edges) do
        if color then edge:SetVertexColor(unpack(color)) else edge:SetVertexColor(unpack(ns.BORDER_COLOR)) end
    end
    block.lock:SetShown(locked)
    -- not in the bags right now ("Show all categories"): faded
    local shade = lastSections[key] and 1 or 0.5
    for _, part in ipairs({ block.grip, block.text, block.count }) do part:SetAlpha(shade) end
    local w = 12 + 6 + block.text:GetUnboundedStringWidth() + 6 + block.count:GetUnboundedStringWidth() + (locked and 17 or 0)
    block:SetSize(math.ceil(w) + 2 * BLOCK_PAD, BLOCK_H)
end

-- flow the blocks in the current order; returns the height used
local function ArrangeLayout(width)
    for _, block in ipairs(blocks) do block:Hide() end
    local x, y, rowH = 0, arrangeLayer.PlaceOptions(width), 0
    for index, key in ipairs(lastOrder or {}) do
        local block = GetBlock(index)
        FillBlock(block, key)
        local w = block:GetWidth()
        if x > 0 and x + w > width then x, y = 0, y + rowH + SECTION_GAP end
        block.ax, block.ay = x, y
        block:ClearAllPoints()
        block:SetPoint("TOPLEFT", arrangeLayer, "TOPLEFT", x, -y)
        block.bg:SetColorTexture(unpack(ns.UI.FIELD))
        block:Show()
        x, rowH = x + w + SECTION_GAP, BLOCK_H
    end
    return y + rowH
end

function Layout()
    if not window then return end
    if not categoryOf then BuildLookup() end
    dirty = false

    if view == "keys" and not HasKeys() then
        view = "bags"
    end
    for _, header in ipairs(headers) do header:Hide() end
    local items, empties, free, special = Collect()
    local width, height = LayoutCategories(items, empties, special)
    ns.HideUnplacedBagButtons(buttons)
    -- arranging: the window shrinks to the blocks; the faded item buttons below are cut off
    -- (clipping also stops their mouse input), so nothing invisible stays clickable
    content:SetClipsChildren(arranging)
    if arranging then
        height = ArrangeLayout(width)
        while height > MaxContentHeight() and width < FLOW_MAX_SLOTS * (SIZE + GAP) - GAP do
            width = width + SIZE + GAP
            height = ArrangeLayout(width)
        end
        arrangeLayer:SetSize(width, height)
    end

    content:SetSize(width, height)
    window:SetSize(width + 2 * PAD, height + 2 * PAD + 58 + 30)
    -- free slots as icon + number instead of "17 free"; quiver/ammo pouch with an arrow icon
    -- next to it. Explanation in the tooltip.
    local function Icon(name) return ("|T%sIcons\\%s:13:13:0:0|t"):format(ns.MEDIA, name) end
    local freeLine = Icon("Square") .. " " .. free
    if special.count > 0 then
        freeLine = freeLine .. "   " .. Icon(special.key == QUIVER and "ReagentArrow" or "Bag") .. " " .. special.count
    end
    freeText:SetText(freeLine)
    freeText.muiFree, freeText.muiSpecial, freeText.muiSpecialKey = free, special.count, special.key
    goldText:Update()
    window.UpdateTabs()
    window.PlaceBagSlots()
    for bag, slotButton in pairs(bagSlots) do
        slotButton.icon:SetTexture(GetInventoryItemTexture("player", C_Container.ContainerIDToInventoryID(bag)))
    end
    ApplySearch()
    UpdateReagentSlots()
end

-- Custom categories (Alt+right-click) ---------------------------------------------------------

StaticPopupDialogs["MEREDANUI_BAG_CATEGORY"] = {
    text = L["Name of the new category:"],
    button1 = OKAY,
    button2 = CANCEL,
    hasEditBox = true,
    maxLetters = 32,
    OnAccept = function(self, itemID)
        local box = self.GetEditBox and self:GetEditBox() or self.editBox or self.EditBox
        local name = box and strtrim(box:GetText() or "")
        if name and name ~= "" then
            CustomCategories()[itemID] = name
            Layout()
        end
    end,
    EditBoxOnEnterPressed = function(box)
        local popup = box:GetParent()
        StaticPopupDialogs["MEREDANUI_BAG_CATEGORY"].OnAccept(popup, popup.data)
        popup:Hide()
    end,
    EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

function CategoryMenu(button)
    local itemID = button.muiItemID
    local custom = CustomCategories()
    local names, seen = {}, {}
    for _, name in pairs(custom) do
        if name ~= FAV and not seen[name] then seen[name] = true; names[#names + 1] = name end
    end
    table.sort(names)
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(C_Item.GetItemNameByID(itemID) or L["Category"])
        root:CreateCheckbox(L["Favorite"], function() return ns.BagFavorite(itemID) end, function()
            SetFavorite(itemID, not ns.BagFavorite(itemID))
            if custom[itemID] == FAV then custom[itemID] = nil end -- the old account-wide mark
            Layout()
            if window.UpdateHeaderButtons then window.UpdateHeaderButtons() end
        end)
        if ns.ToggleBagProtect then -- Junk.lua, ToolGuard.lua: can't be deleted or sold, without being a favorite
            local protect = root:CreateCheckbox(L["Protect"], function() return ns.BagItemMarked(itemID) end, function()
                ns.ToggleBagProtect(itemID)
                Layout()
                if window.UpdateHeaderButtons then window.UpdateHeaderButtons() end
            end)
            if protect.SetTooltip then
                protect:SetTooltip(function(tooltip)
                    tooltip:SetText(L["Protect"], 1, 1, 1)
                    tooltip:AddLine(L["Can't be deleted or sold."], 0.8, 0.8, 0.8, true)
                end)
            end
            local junkMark = root:CreateCheckbox(L["Mark as junk"], function() return ns.BagJunkMarked(itemID) end, function()
                ns.SetBagJunk(itemID, not ns.BagJunkMarked(itemID))
                if ns.BagJunkMarked(itemID) then SetFavorite(itemID, false) end
                Layout()
                if window.UpdateHeaderButtons then window.UpdateHeaderButtons() end
            end)
            if junkMark.SetTooltip then
                junkMark:SetTooltip(function(tooltip)
                    tooltip:SetText(L["Mark as junk"], 1, 1, 1)
                    tooltip:AddLine(L["Listed for deleting and sold at merchants, one click each."], 0.8, 0.8, 0.8, true)
                end)
            end
        end
        root:CreateDivider()
        for _, name in ipairs(names) do
            root:CreateRadio(name, function() return custom[itemID] == name end,
                function() custom[itemID] = name; Layout() end)
        end
        root:CreateButton(L["New category…"], function()
            StaticPopup_Show("MEREDANUI_BAG_CATEGORY", nil, nil, itemID)
        end)
        if custom[itemID] and custom[itemID] ~= FAV then
            root:CreateButton(L["Remove from category"], function() custom[itemID] = nil; Layout() end)
        end
    end)
end

-- Window --------------------------------------------------------------------------------------

local function CreateWindow()
    local UI = ns.UI
    window = CreateFrame("Frame", "MeredanUIBags", UIParent)
    window:SetFrameStrata("MEDIUM")
    window:SetToplevel(true)
    window:EnableMouse(true)
    window:SetClampedToScreen(true)
    window:Hide()
    UI.Box(window, ns.STYLE.panelColor, true)
    ns.RuneFrame(window)
    tinsert(UISpecialFrames, "MeredanUIBags") -- Esc closes

    -- bottom right above the micro menu (room for micro menu and bag buttons), also with the second
    -- chat window (the bags lie over it); the window frame's outer edge sits on the margin
    -- own size setting (#44), independent of the UI size: the window is scaled, so the offsets
    -- (in UIParent units) are divided by the scale
    function ns.PlaceBagWindow()
        local scale = ns.BagScale()
        window:SetScale(scale)
        local margin = ns.Snap(ns.SCREEN_MARGIN)
        local reach = ns.WindowFrameReach()
        -- above the micro menu and the addon bar; with the second chat on, the addon bar moves up
        -- above that chat, so the bags sit right on the micro menu (covering the chat, #67)
        local below = 28 + 8
        if not (ns.SecondChatTop and ns.SecondChatTop()) then below = below + 28 + 8 end
        window:ClearAllPoints()
        window:SetPoint("BOTTOMRIGHT", ns.Screen, "BOTTOMRIGHT", (-margin - reach * scale) / scale,
            (margin + below + reach * scale) / scale)
    end
    ns.PlaceBagWindow()

    -- tabs: Bags | Keys (only while the keyring holds keys)
    local tabs = {}
    local function Tab(key, label)
        local tab = CreateFrame("Button", nil, window)
        -- rune look: Cinzel title, the active tab marked by an accent diamond
        tab.text = UI.Title(tab, 16, "LEFT")
        tab.text:SetPoint("LEFT", 14, 0)
        tab.text:SetText(label)
        tab:SetSize(tab.text:GetUnboundedStringWidth() + 16, 22)
        tab.line = UI.Diamond(tab, 6)
        tab.line:SetPoint("LEFT", 2, 0)
        ns.SetScript(tab, "OnClick", "OnClick Bags.lua:1494", function() window.ShowView(key) end)
        tabs[key] = tab
        return tab
    end
    Tab("bags", L["Bags"]):SetPoint("TOPLEFT", PAD, -PAD)
    Tab("keys", L["Keys"]):SetPoint("LEFT", tabs.bags, "RIGHT", 14, 0)
    function window.ShowView(key)
        if view ~= key then
            view = key
            Layout()
        end
    end
    function window.UpdateTabs()
        tabs.keys:SetShown(HasKeys())
        for key, tab in pairs(tabs) do
            local active = key == view
            tab.text:SetTextColor(unpack(active and UI.TITLE or UI.MUTED))
            tab.line:SetShown(active)
        end
    end
    local close = UI.IconButton(window, "Close", function() window:Hide() end, 22)
    close:SetPoint("TOPRIGHT", -PAD + 2, -PAD + 2)
    freeText = UI.Text(window, 12, "RIGHT", UI.MUTED)
    -- Sort: Blizzard's bag sort (merges stacks, moves reagents into the reagent bag)
    local sort = UI.IconButton(window, "Sort", function()
        -- sort new items in right away (clear Blizzard's new flag too, else they count as new
        -- again on the next scan)
        wipe(recent)
        C_NewItems.ClearAll()
        C_Container.SortBags()
        Layout()
        PlaySound(SOUNDKIT.UI_BAG_SORTING_01 or SOUNDKIT.IG_BACKPACK_OPEN)
    end, 22)
    sort:SetPoint("RIGHT", close, "LEFT", -4, 0)
    ns.HookScript(sort, "OnEnter", "OnEnter Bags.lua:1528", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Sort bags"], 1, 1, 1)
        GameTooltip:AddLine(L["Stacks items and moves reagents into the reagent bag."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.HookScript(sort, "OnLeave", "OnLeave Bags.lua:1534", function() GameTooltip:Hide() end)
    -- show/hide bag slots bottom right (default: off)
    local function UpdateBagSlots()
        for _, slotButton in pairs(bagSlots) do slotButton:SetShown(ns.db.bagsShowSlots == true) end
    end
    window.UpdateBagSlots = UpdateBagSlots
    local slotsToggle = UI.IconButton(window, "Bag", function()
        ns.db.bagsShowSlots = not ns.db.bagsShowSlots
        UpdateBagSlots()
    end, 22)
    local arrange = UI.IconButton(window, "Move", function()
        if arranging then window.StopArrange() else StartArrange() end
    end, 22)
    arrange:SetPoint("RIGHT", sort, "LEFT", -4, 0)
    ns.HookScript(arrange, "OnEnter", "OnEnter Bags.lua:arrangeBtn", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Arrange categories"], 1, 1, 1)
        GameTooltip:AddLine(L["Drag them into your own order."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.HookScript(arrange, "OnLeave", "OnLeave Bags.lua:arrangeBtn", function() GameTooltip:Hide() end)
    -- setting bagArrange: only the button; the own order and the right-click on a category stay
    window.ApplyArrange = function()
        local on = ns.db.bagArrange ~= false
        arrange:SetShown(on)
        slotsToggle:ClearAllPoints()
        slotsToggle:SetPoint("RIGHT", on and arrange or sort, "LEFT", -4, 0)
    end
    window.ApplyArrange()
    ns.HookScript(slotsToggle, "OnEnter", "OnEnter Bags.lua:1563", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Bag slots"], 1, 1, 1)
        GameTooltip:AddLine(L["Shows or hides your bags at the bottom (swap by dragging onto them)."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.HookScript(slotsToggle, "OnLeave", "OnLeave Bags.lua:1569", function() GameTooltip:Hide() end)
    -- fishing bag: only while a pole is equipped (Loot/Fishing.lua loads after us -> look up at runtime)
    local fishing = UI.IconButton(window, "Fishing", function()
        if ns.Fishing then ns.Fishing.Toggle() end
    end, 22)
    fishing:SetPoint("RIGHT", slotsToggle, "LEFT", -4, 0)
    ns.HookScript(fishing, "OnEnter", "OnEnter Bags.lua:1575", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Fishing bag"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(fishing, "OnLeave", "OnLeave Bags.lua:1580", function() GameTooltip:Hide() end)
    -- Disenchant (#100): for enchanters. Click it, then the item. The visible button is ours; the
    -- click lands on a secure overlay (casting is protected) parented to UIParent, so the window
    -- never becomes protected, placed by coordinates and shown out of combat only (like the
    -- fishing bag's overlays). Picking the item afterwards is Blizzard's own targeting click.
    local DISENCHANT = 13262
    local disenchant = UI.IconButton(window, "RollDisenchant", nil, 22)
    disenchant:EnableMouse(false) -- the overlay takes the clicks
    local overlay = CreateFrame("Button", "MeredanUIDisenchantButton", UIParent, "SecureActionButtonTemplate")
    overlay:SetFrameStrata("DIALOG")
    overlay:RegisterForClicks("AnyUp", "AnyDown")
    overlay:SetAttribute("type", "spell")
    overlay:SetAttribute("spell", DISENCHANT)
    overlay:Hide()
    ns.SetScript(overlay, "OnEnter", "OnEnter Bags.lua:1594", function(self)
        disenchant.icon:SetVertexColor(unpack(UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(C_Spell.GetSpellName(DISENCHANT) or L["Disenchant"], 1, 1, 1)
        GameTooltip:AddLine(L["Click, then click the item to disenchant."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.SetScript(overlay, "OnLeave", "OnLeave Bags.lua:1601", function()
        disenchant.icon:SetVertexColor(unpack(UI.TEXT))
        GameTooltip:Hide()
    end)
    local function SyncDisenchant()
        if InCombatLockdown() then return end
        local want = window:IsVisible() and disenchant:IsShown() and disenchant:GetLeft() ~= nil
        if want then
            local k = disenchant:GetEffectiveScale() / UIParent:GetEffectiveScale()
            overlay:ClearAllPoints()
            overlay:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", disenchant:GetLeft() * k, disenchant:GetTop() * k)
            overlay:SetSize(disenchant:GetWidth() * k, disenchant:GetHeight() * k)
        end
        overlay:SetShown(want)
    end
    -- marked junk at a merchant (Junk.lua): Blizzard's "sell all junk" takes grey items only, so
    -- marked ones are sold one click each. Selling is protected: like disenchant, the click lands on
    -- a secure overlay that uses (= sells) the next marked item; set up out of combat only.
    local merchantOpen = false
    local sellJunk = UI.IconButton(window, "Gold", nil, 22)
    sellJunk:EnableMouse(false) -- the overlay takes the clicks
    local sellOverlay = CreateFrame("Button", "MeredanUISellJunkButton", UIParent, "SecureActionButtonTemplate")
    sellOverlay:SetFrameStrata("DIALOG")
    sellOverlay:RegisterForClicks("AnyUp", "AnyDown")
    sellOverlay:SetAttribute("type", "macro")
    sellOverlay:Hide()
    ns.SetScript(sellOverlay, "PreClick", "PreClick Bags.lua:1627", function(self)
        if InCombatLockdown() then return end
        local nextItem = ns.MarkedJunkToSell and ns.MarkedJunkToSell()[1]
        self:SetAttribute("macrotext", nextItem and ("/use %d %d"):format(nextItem.bag, nextItem.slot) or "")
    end)
    ns.SetScript(sellOverlay, "OnEnter", "OnEnter Bags.lua:1632", function(self)
        sellJunk.icon:SetVertexColor(unpack(UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Sell marked junk"], 1, 1, 1)
        local count = ns.MarkedJunkToSell and #ns.MarkedJunkToSell() or 0
        GameTooltip:AddLine(L["%d marked items, one click each."]:format(count), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.SetScript(sellOverlay, "OnLeave", "OnLeave Bags.lua:1640", function()
        sellJunk.icon:SetVertexColor(unpack(UI.TEXT))
        GameTooltip:Hide()
    end)
    local function SyncSell()
        if InCombatLockdown() then return end
        local want = window:IsVisible() and sellJunk:IsShown() and sellJunk:GetLeft() ~= nil
        if want then
            local k = sellJunk:GetEffectiveScale() / UIParent:GetEffectiveScale()
            sellOverlay:ClearAllPoints()
            sellOverlay:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", sellJunk:GetLeft() * k, sellJunk:GetTop() * k)
            sellOverlay:SetSize(sellJunk:GetWidth() * k, sellJunk:GetHeight() * k)
        end
        sellOverlay:SetShown(want)
    end
    -- delete junk (Junk.lua): only while there is grey junk that may go
    local junk = UI.IconButton(window, "Broom", function() if ns.OpenJunkDelete then ns.OpenJunkDelete() end end, 22)
    ns.HookScript(junk, "OnEnter", "OnEnter Bags.lua:1657", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Delete junk"], 1, 1, 1)
        GameTooltip:AddLine(L["Grey items, one click each. Protected items stay."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.HookScript(junk, "OnLeave", "OnLeave Bags.lua:1663", function() GameTooltip:Hide() end)
    -- header row right to left: close, sort, bag slots, fishing (pole equipped), disenchant (known), junk
    local function UpdateHeaderButtons()
        local F = ns.Fishing
        local on = F and F.Enabled() and F.PoleEquipped() or false
        fishing:SetShown(on)
        local left = on and fishing or slotsToggle
        local known = C_SpellBook.IsSpellKnown(DISENCHANT)
        disenchant:SetShown(known)
        if known then
            disenchant:ClearAllPoints()
            disenchant:SetPoint("RIGHT", left, "LEFT", -4, 0)
            left = disenchant
        end
        local canSell = merchantOpen and not InCombatLockdown() and ns.MarkedJunkToSell and #ns.MarkedJunkToSell() > 0
        sellJunk:SetShown(canSell and true or false)
        if canSell then
            sellJunk:ClearAllPoints()
            sellJunk:SetPoint("RIGHT", left, "LEFT", -4, 0)
            left = sellJunk
        end
        local hasJunk = ns.BagJunkEnabled and ns.BagJunkEnabled() and not InCombatLockdown() and #ns.DeletableJunk() > 0
        junk:SetShown(hasJunk and true or false)
        if hasJunk then
            junk:ClearAllPoints()
            junk:SetPoint("RIGHT", left, "LEFT", -4, 0)
            left = junk
        end
        freeText:ClearAllPoints()
        freeText:SetPoint("RIGHT", left, "LEFT", -8, 0)
        ns.After("Timer Bags.lua:1693", 0, SyncDisenchant) -- after the layout pass, so the button has its place
        ns.After("Timer Bags.lua:1694", 0, SyncSell)
    end
    UpdateHeaderButtons()
    window.UpdateHeaderButtons = UpdateHeaderButtons -- marks change without a bag event (CategoryMenu)
    ns.HookScript(window, "OnShow", "OnShow Bags.lua:1698", UpdateHeaderButtons)
    ns.HookScript(window, "OnHide", "OnHide Bags.lua:1699", function()
        if arranging then window.StopArrange() end
        if not InCombatLockdown() then overlay:Hide() sellOverlay:Hide() end
    end)
    ns.HookScript(window, "OnSizeChanged", "OnSizeChanged Bags.lua:1703", function() ns.After("Timer Bags.lua:1703", 0, SyncDisenchant) end)
    ns:On("PLAYER_EQUIPMENT_CHANGED", "Bags.lua:1704", function() if window:IsShown() then UpdateHeaderButtons() end end)
    ns:On("SPELLS_CHANGED", "Bags.lua:1705", function() if window:IsShown() then UpdateHeaderButtons() end end)
    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do -- junk button
        ns:On(event, "Bags.lua:1707", function() if window:IsShown() then UpdateHeaderButtons() end end)
    end
    ns:On("PLAYER_REGEN_DISABLED", "Bags.lua:1709", function() overlay:Hide() sellOverlay:Hide() end) -- protected: not movable in combat
    ns:On("MERCHANT_SHOW", "Bags.lua:1710", function() merchantOpen = true if window:IsShown() then UpdateHeaderButtons() end end)
    ns:On("MERCHANT_CLOSED", "Bags.lua:1711", function()
        merchantOpen = false
        if window:IsShown() then UpdateHeaderButtons() end
    end)
    ns:On("PLAYER_REGEN_ENABLED", "Bags.lua:1715", SyncDisenchant)
    -- tooltip over the display (FontStrings don't take mouse input)
    local freeHover = CreateFrame("Frame", nil, window)
    freeHover:SetAllPoints(freeText)
    ns.SetScript(freeHover, "OnEnter", "OnEnter Bags.lua:1719", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["%d free slots"]:format(freeText.muiFree or 0), 1, 1, 1)
        if (freeText.muiSpecial or 0) > 0 then
            GameTooltip:AddLine(SectionLabel(freeText.muiSpecialKey) .. ": " .. freeText.muiSpecial, 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    ns.SetScript(freeHover, "OnLeave", "OnLeave Bags.lua:1727", function() GameTooltip:Hide() end)

    searchBox = UI.EditBox(window, 22)
    UI.AddClearButton(searchBox)
    searchBox:SetPoint("TOPLEFT", PAD, -PAD - 24)
    searchBox:SetPoint("TOPRIGHT", -PAD, -PAD - 24)
    local hint = UI.Text(searchBox, 12, "LEFT", UI.MUTED)
    hint:SetPoint("LEFT", 8, 0)
    hint:SetText(L["Search"])
    ns.HookScript(searchBox, "OnTextChanged", "OnTextChanged Bags.lua:1736", function(self)
        hint:SetShown(self:GetText() == "")
        ApplySearch()
    end)

    content = CreateFrame("Frame", nil, window)
    content:SetPoint("TOPLEFT", PAD, -PAD - 58)
    content:SetSize(1, 1)

    -- arrange mode (#217): a layer over the item buttons, a bar in place of the search
    arrangeLayer = CreateFrame("Frame", nil, window)
    arrangeLayer:SetPoint("TOPLEFT", content)
    arrangeLayer:SetFrameLevel(content:GetFrameLevel() + 100)
    arrangeLayer:EnableMouse(true)
    arrangeLayer:Hide()
    local dropLine = arrangeLayer:CreateTexture(nil, "OVERLAY")
    dropLine:SetColorTexture(unpack(UI.ACCENT))
    dropLine:SetSize(3, BLOCK_H)
    dropLine:Hide()
    arrangeBar = CreateFrame("Frame", nil, window)
    arrangeBar:SetPoint("TOPLEFT", searchBox)
    arrangeBar:SetPoint("BOTTOMRIGHT", searchBox)
    arrangeBar:Hide()
    -- sage bar: the accent at low strength, with an accent edge
    local barBg = arrangeBar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 0.14)
    for _, edge in ipairs(ns.AddBorder(arrangeBar, nil, EdgeThickness())) do edge:SetVertexColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 0.45) end
    local barText = UI.Text(arrangeBar, 12, "LEFT")
    barText:SetPoint("LEFT", 8, 0)
    barText:SetText(L["Drag a category by its handle"])
    -- Done: filled with the accent, dark text
    local done = CreateFrame("Button", nil, arrangeBar)
    done:SetSize(70, 18)
    done:SetPoint("RIGHT", -2, 0)
    local doneBg = done:CreateTexture(nil, "BACKGROUND")
    doneBg:SetAllPoints()
    doneBg:SetColorTexture(unpack(UI.ACCENT))
    local doneText = UI.Text(done, 12, "CENTER")
    doneText:SetPoint("CENTER")
    doneText:SetText(L["Done"])
    doneText:SetTextColor(0.06, 0.05, 0.04)
    done:SetWidth(math.max(70, math.ceil(doneText:GetUnboundedStringWidth()) + 20))
    ns.SetScript(done, "OnEnter", "OnEnter Bags.lua:arrangeDone", function() doneBg:SetColorTexture(UI.ACCENT[1] + 0.1, UI.ACCENT[2] + 0.1, UI.ACCENT[3] + 0.1) end)
    ns.SetScript(done, "OnLeave", "OnLeave Bags.lua:arrangeDone", function() doneBg:SetColorTexture(unpack(UI.ACCENT)) end)
    ns.SetScript(done, "OnClick", "OnClick Bags.lua:arrangeDone", function() window.StopArrange() end)
    local reset = UI.Button(arrangeBar, L["Reset"], function()
        -- locked categories stay where they are (like protected items stay when deleting junk)
        local store = OrderStore()
        store.bagCategoryOrder, store.bagCategoryMoved = nil, nil
        fullOrder = nil
        Layout()
    end, 70)
    reset:SetHeight(18)
    ns.HookScript(reset, "OnEnter", "OnEnter Bags.lua:arrangeReset", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Reset"], 1, 1, 1)
        GameTooltip:AddLine(L["Back to the default order. Locked categories stay where they are."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.HookScript(reset, "OnLeave", "OnLeave Bags.lua:arrangeReset", function() GameTooltip:Hide() end)
    reset:SetPoint("RIGHT", done, "LEFT", -4, 0)
    barText:SetPoint("RIGHT", reset, "LEFT", -8, 0)

    -- options above the blocks (#244)
    local showAll = UI.LabelCheck(arrangeLayer, L["Show all categories"], function(_, on)
        ns.root.bagArrangeAll = on or nil
        Layout()
    end)
    local ownOrder = UI.LabelCheck(arrangeLayer, L["Only this character"], function(_, on)
        SetOwnOrder(on)
        Layout()
    end)
    local function OptionTip(option, text)
        ns.HookScript(option, "OnEnter", "OnEnter Bags.lua:arrangeOption", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.Text:GetText(), 1, 1, 1)
            GameTooltip:AddLine(text, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        ns.HookScript(option, "OnLeave", "OnLeave Bags.lua:arrangeOption", function() GameTooltip:Hide() end)
    end
    OptionTip(showAll, L["Also the ones that are empty right now."])
    OptionTip(ownOrder, L["This character keeps its own order. Otherwise it is the same for all characters."])
    -- side by side, or below each other where a translation is too long; returns where the blocks start
    function arrangeLayer.PlaceOptions(width)
        showAll:SetChecked(ns.root.bagArrangeAll)
        ownOrder:SetChecked(ns.char and ns.char.bagOrderOwn)
        showAll:ClearAllPoints()
        showAll:SetPoint("TOPLEFT")
        ownOrder:ClearAllPoints()
        if showAll:GetWidth() + 20 + ownOrder:GetWidth() <= width then
            ownOrder:SetPoint("LEFT", showAll, "RIGHT", 20, 0)
            return 20 + SECTION_GAP
        end
        ownOrder:SetPoint("TOPLEFT", showAll, "BOTTOMLEFT", 0, -4)
        return 44 + SECTION_GAP
    end

    function StartArrange()
        if arranging or not window then return end
        arranging = true
        fullOrder = nil -- own categories and sets may have changed
        view = "bags"
        searchBox:SetText("")
        searchBox:ClearFocus()
        searchBox:Hide()
        arrangeBar:Show()
        content:SetAlpha(0)
        arrangeLayer:Show()
        if not window:IsShown() then window:Show() end
        Layout()
    end
    function window.StopArrange()
        if not arranging then return end
        arranging = false
        arrangeLayer.dragging = nil
        dropLine:Hide()
        arrangeLayer:SetScript("OnUpdate", nil)
        arrangeLayer:Hide()
        arrangeBar:Hide()
        searchBox:Show()
        content:SetAlpha(1)
        Layout()
    end

    -- where the cursor would put the dragged block: index into the order without it
    local function Cursor()
        local scale = arrangeLayer:GetEffectiveScale()
        local x, y = GetCursorPosition()
        return x / scale - arrangeLayer:GetLeft(), arrangeLayer:GetTop() - y / scale
    end
    local function DropTarget(dragged)
        local cx, cy = Cursor()
        local others = {}
        for _, block in ipairs(blocks) do
            if block:IsShown() and block ~= dragged then others[#others + 1] = block end
        end
        if #others == 0 then return 1 end
        -- the row the cursor is in (clamped to the first and last)
        local rowY = others[1].ay
        for _, block in ipairs(others) do
            if cy >= block.ay then rowY = block.ay end
        end
        local lastInRow
        for index, block in ipairs(others) do
            if block.ay == rowY then
                if cx < block.ax + block:GetWidth() / 2 then return index, block, "before" end
                lastInRow = index
            end
        end
        return lastInRow + 1, others[lastInRow], "after"
    end
    local function ShowDrop(block, side)
        dropLine:ClearAllPoints()
        if side == "before" then
            dropLine:SetPoint("TOPRIGHT", block, "TOPLEFT", -(SECTION_GAP - 3) / 2, 0)
        else
            dropLine:SetPoint("TOPLEFT", block, "TOPRIGHT", (SECTION_GAP - 3) / 2, 0)
        end
        dropLine:Show()
    end
    function arrangeLayer.StartDrag(block)
        arrangeLayer.dragging = block
        local cx, cy = Cursor()
        local dx, dy = cx - block.ax, cy - block.ay
        block:SetFrameLevel(arrangeLayer:GetFrameLevel() + 20)
        block:SetAlpha(0.85)
        block.bg:SetColorTexture(unpack(UI.HOVER))
        arrangeLayer:SetScript("OnUpdate", function()
            local x, y = Cursor()
            block:ClearAllPoints()
            block:SetPoint("TOPLEFT", arrangeLayer, "TOPLEFT", x - dx, -(y - dy))
            local _, target, side = DropTarget(block)
            if target then ShowDrop(target, side) else dropLine:Hide() end
        end)
    end
    function arrangeLayer.StopDrag(block)
        if arrangeLayer.dragging ~= block then return end
        arrangeLayer:SetScript("OnUpdate", nil)
        arrangeLayer.dragging = nil
        dropLine:Hide()
        block:SetAlpha(1)
        block:SetFrameLevel(arrangeLayer:GetFrameLevel() + 1)
        local index = DropTarget(block)
        local order = {}
        for _, key in ipairs(lastOrder) do
            if key ~= block.key then order[#order + 1] = key end
        end
        local at = math.min(index, #order + 1)
        table.insert(order, at, block.key)
        Marks("bagCategoryMoved")[block.key] = true
        local locked = Marks("bagCategoryLocked")
        if locked[block.key] then locked[block.key] = LockPlace(block.key, order) end
        SaveOrder(order, block.key)
        Layout()
    end

    goldText = (ns.GoldDisplay or ns.SimpleGoldDisplay)(window) -- like the info bar (Minimap module), else plain
    goldText:SetPoint("BOTTOMLEFT", PAD, PAD + 4)

    -- bag bar bottom right: view bags, swap (drag onto), highlight contents
    for bag = 5, 1, -1 do
        local slotButton = CreateFrame("Button", nil, window)
        slotButton:SetSize(22, 22)
        ns.AddSlotBackground(slotButton)
        ns.AddItemFrame(slotButton, nil, 2)
        slotButton.icon = slotButton:CreateTexture(nil, "ARTWORK")
        ns.InsetItemIcon(slotButton, slotButton.icon, nil, 2)
        slotButton.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local inventorySlot = C_Container.ContainerIDToInventoryID(bag)
        slotButton:RegisterForDrag("LeftButton")
        local function Put()
            if CursorHasItem() then PutItemInBag(inventorySlot) else PickupBagFromSlot(inventorySlot) end
        end
        ns.SetScript(slotButton, "OnClick", "OnClick Bags.lua:1951", Put)
        ns.SetScript(slotButton, "OnDragStart", "OnDragStart Bags.lua:1952", function() PickupBagFromSlot(inventorySlot) end)
        ns.SetScript(slotButton, "OnReceiveDrag", "OnReceiveDrag Bags.lua:1953", Put)
        ns.SetScript(slotButton, "OnEnter", "OnEnter Bags.lua:1954", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            if not GameTooltip:SetInventoryItem("player", inventorySlot) then
                GameTooltip:SetText(bag == 5 and L["Reagent bag"] or L["Bag slot"], 1, 1, 1)
            end
            GameTooltip:Show()
            -- highlight this bag's items
            for b, list in pairs(buttons) do
                for _, button in pairs(list) do
                    if button:IsShown() then ns.SetBagButtonSearch(button, b == bag) end
                end
            end
        end)
        ns.SetScript(slotButton, "OnLeave", "OnLeave Bags.lua:1967", function()
            GameTooltip:Hide()
            ApplySearch()
        end)
        bagSlots[bag] = slotButton
    end
    -- order left to right: normal bags, special bags (quiver, ammo pouch ...), reagent bag
    function window.PlaceBagSlots()
        -- grouped by what is in the slot (not by slot number): a normal bag in the reagent slot
        -- counts as a normal bag, an empty reagent slot stays at the end
        local function Group(bag)
            if IsReagentBag(bag) then return 3 end
            return IsSpecialBag(bag) and 2 or 1
        end
        local order = {}
        for group = 1, 3 do
            for bag = 1, REAGENT_BAG do if Group(bag) == group then order[#order + 1] = bag end end
        end
        -- a wider gap between the groups, so special bags and the reagent slot read as separate
        local previous, previousBag
        for i = #order, 1, -1 do
            local slotButton = bagSlots[order[i]]
            slotButton:ClearAllPoints()
            if previous then
                slotButton:SetPoint("RIGHT", previous, "LEFT", Group(order[i]) ~= Group(previousBag) and -12 or -4, 0)
            else
                slotButton:SetPoint("BOTTOMRIGHT", -PAD, PAD)
            end
            previous, previousBag = slotButton, order[i]
        end
    end
    window.PlaceBagSlots()
    window.UpdateBagSlots()

    ns.SetScript(window, "OnShow", "OnShow Bags.lua:2001", function()
        if dirty then
            Layout()
        else
            -- nothing changed while closed: only what moves on its own (cooldowns started meanwhile,
            -- the junk coin at a merchant) instead of a full rebuild (~50 ms each opening, measured)
            local merchant = MerchantFrame:IsShown()
            for _, list in pairs(buttons) do
                for _, button in pairs(list) do
                    if button:IsShown() and button.muiItemID then
                        UpdateCooldown(button)
                        button.JunkIcon:SetShown(button.muiPoor and merchant or false)
                    end
                end
            end
        end
        PlaySound(SOUNDKIT.IG_BACKPACK_OPEN)
    end)
    ns.SetScript(window, "OnHide", "OnHide Bags.lua:2019", function()
        PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE)
        searchBox:SetText("")
        searchBox:ClearFocus()
        -- "New" lasts until close; on next open the items are sorted in
        C_NewItems.ClearAll() -- only the glow; "New" is handled by ExpireNewItems
        -- rebuild on next open only when something changes now: "New" items sorted in or another
        -- view (bag events while closed mark it themselves, see Refresh)
        local before = 0
        for _ in pairs(recent) do before = before + 1 end
        ExpireNewItems()
        local after = 0
        for _ in pairs(recent) do after = after + 1 end
        if view ~= "bags" or after ~= before then dirty = true end
        view = "bags"
        -- the new-item glow goes with ClearAll: take it off the buttons directly
        for _, list in pairs(buttons) do
            for _, button in pairs(list) do
                if button.NewItemTexture and button.NewItemTexture:IsShown() then
                    button.NewItemTexture:Hide()
                    button.flashAnim:Stop()
                    button.newitemglowAnim:Stop()
                end
            end
        end
        openedBy = nil
        -- Never call CloseAllBags here: from addon code it runs Blizzard's container code tainted
        -- (TokenTrackerOwner, filterFlags ...) and using bag items gets blocked until reload.
    end)
end

-- Open/close: Blizzard's calls (B key, Esc, bank ...) are hooked and decide for our window; Blizzard's
-- own (parked) frames may end up in a different state, that doesn't matter. Hooks of one call
-- arrive nested (ToggleAllBags -> OpenBag ...), so they are collected and the outermost wins.
local HOOK_KIND = {
    ToggleAllBags = "toggle", ToggleBackpack = "toggle", ToggleBag = "toggle",
    OpenAllBags = "open", OpenBackpack = "open", OpenBag = "open",
    CloseAllBags = "close", CloseBackpack = "close", CloseBag = "close",
}
local batch
local function ResolveBatch()
    local b = batch
    batch = nil
    if not (b and window) then return end
    local show
    if b.kind == "toggle" then show = not b.wasShown else show = b.kind == "open" end
    if show == window:IsShown() then return end
    openedBy = nil -- the player decided; NPC windows no longer close it
    window:SetShown(show)
end
local function OnBlizzardBagCall(kind)
    if not window then return end
    if not batch then
        batch = { wasShown = window:IsShown() }
        ns.After("Timer Bags.lua:2073", 0, ResolveBatch)
    end
    batch.kind = kind -- post-hooks fire inner first, so the last one is the outermost call
end

-- Own open/close for mUI code (NPC windows, micro menu, info bar): never Blizzard's functions,
-- those would run tainted. owner works like Blizzard's OpenAllBags(frame): only the window that
-- opened the bags closes them again.
function ns.OpenBagWindow(owner)
    if not window then
        if owner then OpenAllBags(owner) end -- mUI bags off: another bag addon follows Blizzard
        return
    end
    if window:IsShown() then return end
    window:Show()
    openedBy = owner
end

function ns.CloseBagWindow(owner)
    if not window then
        if owner then CloseAllBags(owner) end
        return
    end
    if openedBy and openedBy == owner then window:Hide() end
end

function ns.ToggleBagWindow()
    if not window then
        ToggleAllBags()
        return
    end
    window:SetShown(not window:IsShown())
    openedBy = nil
end

local function HideBlizzardBags()
    if ContainerFrameCombinedBags then ContainerFrameCombinedBags:SetParent(hidden) end
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        local frame = _G["ContainerFrame" .. i]
        if frame then frame:SetParent(hidden) end
    end
end

-- Vendor: sell junk and repair (guild bank first) ---------------------------------------------

local function SellJunkAndRepair()
    if ns.db.bagsAutoJunk == false then return end
    -- selling uses Blizzard's own "sell all junk" call (addons may not use items). No message of
    -- our own: the game already prints "You gained: ..." for the sale (#110)
    local hasJunk = false
    for _, bag in ipairs(BAGS) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.quality == Enum.ItemQuality.Poor and not info.hasNoValue then hasJunk = true end
        end
    end
    if hasJunk and C_MerchantFrame.SellAllJunkItems then
        -- bags with protected grey items are left out for this call (Junk.lua) and set back after
        local restore = ns.ExcludeProtectedBags and ns.ExcludeProtectedBags()
        pcall(C_MerchantFrame.SellAllJunkItems)
        if restore then ns.After("Timer Bags.lua:2133", 1, restore) end
    end

    if CanMerchantRepair() then
        local cost, canRepair = GetRepairAllCost()
        if canRepair and cost > 0 then
            local useGuild = ns.UseGuildRepair(cost)
            if useGuild or GetMoney() >= cost then
                RepairAllItems(useGuild)
                ns.Print((useGuild and L["Repaired for %s (guild bank)."] or L["Repaired for %s."])
                    :format(GetMoneyString(cost, true)))
            end
        end
    end
end

-- Guild bank pays only when the player turned it on (off by default) and the guild allows enough
function ns.UseGuildRepair(cost)
    if not ns.db.repairGuild or not IsInGuild() or not CanGuildBankRepair() then return false end
    local guildMoney = GetGuildBankWithdrawMoney()
    return guildMoney == -1 or guildMoney >= cost
end

-- Startup -------------------------------------------------------------------------------------

ns:On("PLAYER_LOGIN", "Bags.lua:2158", function()
    if not Enabled() then return end
    if C_AddOns.IsAddOnLoaded("BetterBags") then
        ns.Print(L["BetterBags is active – mUI bags stay off. Disable it to use ours."])
        return
    end
    CreateWindow()
    HideBlizzardBags()
    ns.AfterCombat(EnsureButtons) -- a /reload in combat waits
    -- Like Bagnon and BetterBags: while this tutorial is open, Blizzard's bag tooltip refresh pulses
    -- the collections micro button (CollectionsMicroButton_SetAlertShown) - in our button's execution
    if LE_FRAME_TUTORIAL_MOUNT_EQUIPMENT_SLOT_FRAME
        and not GetCVarBitfield("closedInfoFrames", LE_FRAME_TUTORIAL_MOUNT_EQUIPMENT_SLOT_FRAME) then
        SetCVarBitfield("closedInfoFrames", LE_FRAME_TUTORIAL_MOUNT_EQUIPMENT_SLOT_FRAME, true)
    end
    ns.After("Timer Bags.lua:2173", 2, ScanNewItems) -- items present at login don't count as new
    for _, name in ipairs({ "OpenAllBags", "CloseAllBags", "ToggleAllBags", "ToggleBackpack", "ToggleBag",
        "OpenBackpack", "CloseBackpack", "OpenBag", "CloseBag" }) do
        if _G[name] then ns.Hook("Hook Bags.lua:2176", name, function() OnBlizzardBagCall(HOOK_KIND[name]) end) end
    end
end)

-- Events arrive in bursts (equipping fires lock, bag, equipment events repeatedly ...): rebuild
-- once shortly after; with the bag closed, only on next open.
local pending
local function Refresh()
    if not window then return end
    EnsureButtons() -- bag sizes may arrive after login; no-op in combat
    if not window:IsShown() then
        dirty = true
        return
    end
    if pending then return end
    pending = true
    ns.After("Timer Bags.lua:2192", 0.05, function()
        pending = false
        if window:IsShown() then Layout() end
    end)
end

ns.RefreshBags = Refresh -- e.g. new upgrade scoring after a spec change
function ns.ApplyBagArrange() -- setting bagArrange
    if window and window.ApplyArrange then window.ApplyArrange() end
    Refresh()
end
ns:On("BAG_UPDATE_DELAYED", "Bags.lua:2203", Refresh)
ns:On("BAG_CONTAINER_UPDATE", "Bags.lua:2204", function()     -- bag swapped: new slots get buttons out of combat
    ns.AfterCombat(EnsureButtons)
    Refresh()
end)
ns:On("PLAYER_REGEN_ENABLED", "Bags.lua:2208", function()
    if not missingInCombat then return end
    missingInCombat = false
    EnsureButtons()
    Refresh()
end)
ns:On("PLAYER_EQUIPMENT_CHANGED", "Bags.lua:2214", Refresh)
ns:On("QUEST_ACCEPTED", "Bags.lua:2215", Refresh)
ns:On("UNIT_QUEST_LOG_CHANGED", "Bags.lua:2216", function(_, unit) if unit == "player" then Refresh() end end) -- fires for every group member
ns:On("ITEM_LOCK_CHANGED", "Bags.lua:2217", function(_, bag, slot)
    local button = bag and slot and buttons[bag] and buttons[bag][slot]
    if button and button:IsShown() then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        SetItemButtonDesaturated(button, info and info.isLocked)
    end
end)
ns:On("CURSOR_CHANGED", "Bags.lua:2224", function() if window and window:IsShown() then UpdateReagentSlots() end end)
ns:On("BAG_UPDATE_COOLDOWN", "Bags.lua:2225", function()
    if not (window and window:IsShown()) then return end
    for _, list in pairs(buttons) do
        for _, button in pairs(list) do
            if button:IsShown() and button.muiItemID then UpdateCooldown(button) end
        end
    end
end)
ns:On("MERCHANT_SHOW", "Bags.lua:2233", function() if window then SellJunkAndRepair() end end)

