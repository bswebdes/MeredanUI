-- Forever Pawn: upgrade scoring for WoW Forever (level 60, Classic stats). Same display as Retail
-- (arrow in bags/loot/rolls, "+x %" in the tooltip), but own scoring:
--   - Weights per class and talent tree from the weight source (WeightSources.lua): the chosen mUI
--     profile, else the defaults in ForeverWeights.lua (WoWSims + Forever Codex), or a Pawn scale.
--     With Forever Leveling BiS as the source, its item scores replace the weights.
--   - Item stats from C_Item.GetItemStats; what is missing there (hit, crit, spell damage ... are
--     often only "Equip: ..." lines in Forever) is parsed from the tooltip by German/English
--     keywords. Percent -> rating as in WoWSims (14 = 1 % crit, 10 = 1 % hit).
--   - Weapon DPS: weight from the data, else Classic rule of thumb 1 DPS ~ 14 attack power.
--   - Percent = difference to the replaced item, relative to the value of all equipped gear
--     ("damage" mode) or to the replaced item ("item" mode).
-- Sockets, enchants and set bonuses are ignored. Only items the player can wear (no red text). The
-- tooltip report (ForeverItemReport) also covers items whose only red line is the required level.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local Readable = ns.Readable

-- WoWSims Forever (sim/core/base_stats_auto_gen.go): rating per 1 %
local RATING_PER_PERCENT = { crit = 14, hit = 10, haste = 10, exp = 10, dodge = 12, parry = 15, block = 5 }
-- Weapon skill has no published weight. WoWSims' Feral Combat skill (same mechanic) is worth about
-- 10 hit rating per point, so 1 weapon skill counts like 1 % hit
local SKILL_AS_HIT = 10
-- Stamina/armor are worth 0 damage for DPS specs, yet more is never worse: a tiny weight so a pure
-- stamina upgrade still shows as "slightly better" without moving real damage comparisons
local TIEBREAK = { sta = 0.001, armor = 0.0001 }
-- Default talent tree while no points are spent (typical leveling spec)
local DEFAULT_TREE = { WARRIOR = 1, ROGUE = 2, PRIEST = 3, DRUID = 2, SHAMAN = 2, PALADIN = 3 }

local API_STATS = {
    ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
    ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi",
    ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
    ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", ITEM_MOD_MANA_REGEN_SHORT = "mp5",
    ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_HIT_MELEE_RATING_SHORT = "hit", ITEM_MOD_HIT_SPELL_RATING_SHORT = "hit",
    ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "crit", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "crit",
    ITEM_MOD_HASTE_RATING_SHORT = "haste", ITEM_MOD_EXPERTISE_RATING_SHORT = "exp",
    ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "arp", ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def",
    ITEM_MOD_DODGE_RATING_SHORT = "dodge", ITEM_MOD_PARRY_RATING_SHORT = "parry",
    ITEM_MOD_BLOCK_VALUE_SHORT = "blockvalue", ITEM_MOD_SPELL_PENETRATION_SHORT = "spellpen",
    RESISTANCE0_NAME = "armor",
}
-- "Spell damage and healing" counts for both
local API_BOTH = { ITEM_MOD_SPELL_POWER_SHORT = true, ITEM_MOD_SPELL_POWER = true }
local API_PERCENT = { -- percent variants without "rating"
    ITEM_MOD_HIT_SHORT = "hit", ITEM_MOD_HIT_SPELL_SHORT = "hit", ITEM_MOD_CRIT_SHORT = "crit",
    ITEM_MOD_CRIT_SPELL_SHORT = "crit", ITEM_MOD_HASTE_SHORT = "haste",
}

-- School keywords (de/en) -> weight key
local SCHOOLS = {
    { "feuer", "fire", key = "fire" }, { "frost", "frost", key = "frost" },
    { "schatten", "shadow", key = "shadow" }, { "arkan", "arcane", key = "arcane" },
    { "natur", "nature", key = "nature" }, { "heilig", "holy", key = "holy" },
}

local function Has(text, ...)
    for i = 1, select("#", ...) do
        if text:find((select(i, ...)), 1, true) then return true end
    end
    return false
end

-- string.lower leaves umlauts alone ("Äxte" vs "Einhandäxte")
local function Lower(text) return (text:lower():gsub("Ä", "ä"):gsub("Ö", "ö"):gsub("Ü", "ü")) end

