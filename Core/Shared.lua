-- Small pieces several modules use (base + modules split): data and helpers that must exist even
-- when the module they came from is switched off.
local _, ns = ...

-- Upgrade colours: arrows and gains in bags, loot, character window, tooltips (Upgrades module)
ns.UPGRADE_COLORS = {
    green = { 0.25, 0.9, 0.35 },
    red = { 1, 0.3, 0.3 },
    grey = { 0.62, 0.62, 0.62 }, -- only after learning the weapon skill
}
ns.UPGRADE_COLOR = ns.UPGRADE_COLORS.green

-- Top of the player/target frames below screen center: the action bars and layouts align to it, also
-- when the unit frames module is off (then it is just the default spot)
ns.FRAME_TOP_Y = 200

-- Width of a horizontal 12-button bar (Shift/Alt): the action bars use it, the info bar matches it
-- (also without the action bar module)
ns.EXTRA_BAR_BUTTON = 36

-- Sample auras for both previews (settings window and /mui t), so both show the same, as many as
-- the settings ask for (up to 12): { icon, time left, stacks, dispel type, foreign (gray), band }
ns.SAMPLE_AURAS = {
    playerBuffs = {
        { 132294, "4" }, { 458733, "5" }, { 136114, "7" }, { 132307, "12" }, { 136103, "15" },
        { 458737, "19" }, { 136088, "22" }, { 134712, "25" }, { 132306, "33" }, { 136012, "38" },
        { 136101, "45" }, { 132285, "1m" },
    },
    playerDebuffs = {
        { 136139, "12", nil, "Curse", nil, true }, { 136007, "8", 3, "Poison", nil, true },
        { 136071, "5", nil, "Magic", nil, true }, { 136113, "21", nil, "Disease", nil, true },
        { 132302, "14", 2, nil, nil, true }, { 136091, "3", nil, nil, nil, true },
        { 136022, "9", nil, "Magic", nil, true }, { 136020, "17", nil, "Curse", nil, true },
        { 136025, "2m", nil, nil, nil, true }, { 136033, "30", nil, "Magic", nil, true },
        { 135813, "6", nil, nil, nil, true }, { 136118, "11", nil, nil, nil, true },
    },
    -- on enemies: your debuffs first (coloured band), then other players' (gray)
    enemyDebuffs = {
        { 132302, "18", nil, nil, nil, true }, { 132297, "12", 2, nil, nil, true }, { 236270, "6", nil, nil, nil, true },
        { 132298, "3", nil, nil, nil, true }, { 136118, "7", nil, nil, nil, true },
        { 136139, "22", nil, nil, true }, { 136007, "9", 3, nil, true }, { 136091, "14", nil, nil, true },
        { 136022, "5", nil, nil, true }, { 136025, "11", nil, nil, true }, { 132090, "30", nil, nil, true },
        { 135848, "2m", nil, nil, true },
    },
    enemyBuffs = {
        { 132117, "9", nil, "Enrage", nil, true }, { 136075, "20", nil, "Magic", nil, true }, { 135940, "8" },
        { 136090, "6" }, { 135987, "14" }, { 136118, "25" }, { 132333, "33" }, { 135932, "45" },
        { 136085, "52" }, { 135964, "1m" }, { 132341, "2m" }, { 136048, "3m" },
    },
    -- focus/boss/battleground: on the right of the row (purgeable with band, important ones)
    sideBuffs = { { 136075, "20", nil, "Magic", nil, true }, { 132117, "9", nil, "Enrage", nil, true }, { 135940, "8" } },
}
function ns.ExtraBarWidth()
    return 12 * ns.Snap(ns.EXTRA_BAR_BUTTON) + 11 * ns.MAIN_BAR.gapPixels * ns.PixelSize()
end

-- Holders of the pet, stance and totem bar (filled by the action bar module). Older versions let Edit
-- Mode save these names as anchors for Blizzard's bars. Without the frame Blizzard's bar loses its place
-- (invisible, "Couldn't find region"), so they exist without the module too, with a usable default spot.
for i, name in ipairs({ "MeredanUIStanceBar", "MeredanUIPetBar", "MeredanUITotemBar" }) do
    local holder = CreateFrame("Frame", name, UIParent, "SecureHandlerStateTemplate")
    holder:SetSize(320, 30)
    holder:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 130 + (i - 1) * 36)
end

