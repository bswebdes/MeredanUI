-- BiS rank (Forever): where an item stands among the items this character can get now for the same
-- slot group. The tooltip shows it as "87 % of best" and "#5 Off Hand".
--
-- Pool of a group: the rows of ns.FOREVER_ITEMS (ForeverItems.lua, format in its header) under the
-- group's slot codes that pass all of these:
--   - required level up to the player's (unknown counts as the max level);
--   - faction and class allowed;
--   - proficiency: weapon skill learned (wands by the class table), armor type of the class with its
--     proficiency spell, relic type of the class; shields and off-hand weapons per group;
--   - one open source: drop, craft, no known source, vendor without a reputation gate, reputation
--     reached, a quest still open for this character, or the item is already owned.
-- Items that only drop in raids are not in ns.FOREVER_ITEMS; ns.BisRaidOnly tells the tooltip.
-- Scores use the active weight source, as the upgrade arrows do. An item with random suffixes counts
-- with its best suffix for these weights. With FLBiS as the source a group has no rank until FLBiS
-- has scored every item of its pool.
--
-- A slot code's rows are read the first time a group with that code is ranked, and they stay. Rows
-- this character can never use (other faction or class, armor type of another class) are dropped
-- then. Scores are cached per group until ns.BisRankReset: gear, level, talents and weights
-- (ns.ForeverReset), turned-in quests, reputation and skill changes.
local _, ns = ...
if not ns.IS_FOREVER then return end

local floor = math.floor

local GROUP_OF = {
    INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back",
    INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands",
    INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger",
    INVTYPE_TRINKET = "trinket", INVTYPE_2HWEAPON = "twohand", INVTYPE_WEAPONMAINHAND = "mainhand",
    INVTYPE_WEAPON = "mainhand", INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_SHIELD = "offhand",
    INVTYPE_HOLDABLE = "offhand", INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged",
    INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "relic",
}

ns.BIS_GROUP_LABEL = {
    head = INVTYPE_HEAD, neck = INVTYPE_NECK, shoulder = INVTYPE_SHOULDER, back = INVTYPE_CLOAK,
    chest = INVTYPE_CHEST, wrist = INVTYPE_WRIST, hands = INVTYPE_HAND, waist = INVTYPE_WAIST,
    legs = INVTYPE_LEGS, feet = INVTYPE_FEET, finger = INVTYPE_FINGER, trinket = INVTYPE_TRINKET,
    twohand = INVTYPE_2HWEAPON, mainhand = INVTYPE_WEAPONMAINHAND, offhand = INVTYPE_WEAPONOFFHAND,
    ranged = INVTYPE_RANGED, relic = INVTYPE_RELIC,
}

-- Every slot code a group can hold. Off hand: "ohw" and "1h" only while the character can dual
-- wield, "shield" only with the class and the shield spell (OffHandCode)
local GROUP_CODES = {
    head = { "head" }, neck = { "neck" }, shoulder = { "shoulder" }, back = { "back" }, chest = { "chest" },
    wrist = { "wrist" }, hands = { "hands" }, waist = { "waist" }, legs = { "legs" }, feet = { "feet" },
    finger = { "finger" }, trinket = { "trinket" }, twohand = { "2h" }, mainhand = { "1h", "mh" },
    offhand = { "ohw", "held", "shield", "1h" }, ranged = { "ranged" }, relic = { "relic" },
}
-- Slot codes checked by weapon skill (there "sub" 0 is a one-hand axe) and by armor type
local WEAPON_CODES = { ["2h"] = true, mh = true, ["1h"] = true, ohw = true, ranged = true }
local ARMOR_CODES = { head = true, shoulder = true, back = true, chest = true, wrist = true, hands = true,
    waist = true, legs = true, feet = true }
local SLOT_KIND = { offhand = "off", ranged = "ranged", mainhand = "main", twohand = "main" }

local ARMOR_SPELL = { [1] = 9078, [2] = 9077, [3] = 8737, [4] = 750 } -- cloth, leather, mail, plate
local SHIELD = 6
local SHIELD_SPELL = 9116
local RACE_BIT = { [1] = 1, [2] = 2, [3] = 4, [4] = 8, [5] = 16, [6] = 32, [7] = 64, [8] = 128, [9] = 256,
    [95] = 2 ^ 32, [96] = 2 ^ 33 }