-- Parse one "Equip:" line (already lowercased) into stats; weapons = lowercased weapon types the
-- skill bonus can apply to ("Axes +1." only counts while wielding an axe)
local function ParseEquipLine(text, stats, weapons)
    -- Ignore bonuses against one creature type ("+4 attack power against humanoids") - otherwise the
    -- item would be scored as if it had full attack power
    if Has(text, " gegen ", " against ", "when fighting", "im kampf gegen") then return end
    local number = tonumber((text:match("(%d+[%.,]?%d*)") or ""):gsub(",", "."), 10)
    if not number then return end
    local percent = text:find("%", 1, true) ~= nil
    local function Put(key, value)
        if percent and RATING_PER_PERCENT[key] then value = value * RATING_PER_PERCENT[key] end
        stats[key] = math.max(stats[key] or 0, value)
    end
    if percent then
        -- expertise first: its text also says dodge/parry
        if Has(text, "dodged or parried", "ausweichen oder sie parieren") then return Put("exp", number) end
        if Has(text, "dodge", "auszuweichen") then return Put("dodge", number) end
        if Has(text, "parry", "parieren") then return Put("parry", number) end
        if Has(text, "block") then return Put("block", number) end
        if Has(text, "kritisch", "critical") then return Put("crit", number) end
        if Has(text, "tempo", "haste", "attack speed", "angriffsgeschwindigkeit") then return Put("haste", number) end
        if Has(text, "treffer", "hit") then return Put("hit", number) end
        return
    end
    if Has(text, "angriffskraft", "attack power") then
        return Put(Has(text, "distanz", "ranged") and "rap" or "ap", number)
    end
    if Has(text, "mana") and Has(text, "5 sek", "5 sec") then return Put("mp5", number) end
    local healing = Has(text, "heilung", "healing")
    local damage = Has(text, "schaden", "damage")
    if healing and damage then Put("sp", number); return Put("heal", number) end
    if healing then return Put("heal", number) end
    if damage and Has(text, "zauber", "spell") then
        for _, school in ipairs(SCHOOLS) do
            if Has(text, school[1], school[2]) then return Put(school.key, number) end
        end
        return Put("sp", number)
    end
    if Has(text, "verteidigung", "defense") then return Put("def", number) end
    if Has(text, "wilder kampf", "feral combat") then return Put("feral", number) end
    -- weapon skill: "Axes +1." / "Increased Axes +1." / "Äxte +1."
    local name = text:gsub("^%s*increased%s+", ""):gsub("^%s*erhöhte%s+", ""):match("^%s*(.-)%s*%+%d+%.?%s*$")
    -- "Increased Fishing +20" on fishing poles is a profession skill, but "fishing" is also part of
    -- the pole's own weapon type "Fishing Poles" and scored as 20 weapon skill (#146)
    if name and name ~= "" and not Has(name, "fishing", "angeln") then
        local twoHand = Has(name, "two-hand", "zweihand")
        for _, weapon in ipairs(weapons or {}) do
            if weapon:find(name, 1, true) and twoHand == Has(weapon, "two-hand", "zweihand") then
                stats.wskill = math.max(stats.wskill or 0, number)
                return
            end
        end
    end
end