-- Own characters ----------------------------------------------------------------------------------
-- Server number in the player GUID ("Player-6952-..."): on PvE, Forever reports no realm name or
-- realm ID at all, so the GUID is the only reliable source
function ns.ServerID()
    local guid = UnitGUID("player")
    if not guid or (issecretvalue and issecretvalue(guid)) then return nil end
    return guid:match("^Player%-(%d+)%-")
end

-- Only characters of the current faction and server count in lists of own characters (gold, items):
-- nothing can be traded with the others. info = saved entry with faction and server; entries from
-- before these were saved fall back to the gold list, unknown ones stay out until their next login.
function ns.SameSide(key, info)
    if key == ns.charKey then return true end
    if not (info and info.faction and info.server) then info = ns.root and ns.root.gold and ns.root.gold[key] end
    return info ~= nil and info.faction ~= nil and info.faction == UnitFactionGroup("player")
        and info.server ~= nil and info.server == ns.ServerID()
end

-- Class reagents and ammo ------------------------------------------------------------------------
-- Used by the reagent counter at the player frame (UnitFrames) and the vendor restock (Bags).

-- Per class: item ID (Classic) + icon + warn threshold; "ammo" = equipped ammo (always shown).
-- buy = default restock amount at vendors (Bags/AutoBuy.lua); missing = not sold by vendors.
-- spells = rank 1 spells that use the reagent; it is only shown once you know one of them.
ns.CLASS_REAGENTS = {
    HUNTER = { { ammo = true } },
    WARLOCK = { { item = 6265, icon = "Shard", warn = 3,              -- Soul Shard
                  spells = { 697, 6201, 693, 698, 6353, 17877 } } },  -- Voidwalker, Healthstone, Soulstone, Ritual, Soul Fire, Shadowburn
    MAGE = { { item = 17020, icon = "Powder", warn = 5, buy = 20, spells = { 23028 } },  -- Arcane Powder: Arcane Brilliance
             { item = 17031, icon = "Rune", warn = 2, buy = 5,                           -- Rune of Teleportation
               spells = { 3561, 3562, 3565, 3567, 3563, 3566 } },
             { item = 17032, icon = "Rune", warn = 2, buy = 5,                           -- Rune of Portals
               spells = { 10059, 11416, 11419, 11417, 11418, 11420 } } },
    PRIEST = { { item = 17029, icon = "Candle", warn = 5, buy = 20, spells = { 21562, 27681, 27683 } }, -- Sacred Candle
               { item = 17028, icon = "Candle", warn = 5, buy = 20, spells = { 21562 } } },            -- Holy Candle
    DRUID = { { item = 17026, icon = "Berries", warn = 5, buy = 20, spells = { 21849 } } }, -- Wild Thornroot: Gift of the Wild
    PALADIN = { { item = 21177, icon = "Symbol", warn = 5, buy = 40,                     -- Symbol of Kings: greater blessings
                  spells = { 25782, 25894, 25898, 25895, 25890, 25899 } },
                { item = 17033, icon = "Symbol", warn = 2, buy = 5, spells = { 19752 } } }, -- Symbol of Divinity: Divine Intervention
    SHAMAN = { { item = 17030, icon = "Ankh", warn = 2, buy = 5, spells = { 20608 } } },  -- Ankh: Reincarnation
    ROGUE = { { item = 5140, icon = "Powder", warn = 5, buy = 10, spells = { 1856 } },    -- Flash Powder: Vanish
              { item = 5530, icon = "Powder", warn = 5, spells = { 2094 } } },          -- Blinding Powder: Blind
}

-- The ranged weapon decides the ammo type: bow/crossbow -> arrows (subclass 2), gun -> bullets (3).
-- If the ammo slot is empty or holds the wrong type, count matching ammo in the bags and equip
-- the best one (out of combat).
local ARROWS, BULLETS = 2, 3
local AMMO_FOR_WEAPON = {
    [Enum.ItemWeaponSubclass.Bows] = ARROWS, [Enum.ItemWeaponSubclass.Crossbow] = ARROWS,
    [Enum.ItemWeaponSubclass.Guns] = BULLETS,
}
local RANGED_SLOT = INVSLOT_RANGED or 18

-- Ammo subclass for the equipped weapon (nil = no ranged weapon that uses ammo)
function ns.WantedAmmoClass()
    local weapon = GetInventoryItemID("player", RANGED_SLOT)
    if not weapon then return end
    local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(weapon)
    if classID ~= Enum.ItemClass.Weapon then return end
    return AMMO_FOR_WEAPON[subClassID]
end

-- Quests -------------------------------------------------------------------------------------------
-- Shared by the quest tracker (Quests) and the map's quest log (Map).