local DROP, QUEST, VENDOR, CRAFT, REP = 1, 2, 4, 8, 16
local TIE = 0.001 -- a pool item counts as better only above score + TIE

-- Parsed row: one flat array, empty fields nil, then the stats as key, value pairs up to the first nil
local ID, REQ, SUB, FLAGS, REP_FACTION, REP_LEVEL, QUESTS, SUFFIX, RPP, DPS = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
local FIRST_STAT = 11

-- Race masks reach 2^33, past what the bit library handles in Lua 5.1: test bits by division
local function HasBit(mask, b) return floor(mask / b) % 2 == 1 end

local function MySide()
    local faction = UnitFactionGroup("player")
    return faction == "Alliance" and 1 or faction == "Horde" and 2 or 0
end

local function ClassBit() return 2 ^ ((select(3, UnitClass("player")) or 1) - 1) end

function ns.BisGroupOf(equipLoc, hand)
    if equipLoc == "INVTYPE_WEAPON" and hand == "off" then return "offhand" end
    return GROUP_OF[equipLoc]
end

-- Reading -----------------------------------------------------------------------------------------

local fields = {}
local function Split(line)
    local n = 0
    for value in (line .. ","):gmatch("([^,]*),") do
        n = n + 1
        fields[n] = value
    end
    for i = n + 1, 13 do fields[i] = "" end
    return fields
end

local function Num(text) return text ~= "" and tonumber(text) or nil end

local function ParseStats(text)
    local stats = {}
    for key, value in text:gmatch("([^/=]+)=([^/]+)") do stats[key] = tonumber(value) end
    return stats
end

-- Rows the character can never use: other faction, other class, armor, shield or relic type the
-- class cannot wear. Weapons stay, their skill can still be learned.
local function Keep(code, sub, side, classMask, mySide, classBit)
    if side and side ~= mySide then return false end
    if classMask and not HasBit(classMask, classBit) then return false end
    if code == "relic" or code == "shield" or (ARMOR_CODES[code] and ARMOR_SPELL[sub]) then
        return ns.ClassCanUseArmor(sub)
    end
    return true
end

-- The stats sit in the row's own array, so a row is one table instead of two
local rowsOf = {}
local pairList = {}
local function Rows(code)
    local rows = rowsOf[code]
    if rows then return rows end
    rows = {}
    local text = ns.FOREVER_ITEMS and ns.FOREVER_ITEMS[code]
    local mySide, classBit = MySide(), ClassBit()
    for line in (text or ""):gmatch("[^;]+") do
        local f = Split(line)
        local id, sub = tonumber(f[1]), tonumber(f[3]) or 0
        if id and Keep(code, sub, Num(f[8]), Num(f[9]), mySide, classBit) then
            local n = 0
            for key, value in f[4]:gmatch("([^/=]+)=([^/]+)") do
                pairList[n + 1], pairList[n + 2] = key, tonumber(value) or 0
                n = n + 2
            end
            local suffix = Num(f[6])
            rows[#rows + 1] = { id, Num(f[2]), sub, Num(f[10]), Num(f[11]), Num(f[12]),
                f[13] ~= "" and f[13] or nil, suffix, suffix and Num(f[7]), Num(f[5]), unpack(pairList, 1, n) }
        end
    end
    rowsOf[code] = rows
    return rows
end

-- qid -> { level, side, raceMask, classMask }; read again when ns.FOREVER_QUESTS is another string
local questText, questInfo
local function QuestInfo()
    local text = ns.FOREVER_QUESTS or ""
    if text ~= questText then
        questInfo = {}
        for row in text:gmatch("[^;]+") do
            local id, level, side, race, class = row:match("^(%d+),(%d*),(%d*),(%d*),(%d*)$")
            if id then
                questInfo[tonumber(id)] = { tonumber(level) or 0, tonumber(side) or 0, tonumber(race) or 0,
                    tonumber(class) or 0 }
            end
        end
        questText = text
    end
    return questInfo
end

local suffixStats = {}
local function SuffixStats(id)
    local stats = suffixStats[id]
    if not stats then
        stats = ParseStats(ns.FOREVER_SUFFIXES and ns.FOREVER_SUFFIXES[id] or "")
        suffixStats[id] = stats
    end
    return stats