-- Weapon types a skill bonus on this item could apply to: the item itself if it's a weapon, else
-- what's equipped in main hand, off hand and ranged slot
local function WeaponTypes(link)
    local out = {}
    local function Add(l)
        if not l then return end
        local _, _, subType, _, _, classID = C_Item.GetItemInfoInstant(l)
        if subType and classID == Enum.ItemClass.Weapon then out[#out + 1] = Lower(subType) end
    end
    Add(link)
    if #out == 0 then
        for _, slot in ipairs({ 16, 17, 18 }) do Add(GetInventoryItemLink("player", slot)) end
    end
    return out
end

-- Level from a "Requires Level 20" line (ITEM_MIN_LEVEL), nil for any other text
local minLevelPattern
local function MinLevel(text)
    if not minLevelPattern then
        local escaped = (ITEM_MIN_LEVEL or "Requires Level %d"):gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
        minLevelPattern = "^" .. escaped:gsub("%%%%d", "(%%d+)") .. "$"
    end
    return tonumber(text:match(minLevelPattern))
end

-- Tooltip lines: read equip effects, detect red text (not wearable). Results: wearable now; the only
-- red is the weapon type line ("One-Hand ... Sword") = weapon skill not learned yet; the only red is
-- the required level; that level
local function IsRed(color) return color and color.r and color.r > 0.99 and color.g < 0.2 and color.b < 0.2 end
local function ReadTooltip(link, stats)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink(link)
    if not data or not data.lines then return true end
    local equip = (ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:"):lower()
    local equipLoc = select(4, C_Item.GetItemInfoInstant(link))
    local slotText = equipLoc and _G[equipLoc]
    local skillRed, levelRed, otherRed = false, false, false
    local minLevel
    local weapons
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if Readable(text) and text and text ~= "" then
            local right = Readable(line.rightText) and line.rightText or nil
            local typeLine = right and right ~= "" and text == slotText
            if typeLine and (IsRed(line.leftColor) or IsRed(line.rightColor)) then
                skillRed = true
            elseif IsRed(line.leftColor) or (right and IsRed(line.rightColor)) then
                local level = MinLevel(text)
                if level then levelRed, minLevel = true, level else otherRed = true end
            end
            local lower = Lower(text)
            if lower:sub(1, #equip) == equip then
                weapons = weapons or WeaponTypes(link)
                ParseEquipLine(lower:sub(#equip + 1), stats, weapons)
            end
        end
    end
    -- a red level line keeps the item off the bag arrows; skillOnly stays false as before, so a weapon
    -- that also needs a higher level is not offered as learnable at a weapon master
    return not (skillRed or levelRed or otherRed), skillRed and not levelRed and not otherRed,
        levelRed and not skillRed and not otherRed, minLevel
end

-- Item stats (nil = data not loaded yet), then the ReadTooltip results: wearable?, only the weapon
-- skill missing?, only the level too low?, required level
local itemCache, itemCount = {}, 0
local ITEM_MAX = 1000 -- auction house browsing adds hundreds of links: start over at the cap
local function ItemStats(link)
    local cached = itemCache[link]
    if cached then return cached.stats, cached.usable, cached.skillOnly, cached.levelOnly, cached.minLevel end
    -- Only score once the item is loaded (otherwise tooltip lines are missing and we'd cache garbage)
    local itemID = C_Item.GetItemInfoInstant(link)
    if itemID and not C_Item.IsItemDataCachedByID(itemID) then
        C_Item.RequestLoadItemDataByID(itemID)
        return
    end
    local api = C_Item.GetItemStats(link)
    if not api then return end
    local stats = {}
    for key, value in pairs(api) do
        if Readable(key) and Readable(value) and type(value) == "number" then
            if API_STATS[key] then stats[API_STATS[key]] = (stats[API_STATS[key]] or 0) + value
            elseif API_BOTH[key] then stats.sp = (stats.sp or 0) + value; stats.heal = (stats.heal or 0) + value
            elseif API_PERCENT[key] then
                local stat = API_PERCENT[key]
                stats[stat] = (stats[stat] or 0) + value * RATING_PER_PERCENT[stat]
            elseif key == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then stats.dps = value end
        end
    end
    local usable, skillOnly, levelOnly, minLevel = ReadTooltip(link, stats)
    itemCount = itemCount + 1
    if itemCount > ITEM_MAX then
        wipe(itemCache)
        itemCount = 1
    end
    itemCache[link] = { stats = stats, usable = usable, skillOnly = skillOnly, levelOnly = levelOnly, minLevel = minLevel }
    return stats, usable, skillOnly, levelOnly, minLevel
end

-- Wearable? (no red tooltip lines; nil = not loaded yet) - used for "fills empty slot"
function ns.ItemUsable(link)
    local _, usable = ItemStats(link)
    return usable
end

-- Points per talent tree (1-3). Forever has no GetTalentTabInfo: the three trees are the trait groups
-- of the active config, read like the talent window (Talents/Talents.lua)
local function TreePoints()
    if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetGroupCurrencyInfo) then return end
    local configID = C_ClassTalents.GetActiveConfigID()
    local config = configID and C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return end
    local groups = C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}
    table.sort(groups, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
    local ids, index = {}, {}
    for i = 1, math.min(3, #groups) do
        ids[i] = groups[i].groupID
        index[groups[i].groupID] = i
    end
    local points = {}
    for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids) or {}) do
        local currency = info.currencyInfos and info.currencyInfos[1]
        local i = index[info.traitNodeGroupID]
        if i then points[i] = currency and currency.spent or 0 end
    end
    return points
end

-- Talent tree with the most points (else the class default), then whether the points were read
local function ActiveTree(class)
    local ok, points = pcall(TreePoints)
    local best, bestPoints = nil, 0
    for tab = 1, 3 do
        local n = ok and points and points[tab]
        if type(n) == "number" and n > bestPoints then best, bestPoints = tab, n end
    end
    return best or DEFAULT_TREE[class] or 1, ok and points ~= nil
end

-- Talent tree for the weights, and whether a feral druid counts as bear: bear and cat share the
-- tree; the last form used decides (see CheckDruidForm). Kept until Reset (talent changes and form
-- changes reset), once the talent points could be read.
local activeTree, activeBear
local function TreeAndForm()
    if activeTree then return activeTree, activeBear end
    local _, class = UnitClass("player")
    local tree, read = ActiveTree(class)
    local bear = class == "DRUID" and tree == 2 and ns.char and ns.char.druidBear or false
    if read then activeTree, activeBear = tree, bear end
    return tree, bear
end

-- ns.TalentTrees (Talents/Talents.lua) for the tooltip's spec line, kept like the tree above; nil
-- while the talent data has not loaded
local talentTrees
local function TalentTrees()
    if not talentTrees and ns.TalentTrees then talentTrees = ns.TalentTrees() end
    return talentTrees
end

-- Short tree names where the talent data's name is long ("Shadow Magic", "Feral Combat"); the name
-- itself otherwise, nil while the talent data has not loaded
local SHORT_TREE = { PRIEST = { [3] = "Shadow" }, DRUID = { [2] = "Feral" } }
ns.ForeverTreeName = function(class, key, name)
    if not name then return end
    local short = SHORT_TREE[class] and SHORT_TREE[class][key]
    return short and ns.L[short] or name
end

-- Weights and source, cached until Reset (ns.WeightsChanged calls it on every change)
local weights, source
local function Weights()
    if weights then return weights end
    local tree, bear = TreeAndForm()
    weights = ns.ActiveWeights((select(2, UnitClass("player"))), tree, bear)
    return weights
end

local function Source()
    source = source or ns.WeightSource()
    return source
end

-- Score of item stats; slotKind ("main", "off", "ranged" or nil) picks the weapon DPS weight.
-- Second result: the part of the score that comes from TIEBREAK alone
local function ScoreStats(stats, w, slotKind)
    if not w then return 0, 0 end
    local score, tiebreak = 0, 0
    for key, value in pairs(stats) do
        local weight = w[key] or TIEBREAK[key]
        if key == "wskill" then weight = w.wskill or (w.hit or 0) * SKILL_AS_HIT end
        if key ~= "dps" and weight then score = score + value * weight end
        if not w[key] and TIEBREAK[key] then tiebreak = tiebreak + value * TIEBREAK[key] end
    end
    if stats.dps then
        -- Weapon DPS: own weight, else Classic rule of thumb 1 DPS ~ 14 attack power
        local dpsWeight
        if slotKind == "ranged" then dpsWeight = w.rangeddps or (w.rap or w.ap or 0) * 14
        elseif slotKind == "off" then dpsWeight = w.ohdps or (w.mhdps or (w.ap or 0) * 14) * 0.5
        else dpsWeight = w.mhdps or (w.ap or 0) * 14 end
        score = score + stats.dps * dpsWeight
    end
    return score, tiebreak
end

-- Score, then its TIEBREAK part (nil for FLBiS). nil = not scorable yet. With FLBiS as the source a
-- pending or failed FLBiS score stays nil: the comparison is skipped instead of mixing FLBiS and mUI
-- numbers.
local function Score(link, slotKind)
    if not link then return 0 end
    if Source() == "flbis" then return (ns.FLBiSScore(link, slotKind == "off")) end
    local stats = ItemStats(link)
    if not stats then return nil end
    return ScoreStats(stats, Weights(), slotKind)
end

-- Score without the TIEBREAK part: "item" mode divides by this, so a replaced item with only stamina
-- or armor does not turn into a huge percent
local function Weighted(score, tiebreak) return score - (tiebreak or 0) end

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }
local OFF_HAND = { INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }
local MAIN_HAND = { INVTYPE_2HWEAPON = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }

local function Equipped(slot) return GetInventoryItemLink("player", slot) end
local function EquipLoc(link) return link and select(4, C_Item.GetItemInfoInstant(link)) end
local function IsGear(equipLoc) return equipLoc and (SLOTS[equipLoc] or OFF_HAND[equipLoc] or MAIN_HAND[equipLoc]) end
local function SlotKind(equipLoc)
    if RANGED[equipLoc] then return "ranged" end
    if OFF_HAND[equipLoc] then return "off" end
    if MAIN_HAND[equipLoc] then return "main" end
end

-- Slot the item is equipped in (main hand before off hand), nil when not equipped
local function EquippedSlot(equipLoc, link)
    for _, slot in ipairs(SLOTS[equipLoc] or { 16, 17 }) do
        if Equipped(slot) == link then return slot end
    end
end

-- What the new item would replace: score, link (score 0 and no link = empty slot), and the base of the
-- "item" mode percent: the replaced score without TIEBREAK, for a weapon the main hand's and the off
-- hand's together (FLBiS divides a weapon's gain by both hands). Nothing when not comparable or the
-- item is the equipped one.
local function Replaced(equipLoc, link)
    local slots = SLOTS[equipLoc]
    if slots then
        local worst, worstLink, worstWeighted
        for _, slot in ipairs(slots) do
            local current = Equipped(slot)
            if current == link then return end
            local score, tiebreak = Score(current, RANGED[equipLoc] and "ranged" or nil)
            if not score then return end
            if not worst or score < worst then
                worst, worstLink, worstWeighted = score, current, Weighted(score, tiebreak)
            end
        end
        return worst, worstLink, worstWeighted
    end
    local main, off = Equipped(16), Equipped(17)
    if link == main or link == off then return end
    local mainScore, mainTiebreak = Score(main, "main")
    local offScore, offTiebreak = Score(off, "off")
    if not (mainScore and offScore) then return end
    local hands = Weighted(mainScore, mainTiebreak) + Weighted(offScore, offTiebreak)
    if equipLoc == "INVTYPE_2HWEAPON" then return mainScore + offScore, main or off, hands end
    if OFF_HAND[equipLoc] then
        if EquipLoc(main) == "INVTYPE_2HWEAPON" then
            -- the two-hander makes way; an off-hand weapon also needs dual wield (as ns.FillsEmptySlot)
            if equipLoc == "INVTYPE_WEAPONOFFHAND" and not (CanDualWield and CanDualWield()) then return end
            return mainScore, main, hands
        end
        return offScore, off, hands
    end
    if equipLoc == "INVTYPE_WEAPONMAINHAND" then return mainScore, main, hands end
    if equipLoc == "INVTYPE_WEAPON" then
        if off and EquipLoc(main) ~= "INVTYPE_2HWEAPON" and CanDualWield and CanDualWield() and not OFF_HAND[EquipLoc(off)] then
            if offScore < mainScore then return offScore, off, hands end
        end
        return mainScore, main, hands
    end
end

-- Score of all equipped gear (baseline for the percentages). Kept until Reset, but only once every
-- equipped item has a score: an item not loaded yet (or still pending in FLBiS) counts as 0 for now.
local gearTotal
local function GearScore()
    if gearTotal then return gearTotal end
    local total, complete = 0, true
    for slot = 1, 18 do
        local kind = slot == 18 and "ranged" or slot == 17 and "off" or slot == 16 and "main" or nil
        local score = Score(Equipped(slot), kind)
        if score then total = total + score else complete = false end
    end
    if complete then gearTotal = total end
    return total
end

-- mode nil: wearable now. "learn": only the weapon skill is missing and the class can learn it.
-- "later": wearable now or once the player reaches the required level.
local function Allowed(link, mode)
    local _, usable, skillOnly, levelOnly = ItemStats(link)
    if mode == "learn" then return usable == false and skillOnly and ns.ClassCanLearn and ns.ClassCanLearn(link) end
    if mode == "later" then return usable ~= false or levelOnly end
    return usable ~= false
end

-- Percent for a gain. "item" mode: relative to base, Replaced's third result. "damage" mode, or base
-- not above 0: relative to all equipped gear, at least the item's own score (nil when that is not
-- above 0)
local function GainPercent(gain, base, score)
    if ns.UpgradeMode() == "item" and base > 0 then return gain / base * 100 end
    local total = math.max(GearScore(), score)
    if total <= 0 then return end
    return gain / total * 100
end

-- One-hander while dual wielding: percent for main hand and off hand, then the item's off-hand
-- score (nil = not that case)
local function Hands(link, mode)
    if not Weights() then return end
    local equipLoc = EquipLoc(link)
    if equipLoc ~= "INVTYPE_WEAPON" then return end
    local main, off = Equipped(16), Equipped(17)
    if not off or link == main or link == off or EquipLoc(main) == "INVTYPE_2HWEAPON"
        or not (CanDualWield and CanDualWield()) or OFF_HAND[EquipLoc(off)] then return end
    if not Allowed(link, mode) then return end
    local asMain, asOff = Score(link, "main"), Score(link, "off")
    local mainScore, mainTiebreak = Score(main, "main")
    local offScore, offTiebreak = Score(off, "off")
    if not (asMain and asOff and mainScore and offScore) or asMain <= 0 then return end
    -- both hands against the same base: in "item" mode both weapons (as Replaced), in "damage" mode
    -- the total, at least the item's main hand score
    local hands = Weighted(mainScore, mainTiebreak) + Weighted(offScore, offTiebreak)
    return GainPercent(asMain - mainScore, hands, asMain), GainPercent(asOff - offScore, hands, asMain), asOff
end

local function Percent(link, mode)
    if not Weights() then return end
    local equipLoc = EquipLoc(link)
    if not IsGear(equipLoc) or not Allowed(link, mode) then return end
    local score = Score(link, SlotKind(equipLoc))
    if not score or score <= 0 then return end
    -- One-hander while dual wielding: score it for the hand it would go into (off hand DPS counts
    -- less), best of both hands
    local mainPct, offPct = Hands(link, mode)
    if mainPct then return math.max(mainPct, offPct) end
    local replaced, _, base = Replaced(equipLoc, link)
    if not replaced then return end
    return GainPercent(score - replaced, base, score)
end

function ns.ForeverUpgradePercent(link) return Percent(link) end

-- Weapon the class could use after learning its skill: skill name, then percent (or main, off).
-- Only for the tooltip - never a bag arrow.
function ns.ForeverLearnable(link)
    if not Allowed(link, "learn") then return end
    local skill = select(7, C_Item.GetItemInfo(link))
    if not skill then return end
    local mainPct, offPct = Hands(link, "learn")
    if mainPct then return skill, mainPct, offPct end
    local percent = Percent(link, "learn")
    if percent then return skill, percent end
end

-- Gear, level, talents or weights changed -> recompute. keepPools: a gear change alone doesn't change
-- which items are in the BiS pools or how they score, so their (costly) rebuild is skipped.
local function Reset(keepPools)
    wipe(itemCache)
    itemCount = 0
    weights, source, gearTotal = nil, nil, nil
    activeTree, activeBear, talentTrees = nil, nil, nil
    if not keepPools and ns.BisRankReset then ns.BisRankReset() end
    if ns.RefreshBags then ns.RefreshBags() end
end

-- One reset per burst (equipping a set fires PLAYER_EQUIPMENT_CHANGED for every piece)
local resetPending, resetPools = false, false
local function ResetSoon(keepPools)
    if not keepPools then resetPools = true end
    if resetPending then return end
    resetPending = true
    ns.After("Timer ForeverPawn.lua:513", 0.3, function()
        resetPending = false
        local pools = resetPools
        resetPools = false
        Reset(not pools)
    end)
end
-- Druid: remember whether the last shapeshift was bear or cat (power type rage / energy); caster and
-- travel forms keep the last choice, so a bear tank stays scored as a tank between pulls
local function CheckDruidForm()
    if not ns.char then return end
    local power = UnitPowerType("player")
    if not Readable(power) then return end
    local rage = Enum.PowerType and Enum.PowerType.Rage or 1
    local energy = Enum.PowerType and Enum.PowerType.Energy or 3
    if power ~= rage and power ~= energy then return end
    local bear = power == rage
    if (ns.char.druidBear or false) ~= bear then
        ns.char.druidBear = bear
        Reset()
    end
end

ns:On("PLAYER_LOGIN", "ForeverPawn.lua:536", function()
    if not ns.IS_FOREVER then return end
    -- the character entry can change at login (Core.lua): read weights and source again
    weights, source, gearTotal = nil, nil, nil
    activeTree, activeBear, talentTrees = nil, nil, nil
    if select(2, UnitClass("player")) == "DRUID" then
        ns:On("UPDATE_SHAPESHIFT_FORM", "ForeverPawn.lua:542", CheckDruidForm)
        CheckDruidForm()
    end
    for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED",
        "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED" }) do
        local keepPools = event == "PLAYER_EQUIPMENT_CHANGED"
        pcall(ns.On, ns, event, function() ResetSoon(keepPools) end)
    end
