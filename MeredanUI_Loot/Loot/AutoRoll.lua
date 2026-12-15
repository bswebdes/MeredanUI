-- Automatic rolls (#168, Comfort, off until the player switches it on): decides need / greed /
-- disenchant / pass for each group loot roll, waits a few seconds (the mUI roll window shows a
-- countdown, a click on any of its buttons takes over) and rolls. Settings > Loot > Rolls.
--
-- Rule order, the first that matches decides:
--   1. an upgrade for you (mUI's upgrade rating, optionally an empty gear slot) -> "Upgrade for you"
--      (default: left to you)
--   2. a recipe you can learn -> its own choice (default: left to you)
--   3. on your wishlist / not collected yet / a quest item -> left to you
--   4. binds when picked up and not allowed -> left to you
--   5. by quality: Uncommon / Rare / Epic -> greed, disenchant, pass or left to you
-- Greed becomes disenchant where it can ("Disenchant instead of greed"); a roll that isn't possible
-- (no need for your class, no greed) is left to you.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local ROLL = { pass = 0, need = 1, greed = 2, disenchant = 3 }
local QUALITY_KEY = {
    [Enum.ItemQuality.Uncommon] = "autoRollUncommon",
    [Enum.ItemQuality.Rare] = "autoRollRare",
    [Enum.ItemQuality.Epic] = "autoRollEpic",
}

local pending = {} -- [rollID] = { kind, at, delay, link, reason }
local rolled = {}  -- [rollID] = roll type mUI sent (confirm "binds when picked up" only for those)

local function Enabled() return ns.db and ns.db.autoRoll == true end

-- Where the player is: dungeons, raids or outdoors (everything else, e.g. scenarios)
local function WhereAllowed()
    local _, kind = IsInInstance()
    if kind == "party" then return ns.db.autoRollDungeons ~= false end
    if kind == "raid" then return ns.db.autoRollRaids ~= false end
    if kind == "pvp" or kind == "arena" then return false end
    return ns.db.autoRollWorld == true
end

-- Mount, pet or toy you don't have yet
local function NotCollected(itemID)
    if C_MountJournal and C_MountJournal.GetMountFromItem then
        local mountID = C_MountJournal.GetMountFromItem(itemID)
        if mountID then
            local collected = select(11, C_MountJournal.GetMountInfoByID(mountID))
            if collected == false then return true end
        end
    end
    if C_PetJournal and C_PetJournal.GetPetInfoByItemID then
        local speciesID = select(13, C_PetJournal.GetPetInfoByItemID(itemID))
        if speciesID and C_PetJournal.GetNumCollectedInfo then
            local owned = C_PetJournal.GetNumCollectedInfo(speciesID)
            if owned == 0 then return true end
        end
    end
    if C_ToyBox and C_ToyBox.GetToyInfo and PlayerHasToy and C_ToyBox.GetToyInfo(itemID) then
        if not PlayerHasToy(itemID) then return true end
    end
    return false
end

-- Kept for the player by the "Always leave to me" switches
local function LeftToYou(itemID)
    if ns.db.autoRollWishlist ~= false and ns.Wishlist and ns.Wishlist.Has(itemID) then return true end
    if ns.db.autoRollCollect ~= false and NotCollected(itemID) then return true end
    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
    local bindType = select(14, C_Item.GetItemInfo(itemID))
    if ns.db.autoRollQuest ~= false and (classID == Enum.ItemClass.Questitem or bindType == 4) then return true end
    return false
end

-- Recipe you can learn (#198): own choice, "Leave to me" by default. Recipes of another
-- profession or above your skill are not usable: those are rolled by quality as usual.
local function LearnableRecipe(itemID)
    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
    if classID ~= Enum.ItemClass.Recipe then return false end
    local usable = C_Item.IsUsableItem and C_Item.IsUsableItem(itemID)
    return usable ~= false
end

local function IsUpgrade(link)
    if not link then return false end
    if ns.db.autoRollEmptySlot ~= false and ns.FillsEmptySlot and ns.FillsEmptySlot(link) then return true end
    local percent = ns.UpgradePercent and ns.UpgradePercent(link)
    return type(percent) == "number" and percent > (ns.db.autoRollUpgradeMin or 0)
end

-- What mUI would roll: kind ("need", "greed", "disenchant", "pass") and whether it is an upgrade, or nil
function ns.AutoRollDecision(rollID)
    if not Enabled() or not WhereAllowed() then return nil end
    local _, name, _, quality, bindOnPickUp, canNeed, canGreed, canDisenchant = GetLootRollItemInfo(rollID)
    local link = GetLootRollItemLink(rollID)
    if not (name and link) then return nil end
    local itemID = C_Item.GetItemInfoInstant(link)
    if not itemID then return nil end
    local action, upgrade
    if IsUpgrade(link) then
        action, upgrade = ns.db.autoRollUpgrade or "manual", true
    elseif LearnableRecipe(itemID) then
        action = ns.db.autoRollRecipeAction or "manual"
    elseif LeftToYou(itemID) then
        return nil
    else
        local key = QUALITY_KEY[quality]
        action = key and ns.db[key] or "manual"
    end
    if action == "manual" then return nil end
    if bindOnPickUp and action ~= "pass" and not ns.db.autoRollBoP then return nil end
    if action == "greed" and ns.db.autoRollDisenchant ~= false and canDisenchant then action = "disenchant" end
    if action == "disenchant" and not canDisenchant then action = "greed" end
    if action == "need" and not canNeed then return nil end
    if action == "greed" and not canGreed then return nil end
    return action, upgrade, link
end

local ROLL_LABEL = {
    need = NEED or "Need", greed = GREED or "Greed", disenchant = ROLL_DISENCHANT or "Disenchant", pass = PASS or "Pass",
}

local function Roll(rollID)
    local entry = pending[rollID]
    pending[rollID] = nil
    if not entry then return end
    rolled[rollID] = ROLL[entry.kind]
    RollOnLoot(rollID, ROLL[entry.kind])
    if ns.db.autoRollChat ~= false then
        ns.Print("%s: %s", ROLL_LABEL[entry.kind], entry.link)
    end
    if ns.OnAutoRollChanged then ns.OnAutoRollChanged(rollID) end
end

-- Decide for a roll once (the roll window and the event both call it); starts the countdown
function ns.AutoRollBegin(rollID)
    if not rollID or pending[rollID] or rolled[rollID] then return end
    local kind, upgrade, link = ns.AutoRollDecision(rollID)
    if not kind then return end
    local delay = ns.db.autoRollDelay or 3
    pending[rollID] = { kind = kind, at = GetTime() + delay, delay = delay, link = link, upgrade = upgrade }
    if delay <= 0 then return Roll(rollID) end
    ns.After("Timer AutoRoll.lua:138", delay, function() Roll(rollID) end)
end

-- The countdown of a roll for the roll window: kind, seconds left, total, or nil
function ns.AutoRollPending(rollID)
    local entry = rollID and pending[rollID]
    if not entry then return nil end
    return entry.kind, math.max(entry.at - GetTime(), 0), entry.delay
end

-- The player clicked a button in the roll window: mUI keeps out of this roll
function ns.AutoRollCancel(rollID)
    if rollID and pending[rollID] then
        pending[rollID] = nil
        rolled[rollID] = false
        if ns.OnAutoRollChanged then ns.OnAutoRollChanged(rollID) end
    end
end

ns:On("START_LOOT_ROLL", "AutoRoll.lua:157", function(_, rollID) ns.AutoRollBegin(rollID) end)
ns:On("CANCEL_LOOT_ROLL", "AutoRoll.lua:158", function(_, rollID)
    pending[rollID], rolled[rollID] = nil, nil
end)

-- "Binds when picked up" / disenchant asks for confirmation: confirmed only for rolls mUI made itself
-- (the player allowed bind on pickup, otherwise mUI never rolls on those)
local function Confirm(_, rollID, rollType)
    local sent = rolled[rollID]
    if not sent or sent ~= rollType then return end
    ConfirmLootRoll(rollID, rollType)
    StaticPopup_Hide("CONFIRM_LOOT_ROLL", rollID)
end
ns:On("CONFIRM_LOOT_ROLL", "AutoRoll.lua:170", Confirm)
ns:On("CONFIRM_DISENCHANT_ROLL", "AutoRoll.lua:171", Confirm)