end

-- Pool rules --------------------------------------------------------------------------------------

-- What the rules read about the character, once per pool
local function Context()
    return {
        level = UnitLevel("player") or 1,
        maxLevel = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion() or 60,
        side = MySide(),
        raceBit = RACE_BIT[select(3, UnitRace("player"))], -- nil: unknown race, the side decides
        classBit = ClassBit(),
        known = {}, -- weapon subclass or armor spell -> usable, so skill lines are read once per pool
    }
end

local function OffHandCode(code)
    if code == "ohw" or code == "1h" then return CanDualWield and CanDualWield() end
    if code == "shield" then return ns.ClassCanUseArmor(SHIELD) and IsPlayerSpell(SHIELD_SPELL) end
    return true
end

-- The class check of armor and relics ran when the row was read (Keep)
local function Proficient(code, sub, known)
    if WEAPON_CODES[code] then
        if known[sub] == nil then
            local skill = ns.KnowsWeaponSkill(sub)
            if skill == nil then skill = ns.ClassCanUseWeapon(sub) end
            known[sub] = skill and true or false
        end
        return known[sub]
    end
    local spell = ARMOR_CODES[code] and ARMOR_SPELL[sub]
    if not spell then return true end
    if known[spell] == nil then known[spell] = IsPlayerSpell(spell) and true or false end
    return known[spell]
end

local function Standing(factionID)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionID)
        if data then return data.reaction end
    end
    if GetFactionInfoByID then return (select(3, GetFactionInfoByID(factionID))) end
end

-- A quest still open for this character: not done, quest level up to the player's + 3, side, race
-- and class allowed. A quest missing from ns.FOREVER_QUESTS counts as open until done.
local function QuestOpen(list, ctx)
    if not list then return false end
    local info = QuestInfo()
    for qid in list:gmatch("%d+") do
        qid = tonumber(qid)
        if not C_QuestLog.IsQuestFlaggedCompleted(qid) then
            local q = info[qid]
            if not q then return true end
            local level, side, race, class = q[1], q[2], q[3], q[4]
            if level <= ctx.level + 3 and (side == 0 or side == ctx.side)
                and (race == 0 or not ctx.raceBit or HasBit(race, ctx.raceBit))
                and (class == 0 or HasBit(class, ctx.classBit)) then
                return true
            end
        end
    end
    return false
end

local function Owned(id)
    local count = (C_Item.GetItemCount or GetItemCount)(id, true)
    return (count or 0) > 0
end

-- The vendor listed with a reputation reward is the faction's quartermaster: it does not open the item
local function SourceOpen(row, ctx)
    local flags = row[FLAGS] or 0
    if flags == 0 or HasBit(flags, DROP) or HasBit(flags, CRAFT) then return true end
    local rep = HasBit(flags, REP)
    if HasBit(flags, VENDOR) and not rep then return true end
    if rep and row[REP_FACTION] then
        local standing = Standing(row[REP_FACTION])
        if standing and standing >= (row[REP_LEVEL] or 0) then return true end
    end
    if HasBit(flags, QUEST) and QuestOpen(row[QUESTS], ctx) then return true end
    return Owned(row[ID])
end

local function InPool(code, row, ctx)
    return (row[REQ] or ctx.maxLevel) <= ctx.level and Proficient(code, row[SUB], ctx.known)
        and SourceOpen(row, ctx)
end

-- Scores ------------------------------------------------------------------------------------------

local function Weights()
    local tree, bear = ns.ForeverActiveTree()
    return ns.ActiveWeights((select(2, UnitClass("player"))), tree, bear)
end

-- A row's base stats in a reused table (ForeverScoreStats only reads it)
local rowStats = {}
local function RowStats(row)
    wipe(rowStats)
    local i = FIRST_STAT
    while row[i] do
        rowStats[row[i]] = row[i + 1]
        i = i + 2
    end
    rowStats.dps = row[DPS]
    return rowStats
end