end)

-- Everything the tooltip shows about an item. nil when the item is not loaded or not gear, there are
-- no weights, the active source cannot score it, or the player cannot wear it now or at a higher
-- level (a weapon only learnable at a weapon master goes through ForeverLearnable).
-- replacedScore and replacedLink stay nil for an equipped item, an empty slot, or when the replaced
-- item has no score from the active source. gain and pct are set together, or not at all (also when
-- neither the gear nor the item scores above 0); for an empty slot the gain is the item's score. A
-- one-hander while dual wielding also gets mainPct, offPct and offScore, its score in the off hand. A
-- one-hander equipped in the off hand (and not in the main hand too), or one that fills the empty off
-- hand while dual wielding, gets hand = "off" and offScore, nil while FLBiS still loads that score.
-- noPct: "item" mode, and what the item replaces scores 0 (a fishing pole). pct then comes from the
-- gear total, for the bag arrow; the tooltip shows the gain without it, as FLBiS does.
function ns.ForeverItemReport(link)
    if not link or not Weights() then return end
    local itemID, _, _, equipLoc = C_Item.GetItemInfoInstant(link)
    if not IsGear(equipLoc) then return end
    local stats, _, _, levelOnly, minLevel = ItemStats(link)
    if not stats or not Allowed(link, "later") then return end
    local kind = SlotKind(equipLoc)
    local score = Score(link, kind)
    if not score then return end
    local slot = EquippedSlot(equipLoc, link)
    local report = { score = score, equipLoc = equipLoc, itemID = itemID, slotKind = kind, equipped = slot ~= nil }
    if levelOnly and minLevel and minLevel > (UnitLevel("player") or 0) then report.reqLevel = minLevel end
    if slot then
        if slot == 17 and equipLoc == "INVTYPE_WEAPON" then
            report.hand, report.offScore = "off", (Score(link, "off"))
        end
        return report
    end
    local replaced, replacedLink, base = Replaced(equipLoc, link)
    if replaced then -- also for an empty slot: score 0, no link
        if replacedLink then report.replacedScore, report.replacedLink = replaced, replacedLink end
        local pct = GainPercent(score - replaced, base, score)
        if pct then
            report.gain, report.pct = score - replaced, pct
            if replacedLink and base <= 0 and ns.UpgradeMode() == "item" then report.noPct = true end
        end
    end
    report.mainPct, report.offPct, report.offScore = Hands(link, "later")
    local main = Equipped(16)
    if equipLoc == "INVTYPE_WEAPON" and main and not Equipped(17) and EquipLoc(main) ~= "INVTYPE_2HWEAPON"
        and CanDualWield and CanDualWield() then
        report.hand, report.offScore = "off", (Score(link, "off"))
    end
    return report
end

ns.FOREVER_RATING_PER_PERCENT = RATING_PER_PERCENT
-- score only: a second value would leak into calls like math.max(best, ns.ForeverScoreStats(...))
ns.ForeverScoreStats = function(stats, w, slotKind) return (ScoreStats(stats, w, slotKind)) end
ns.ForeverActiveTree = TreeAndForm
ns.ForeverTalentTrees = TalentTrees
ns.ForeverReset = Reset

-- timed while /mui perf runs
ns.ForeverItemReport = ns.PerfProbe("Upgrades: item report", ns.ForeverItemReport)
