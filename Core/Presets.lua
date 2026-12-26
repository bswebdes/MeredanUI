-- "Classic" and "Comfort" styles: only initial values the setup wizard applies once. Every feature
-- stays freely toggleable afterwards - never tie a feature to the style.
-- Dotted keys ("xpBar.mode") address one level deeper.
local _, ns = ...
local L = ns.L

-- Three tiers (Benny 06.12.2026, replaces Classic/Comfort): one per setting, it decides where the
-- setting shows in the settings window (Essentials / Comfort / Complete view) and whether the setup
-- turns it on. Optional settings never start on; the setup offers them in its own step (EXTRAS).
ns.TIERS = {
    { id = "essentials", name = L["Essentials"], desc = L["Close to the vanilla feeling. Just what you need."] },
    { id = "comfort", name = L["Comfort"], desc = L["Helpful extras most players want."] },
    { id = "complete", name = L["Complete"], desc = L["Everything mUI has, also niche helpers and fine-tuning."] },
}
ns.STYLES = ns.TIERS -- the setup's step still calls them styles

-- Shared by both styles
local COMMON = {
    fontSize = "medium", fontEverywhere = true, nameFormat = "first",
    frameSize = "medium", bossSize = "medium",
    groupFrames = true, groupSolo = false, autoInvite = false,
    nameplates = true, plateClassification = true,
    auraBuffSize = "small", auraDebuffSize = "medium",
    tooltipAnchor = "corner", tooltipHideInCombat = false, tooltipIDs = false, tooltipTarget = true,
    ["actionBars.bar1"] = "always", ["actionBars.bar2"] = "always", ["actionBars.bar3"] = "always",
    ["actionBars.bar4"] = "always", ["actionBars.bar5"] = "always", ["actionBars.petbar"] = "always",
    ["actionBars.stancebar"] = "always",
    addonBar = "mouseover",
    ["xpBar.mode"] = "always", ["xpBar.petMode"] = "always", ["xpBar.repMode"] = "always", ["xpBar.honorMode"] = "always",
    chatFontSize = "medium", chatShortChannels = true, chatTimestamps = false, chatMentionSound = false,
    chatArrowKeys = true, chatHoverTips = true, chatScrollKeys = true,
    emoteBar = "hidden",
    toasts = true, durabilityWarning = true, hideTalkingHead = false,
    bags = true, protectTools = true, lootWindow = true, lootRolls = true, autoBuy = false, fishingBag = true,
    damageMeterFade = true, damageMeterSecond = false,
}

local STYLE_VALUES = {
    classic = {
        theme = "green", afkScreen = false, auraTime = "below",
        castbar = "simple", executeLine = false, ammoCounter = false, swingTimer = false, petHelper = false, buffHelper = false, aspectIndicator = false, attackWithAbilities = false, autoSpellRanks = false, autoPlaceSpells = false,
        threatBar = "hidden",
        readyCheckReminder = false,
        tooltipAuraSource = false, tooltipItemLevel = false, characterItemLevels = false, characterEnchants = false, upgrades = "off", emptySlots = false, mapReveal = false, mapZoneLevels = false, mapFadeMoving = false,
        barVariant = "stacked", spellRanks = false, microMenu = "always", mouseoverHeal = false,
        minimapExtras = "always", ["xpBar.quests"] = "none", flightTimer = false, ["infoBar.mode"] = "hidden",
        chatEmoji = false, chatReputation = false, chatBubbles = false, lfgHighlight = false, chatRoleWords = false, chatInviteLinks = false, chatSpamFilter = false, chatLevels = false,
        trainerReminder = false, trainerAdvice = false, professionReminder = false, weaponSkillReminder = false, professionCraftInfo = false, professionQueue = false, toastsGroupLoot = false, combatAlert = false,
        hideErrors = false,
        bagsAutoJunk = false, bagsDeleteJunk = false, bagsBoE = false, fastLoot = false, autoRoll = false,
        damageMeter = false,
        questAutoAccept = false, questAutoTurnIn = false, questBestReward = false,
        autoSummon = false, autoResurrect = false, declineDuels = false, skipCinematics = false, buffReminder = false, altItemCount = false, tooltipCompareSwap = false, tooltipStatGains = false, ahTooltipPrice = false, sparkle = false, classQuestReminder = false,
    },
    comfort = {
        theme = "class", afkScreen = true, auraTime = "inside",
        castbar = "full", executeLine = true, ammoCounter = true, swingTimer = true, petHelper = true, buffHelper = true, aspectIndicator = true, attackWithAbilities = true, autoSpellRanks = true, autoPlaceSpells = true,
        threatBar = "group",
        readyCheckReminder = true,
        tooltipAuraSource = true, tooltipItemLevel = true, characterItemLevels = true, characterEnchants = true, upgrades = "damage", emptySlots = true, mapReveal = true, mapZoneLevels = true, mapFadeMoving = true,
        barVariant = "center", spellRanks = true, microMenu = "mouseover", mouseoverHeal = true,
        minimapExtras = "mouseover", ["xpBar.quests"] = "all", flightTimer = true, ["infoBar.mode"] = "always",
        chatEmoji = true, chatReputation = true, chatBubbles = true, lfgHighlight = true, chatRoleWords = true, chatInviteLinks = true, chatSpamFilter = true, chatLevels = true,
        trainerReminder = true, trainerAdvice = true, professionReminder = true, weaponSkillReminder = true, professionCraftInfo = true, professionQueue = true, toastsGroupLoot = true, combatAlert = true,
        hideErrors = true,
        bagsAutoJunk = true, bagsDeleteJunk = true, bagsBoE = true, fastLoot = true, autoRoll = true,
        damageMeter = true,
        questAutoAccept = false, questAutoTurnIn = false, questBestReward = true, -- auto quests: opt-in only
        autoSummon = true, autoResurrect = true, declineDuels = true, skipCinematics = true, buffReminder = true, altItemCount = true, tooltipCompareSwap = true, tooltipStatGains = true, ahTooltipPrice = true, sparkle = true, classQuestReminder = true,
    },
}