-- Most score a suffix of the set adds at these random property points: the suffix's stat
-- floor(suffix * rpp / 10000 + 0.5) on top of the item's own. ForeverScoreStats sums stat by stat, so
-- the base score plus this bonus equals the score of the merged stats, and the best suffix depends
-- only on set and points. memo keeps it per pool (same weights).
local bonus = {}
local function SuffixBonus(setID, rpp, weights, kind, memo)
    local bySet = memo[setID]
    if not bySet then
        bySet = {}
        memo[setID] = bySet
    end
    local best = bySet[rpp]
    if best == nil then
        best = 0
        local set = ns.FOREVER_SUFFIX_SETS and ns.FOREVER_SUFFIX_SETS[setID]
        for i, suffixID in ipairs(set or {}) do
            wipe(bonus)
            for key, value in pairs(SuffixStats(suffixID)) do bonus[key] = floor(value * rpp / 10000 + 0.5) end
            local score = ns.ForeverScoreStats(bonus, weights, kind)
            if i == 1 or score > best then best = score end
        end
        bySet[rpp] = best
    end
    return best
end

-- Score from the base; an item with random suffixes counts with its best suffix for these weights
local function RowScore(row, weights, kind, memo)
    local score = ns.ForeverScoreStats(RowStats(row), weights, kind)
    if row[SUFFIX] then score = score + SuffixBonus(row[SUFFIX], row[RPP] or 0, weights, kind, memo) end
    return score
end

-- itemID -> score of every pool item, and whether all scored. An FLBiS score still pending leaves
-- the pool incomplete; the loop still asks for every item, so the game loads them all at once.
local function BuildPool(group)
    local flbis = ns.WeightSource() == "flbis"
    local weights = not flbis and Weights()
    if not flbis and not weights then return end
    local kind, ctx = SLOT_KIND[group], Context()
    local suffixMemo = {}
    local pool, complete = {}, true
    for _, code in ipairs(GROUP_CODES[group]) do
        if group ~= "offhand" or OffHandCode(code) then
            for _, row in ipairs(Rows(code)) do
                if InPool(code, row, ctx) then
                    local id, score = row[ID], nil
                    if flbis then
                        score = ns.FLBiSScore("item:" .. id, group == "offhand")
                    else
                        score = RowScore(row, weights, kind, suffixMemo)
                    end
                    if not score then
                        complete = false
                    elseif not pool[id] or score > pool[id] then
                        pool[id] = score
                    end
                end
            end
        end
    end
    return pool, complete
end

local scored = {}
local function Pool(group)
    if not GROUP_CODES[group] then return end
    if scored[group] then return scored[group] end
    local pool, complete = BuildPool(group)
    if pool and complete then scored[group] = pool end
    return complete and pool or nil
end

-- Rank among the pool without the item itself (1 = best), and score / best score. nil when the pool
-- is empty or not fully scored yet, or when no score is above 0.
function ns.BisRank(group, itemID, score)
    if type(score) ~= "number" then return end
    local pool = Pool(group)
    if not pool or next(pool) == nil then return end
    local above, best = 0, score
    for id, s in pairs(pool) do
        if id ~= itemID then
            if s > score + TIE then above = above + 1 end
            if s > best then best = s end
        end
    end
    if best <= 0 then return end
    return 1 + above, score / best
end

-- Score of an item from the base, for the tooltip to match the pool. nil when the item has random
-- suffixes, is not in the base (or was dropped as never usable here) or FLBiS is the source.
function ns.BisBaseScore(itemID, group)
    local codes = GROUP_CODES[group]
    if not codes or ns.WeightSource() == "flbis" then return end
    for _, code in ipairs(codes) do
        for _, row in ipairs(Rows(code)) do
            if row[ID] == itemID then
                if row[SUFFIX] then return end
                local weights = Weights()
                return weights and ns.ForeverScoreStats(RowStats(row), weights, SLOT_KIND[group]) or nil
            end
        end
    end
end

-- Item that only drops in raids (any phase): never in a pool
local raidText, raidOnly
function ns.BisRaidOnly(itemID)
    local text = ns.FOREVER_RAID_ONLY or ""
    if text ~= raidText then
        raidOnly = {}
        for id in text:gmatch("%d+") do raidOnly[tonumber(id)] = true end
        raidText = text
    end
    return raidOnly[itemID] == true
end

function ns.BisRankReset() wipe(scored) end

ns:On("PLAYER_LOGIN", function()
    for _, event in ipairs({ "QUEST_TURNED_IN", "UPDATE_FACTION", "SKILL_LINES_CHANGED" }) do
        pcall(ns.On, ns, event, ns.BisRankReset)
    end
end)