function ns.QuestColor(questID)
    local difficulty = C_PlayerInfo.GetContentDifficultyQuestForPlayer and C_PlayerInfo.GetContentDifficultyQuestForPlayer(questID)
    local color = difficulty and GetDifficultyColor and GetDifficultyColor(difficulty)
    return color or { r = 1, g = 0.82, b = 0 }
end

-- Forever marks elite quests only through IsEliteQuest (Blizzard's log shows "[22+]"); the quest tag
-- doesn't carry it
function ns.IsEliteQuest(questID)
    return C_QuestLog.IsEliteQuest and C_QuestLog.IsEliteQuest(questID) or false
end

-- "[22+]" in the quest's difficulty color - same in quest log and tracker
function ns.QuestLevelText(info, color)
    color = color or ns.QuestColor(info.questID)
    return ("|cff%02x%02x%02x[%s%s]|r "):format(math.floor(color.r * 255), math.floor(color.g * 255),
        math.floor(color.b * 255), info.difficultyLevel or info.level or 0, ns.IsEliteQuest(info.questID) and "+" or "")
end

function ns.IsGroupQuest(info)
    if (info.suggestedGroup or 0) > 1 then return true end
    if ns.IsEliteQuest(info.questID) then return true end
    local tag = C_QuestLog.GetQuestTagInfo(info.questID)
    if not tag then return false end
    if tag.isElite then return true end
    local T = Enum.QuestTag
    return T ~= nil and (tag.tagID == T.Group or tag.tagID == T.Dungeon or tag.tagID == T.Raid or tag.tagID == T.Heroic)
end

-- Gold -----------------------------------------------------------------------------------------------
-- The bags show gold like the info bar (Minimap module: ns.GoldDisplay, tooltip with all characters).
-- Without that module a plain coin line with the same Update() call.
function ns.SimpleGoldDisplay(parent)
    local cell = CreateFrame("Frame", nil, parent)
    cell.text = ns.CreateText(cell, 12, "LEFT", "OUTLINE")
    cell.text:SetPoint("LEFT")
    function cell:Update()
        self.text:SetText(GetCoinTextureString(GetMoney()))
        self:SetSize(self.text:GetUnboundedStringWidth(), 16)
    end
    cell:Update()
    return cell
end

-- Weapon skills (Forever) ------------------------------------------------------------------------------
-- Shared by the weapon masters (Map) and the BiS rank (Upgrades).

-- weapon subclass -> skill line (C_SkillInfo), to see what is already learned
ns.WEAPON_SKILL_OF_SUBCLASS = {
    [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54, [5] = 160, [6] = 229, [7] = 43, [8] = 55,
    [10] = 136, [13] = 473, [15] = 173, [16] = 176, [18] = 226,
}

function ns.WeaponSkillKnown(subclass)
    local skillID = ns.WEAPON_SKILL_OF_SUBCLASS[subclass]
    if not skillID then return false end
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local info = C_SkillInfo.GetSkillLineInfo(i)
        if info and not info.isHeader and info.skillID == skillID then return true end
    end
    return false
end

-- Weapon skill learned? nil when the subclass has no skill line here (wand 19): the caller decides
-- by the class (Upgrades/BisRank.lua)
function ns.KnowsWeaponSkill(subclass)
    if not ns.WEAPON_SKILL_OF_SUBCLASS[subclass] then return nil end
    return ns.WeaponSkillKnown(subclass)
end

-- The weapon skills learned, as one string of skill line IDs (same set, same string). The BiS rank
-- compares it to tell a new skill from a skill point (Upgrades/BisRank.lua).
function ns.KnownWeaponSkills()
    local weapon = {}
    for _, skillID in pairs(ns.WEAPON_SKILL_OF_SUBCLASS) do weapon[skillID] = true end
    local known = {}
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local info = C_SkillInfo.GetSkillLineInfo(i)
        if info and not info.isHeader and weapon[info.skillID] then known[#known + 1] = info.skillID end
    end
    table.sort(known)
    return table.concat(known, ",")
end

-- Key bindings (Bindings.xml) ---------------------------------------------------------------------------
-- Names for all of mUI's bindings in one place: the binding list is the base's, so the names must be
-- there even when a module is off (its button is missing then, the key does nothing).
local L = ns.L
BINDING_HEADER_MEREDANUI = "MeredanUI" -- unused since the bindings have their own category
BINDING_NAME_MEREDANUI_RPMODE = L["Toggle RP mode"] -- Chat/RPMode.lua
BINDING_NAME_MEREDANUI_WHISPER_NEXT = L["Next whisper"] -- Chat/Whispers.lua
BINDING_NAME_MEREDANUI_WHISPER_PREV = L["Previous whisper"] -- Chat/Whispers.lua
_G["BINDING_NAME_CLICK MeredanUIQuestItem1:LeftButton"] = L["Use quest item"] -- Quests/Tracker.lua
_G["BINDING_NAME_CLICK MeredanUIFishingKey:LeftButton"] = L["Fishing: cast / reel in"] -- Loot/Fishing.lua
_G["BINDING_NAME_CLICK MeredanUIBuffButton:LeftButton"] = L["Buff nearby player"] -- UnitFrames/BuffHelper.lua
_G["BINDING_NAME_CLICK MeredanUIQueueStep:LeftButton"] = L["Craft next queue step"] -- NPC/Professions.lua

-- Talent tree and role (Forever: three classic trees) ---------------------------------------------
-- Used by the upgrade rating (Upgrades module) and the trainer advice (Spellbook/NPC modules).

-- Default tree while no points are spent (typical leveling spec)
local DEFAULT_TREE = { WARRIOR = 1, ROGUE = 2, PRIEST = 3, DRUID = 2, SHAMAN = 2, PALADIN = 3 }
-- Role per tree; classes not listed are damage in every tree. Feral druids: bear = tank, cat = damage.
local TREE_ROLE = {
    WARRIOR = { "dps", "dps", "tank" },
    PALADIN = { "heal", "tank", "dps" },
    PRIEST = { "heal", "heal", "dps" },
    SHAMAN = { "dps", "dps", "heal" },
    DRUID = { "dps", "dps", "heal" },
}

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
function ns.ActiveTalentTree(class)
    local ok, points = pcall(TreePoints)
    local best, bestPoints = nil, 0
    for tab = 1, 3 do
        local n = ok and points and points[tab]
        if type(n) == "number" and n > bestPoints then best, bestPoints = tab, n end
    end
    return best or DEFAULT_TREE[class] or 1, ok and points ~= nil
end

-- Druid: whether the last shapeshift was bear (rage) or cat (energy); caster and travel forms keep
-- the last choice, so a bear tank stays a tank between pulls
function ns.DruidBear() return ns.char and ns.char.druidBear or false end

-- "tank", "heal" or "dps", cached until talents or the druid form change
local role
function ns.TalentRole()
    if role then return role end
    local _, class = UnitClass("player")
    local tree, read = ns.ActiveTalentTree(class)
    local result = TREE_ROLE[class] and TREE_ROLE[class][tree] or "dps"
    if class == "DRUID" and tree == 2 and ns.DruidBear() then result = "tank" end
    if read then role = result end
    return result
end

-- Spec key per tree, as used by the per-spec trainer advice (Data/TrainerData.lua "ps")
local TREE_SPEC = {
    WARRIOR = { "arms", "fury", "prot" }, PALADIN = { "holy", "prot", "ret" }, HUNTER = { "bm", "mm", "surv" },
    ROGUE = { "assa", "combat", "sub" }, PRIEST = { "disc", "holy", "shadow" }, SHAMAN = { "ele", "enh", "resto" },
    MAGE = { "arcane", "fire", "frost" }, WARLOCK = { "aff", "demo", "destro" }, DRUID = { "balance", "cat", "resto" },
}
-- e.g. "fire", "bear"; cached like the role
local spec
function ns.TalentSpec()
    if spec then return spec end
    local _, class = UnitClass("player")
    local tree, read = ns.ActiveTalentTree(class)
    local result = TREE_SPEC[class] and TREE_SPEC[class][tree]
    if class == "DRUID" and tree == 2 and ns.DruidBear() then result = "bear" end
    if read then spec = result end
    return result
end

-- The class's specs for "recommended for" lists: key, name, icon (talent tree icon) and role, in tree
-- order; the feral tree as two entries, bear and cat (Bear/Cat Form icons). nil until the talent data
-- has loaded.
local BEAR_FORM, CAT_FORM = 5487, 768
local specList
local function BuildSpecList()
    local _, class = UnitClass("player")
    local keys = TREE_SPEC[class]
    if not (keys and C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits) then return end
    local configID = C_ClassTalents.GetActiveConfigID()
    local config = configID and C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return end
    local groups = C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}
    if #groups < 3 then return end
    table.sort(groups, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
    local list = {}
    for i = 1, 3 do
        local group = groups[i]
        if class == "DRUID" and i == 2 then
            for _, form in ipairs({ { "bear", BEAR_FORM, "tank" }, { "cat", CAT_FORM, "dps" } }) do
                list[#list + 1] = { key = form[1], role = form[3], name = C_Spell.GetSpellName(form[2]) or group.displayName,
                    icon = C_Spell.GetSpellTexture(form[2]) or group.icon }
            end
        else
            list[#list + 1] = { key = keys[i], role = TREE_ROLE[class] and TREE_ROLE[class][i] or "dps",
                name = group.displayName, icon = group.icon }
        end
    end
    return list
end
function ns.SpecList()
    if specList then return specList end
    local ok, list = pcall(BuildSpecList)
    if ok and list then specList = list end
    return specList
end

local formListeners = {}
-- fn() runs when a druid switches between bear and cat
function ns.OnDruidFormChanged(fn) formListeners[#formListeners + 1] = fn end

local function CheckDruidForm()
    if not ns.char then return end
    local power = UnitPowerType("player")
    if not ns.Readable(power) then return end
    local rage = Enum.PowerType and Enum.PowerType.Rage or 1
    local energy = Enum.PowerType and Enum.PowerType.Energy or 3
    if power ~= rage and power ~= energy then return end
    local bear = power == rage
    if (ns.char.druidBear or false) ~= bear then
        ns.char.druidBear = bear
        role, spec = nil, nil
        for _, fn in ipairs(formListeners) do fn() end
    end
end

ns:On("PLAYER_LOGIN", "Shared.lua:371", function()
    role, spec = nil, nil
    if not ns.IS_FOREVER then return end
    if select(2, UnitClass("player")) == "DRUID" then
        ns:On("UPDATE_SHAPESHIFT_FORM", "Shared.lua:375", CheckDruidForm)
        CheckDruidForm()
    end
    for _, event in ipairs({ "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED" }) do
        pcall(ns.On, ns, event, "Shared.lua:379", function() role, spec = nil, nil end)
    end
end)

-- Unit frame setting with a per-frame value: <name><Key> (e.g. healthTextTarget) wins, nil = the
-- general <name> (Settings > Unit frames > General). Key: "Player", "Target"; nil = general only.
local UNIT_KEYS = { player = "Player", target = "Target" }
function ns.UnitSetting(name, key)
    key = UNIT_KEYS[key] or key
    local value = key and ns.db[name .. key]
    if value ~= nil then return value end
    return ns.db[name]
end

-- Group frame settings per group size ("5", "10", "25", "40"; Settings > Group & raid). Reads the
-- profile's set, falls back to the defaults; a change re-applies the group frames (out of combat).
function ns.GroupLayoutSet(key)
    local all = ns.db and ns.db.groupLayout
    local set = all and all[key]
    if not set and all then
        set = CopyTable(ns.DEFAULTS.groupLayout[key] or ns.DEFAULTS.groupLayout["5"])
        all[key] = set
    end
    return set or ns.DEFAULTS.groupLayout[key] or ns.DEFAULTS.groupLayout["5"]
end
-- Defaults that follow the layout, so untouched settings look as before the group settings page:
-- healer layout = missing health instead of the name, HoTs, 1 px debuff edges, 2 debuffs (raid 1);
-- other layouts = name only, no HoTs, thick dispel edges, 1 debuff. Names follow General.
local GENERAL_NAME = { first = "first", last = "last", full = "full", firstInitial = "initials", initialLast = "initialLast" }
function ns.GroupLayoutDefault(field, key)
    local healer = ns.LayoutFlag and ns.LayoutFlag("healerGroups")
    if field == "healthText" then return healer and "missing" or "off" end
    if field == "hotsOn" then return healer and true or false end
    if field == "debuffThick" then return not healer end
    if field == "debuffCount" then return healer and ((key == "25" or key == "40") and 1 or 2) or 1 end
    if field == "nameFormat" then return GENERAL_NAME[ns.db and ns.db.nameFormat or "first"] or "first" end
end
function ns.GroupSetting(key, field)
    local value = ns.GroupLayoutSet(key)[field]
    if value == nil then
        local defaults = ns.DEFAULTS.groupLayout[key] or ns.DEFAULTS.groupLayout["5"]
        value = defaults[field]
    end
    if value == nil then value = ns.GroupLayoutDefault(field, key) end
    return value
end
function ns.SetGroupSetting(key, field, value)
    ns.GroupLayoutSet(key)[field] = value
    if ns.ApplyGroupSettings then ns.ApplyGroupSettings() end
end