local function Set(db, path, value)
    local parent, key = path:match("^(%w+)%.(%w+)$")
    if parent then
        db[parent] = type(db[parent]) == "table" and db[parent] or {}
        db[parent][key] = value
    else
        db[path] = value
    end
end

-- Tier of each setting the tiers switch on (the rest is the same in every tier, COMMON). OFF = value
-- below its tier (the old Classic value), ON = value from its tier up (the old Comfort value).
local OFF, ON = STYLE_VALUES.classic, STYLE_VALUES.comfort
local TIER_OF = {
    theme = "essentials", barVariant = "essentials", chatBubbles = "essentials",
    mouseoverHeal = "complete", chatEmoji = "complete", chatRoleWords = "complete", professionQueue = "complete",
    questAutoAccept = "complete", questAutoTurnIn = "complete", tooltipStatGains = "complete",
}
-- never on by themselves, in no tier (offered in the setup's extras step)
local OPTIONAL = {
    afkScreen = true, mapReveal = true, mouseoverHeal = true, chatEmoji = true, professionQueue = true,
    questAutoAccept = true, questAutoTurnIn = true, autoRoll = true, tooltipCompareSwap = true,
    whisperManager = true,
}
-- looks that keep the vanilla style in Essentials although the setting shows there
local ESSENTIALS_LOOK = { theme = "green", barVariant = "stacked" }
local RANK = { essentials = 1, comfort = 2, complete = 3 }

local function TierValue(tier, path)
    if ON[path] == nil then return COMMON[path] end
    if OPTIONAL[path] then return OFF[path] end
    if tier == "essentials" and ESSENTIALS_LOOK[path] ~= nil then return ESSENTIALS_LOOK[path] end
    return (RANK[TIER_OF[path] or "comfort"] <= (RANK[tier] or 2)) and ON[path] or OFF[path]
end

-- The profile's tier from the setup ("classic"/"comfort" before 0.9)
function ns.ProfileTier()
    local style = ns.db and ns.db.style
    if style == "classic" then return "essentials" end
    return RANK[style] and style or "comfort"
end

-- Write a tier's initial values into the active profile (fully applied after reload).
function ns.ApplyStylePreset(tier)
    if tier == "classic" then tier = "essentials" end
    if not RANK[tier] then return end
    for path, value in pairs(COMMON) do Set(ns.db, path, value) end
    for path in pairs(ON) do Set(ns.db, path, TierValue(tier, path)) end
    ns.db.style = tier
end

-- Value a tier uses for a setting (e.g. for wizard preselection)
function ns.StyleDefault(tier, path)
    if tier == "classic" then tier = "essentials" end
    return TierValue(RANK[tier] and tier or "comfort", path)
end

-- Optional extras: the setup's own step, all off at first (value = what ticking it sets)
ns.SETUP_EXTRAS = {
    { key = "afkScreen", label = L["Cinema screen while AFK"] },
    { key = "barPortrait", label = L["3D portrait in the health bar"] },
    { key = "mouseoverHeal", label = L["Mouseover casting"] },
    { key = "autoInvite", label = L["Accept invites from friends and guild"] },
    { key = "questAutoAccept", label = L["Accept quests automatically"] },
    { key = "questAutoTurnIn", label = L["Hand in quests automatically"] },
    { key = "autoRoll", label = L["Roll automatically"] },
    { key = "mapReveal", label = L["Reveal the whole world map"] },
    { key = "chatSecond", label = L["Second chat window for Trade"] },
    { key = "chatBackground", label = L["Chat background"], value = 40 },
    { key = "chatTimestamps", label = L["Timestamps (12:04)"] },
    { key = "chatEmoji", label = L["Emojis as pictures"] },
    { key = "chatMentionSound", label = L["Sound when someone mentions you"] },
    { key = "fishingDoubleClick", label = L["Double-click to cast Fishing"], forever = true },
    { key = "professionQueue", label = L["Crafting queue"], forever = true },
    { key = "hardcoreMode", label = L["Hardcore mode (just for fun)"], softcore = true },
}
function ns.SetupExtras()
    local list = {}
    local hardcore = C_GameRules and C_GameRules.IsHardcoreActive and C_GameRules.IsHardcoreActive()
    for _, extra in ipairs(ns.SETUP_EXTRAS) do
        if not (extra.forever and not ns.IS_FOREVER) and not (extra.softcore and hardcore) then list[#list + 1] = extra end
    end
    return list
end
-- the extras' state in this profile (preselects the step when the setup runs again)
function ns.ExtraOn(extra)
    local value = ns.db[extra.key]
    if extra.value then return value == extra.value or (type(value) == "number" and value > 0) end
    return value == true
end
