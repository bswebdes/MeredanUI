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
-- with its best suffix for these weights. FLBiS scores a pool item by its ID (FLBiS's base data), and
-- an item with random suffixes by a link with each suffix of its set, as an ID gives the base alone.
-- A link costs FLBiS about 0.3 ms, so one build asks for a limited number of links and the next build
-- goes on; the suffix that won is kept while FLBiS's weights stay the same. With FLBiS as the source a
-- group has no rank while an item of its pool waits for its item data. An item FLBiS cannot score
-- stays out of the pool, and so does, for the session, an item the game failed to load. The scores
-- FLBiS gave are kept: the next call asks only for the items still waiting, and their load builds the
-- shown tooltip again.
--
-- Building a pool reads the slot strings row by row and keeps only itemID -> score: parsed rows would
-- cost megabytes for the session. Rows this character can never use (other faction or class, armor
-- type of another class) are skipped. Scores are cached per group until ns.BisRankReset: gear, level,
-- talents and weights (ns.ForeverReset), turned-in quests, a new reputation standing, a new weapon
-- skill or proficiency.
-- Every group's pool is built in the background a few seconds after login and after each reset (the
-- warm-up), so the rank and "/mui bis" are ready on first use. Only while the tooltip shows the rank.
-- "/mui bis <slot>" prints the best items of a group's pool with their scores, to compare the list
-- with other addons'.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end

local L = ns.L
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
local PROFICIENCY_SPELLS = { 9078, 9077, 8737, 750, SHIELD_SPELL }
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

-- One row of a slot string, parsed into a reused table: nil when it is a row this character can never
-- use. Valid until the next ParseRow call.
local parsed = {}
local function ParseRow(code, line, mySide, classBit)
    local f = Split(line)
    local id, sub = tonumber(f[1]), tonumber(f[3]) or 0
    if not (id and Keep(code, sub, Num(f[8]), Num(f[9]), mySide, classBit)) then return end
    local suffix = Num(f[6])
    parsed[ID], parsed[REQ], parsed[SUB], parsed[FLAGS], parsed[REP_FACTION], parsed[REP_LEVEL] =
        id, Num(f[2]), sub, Num(f[10]), Num(f[11]), Num(f[12])
    parsed[QUESTS], parsed[SUFFIX], parsed[RPP], parsed[DPS] =
        f[13] ~= "" and f[13] or nil, suffix, suffix and Num(f[7]), Num(f[5])
    local n = FIRST_STAT
    for key, value in f[4]:gmatch("([^/=]+)=([^/]+)") do
        parsed[n], parsed[n + 1] = key, tonumber(value) or 0
        n = n + 2
    end
    parsed[n] = nil -- the stats end here; a longer row read before may have left pairs after it
    return parsed
end

-- The row of an item in a slot string ("id,..." at the start or after a ";"), as text
local function FindRow(text, id)
    local key = id .. ","
    local start = text:sub(1, #key) == key and 1 or nil
    if not start then
        local at = text:find(";" .. key, 1, true)
        start = at and at + 1
    end
    if not start then return end
    local stop = text:find(";", start, true)
    return text:sub(start, stop and stop - 1 or -1)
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

local function ReadStanding(factionID)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionID)
        if data then return data.reaction end
    end
    if GetFactionInfoByID then return (select(3, GetFactionInfoByID(factionID))) end
end

-- Standing of each faction as the cached pools read it, kept until ns.BisRankReset. UPDATE_FACTION
-- fires on every reputation gain: it resets only when one of these standings changed.
local standings = {}
local function Standing(factionID)
    local standing = standings[factionID]
    if standing == nil then
        standing = ReadStanding(factionID) or false
        standings[factionID] = standing
    end
    return standing or nil
end

-- What the pools and ForeverPawn's item cache read from skill lines and proficiency spells, taken at
-- login and at every ns.BisRankReset. SKILL_LINES_CHANGED fires on every skill point: it resets only
-- when this changed (a new weapon skill, armor type, shield or dual wield).
local proficiency
local function Proficiency()
    local key = ns.KnownWeaponSkills()
    for _, spell in ipairs(PROFICIENCY_SPELLS) do key = key .. (IsPlayerSpell(spell) and "+" or "-") end
    return key .. (CanDualWield and CanDualWield() and "+" or "-")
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

-- The best suffix of the set at these random property points, and the score it adds: the suffix's stat
-- floor(suffix * rpp / 10000 + 0.5) on top of the item's own. ForeverScoreStats sums stat by stat, so
-- the base score plus this bonus equals the score of the merged stats, and the best suffix depends
-- only on set and points. memo keeps { bonus, suffixID } per pool (same weights).
local bonus = {}
local function SuffixBonus(setID, rpp, weights, kind, memo)
    local bySet = memo[setID]
    if not bySet then
        bySet = {}
        memo[setID] = bySet
    end
    local best = bySet[rpp]
    if not best then
        best = { 0 }
        local set = ns.FOREVER_SUFFIX_SETS and ns.FOREVER_SUFFIX_SETS[setID]
        for i, suffixID in ipairs(set or {}) do
            wipe(bonus)
            for key, value in pairs(SuffixStats(suffixID)) do bonus[key] = floor(value * rpp / 10000 + 0.5) end
            local score = ns.ForeverScoreStats(bonus, weights, kind)
            if i == 1 or score > best[1] then best[1], best[2] = score, suffixID end
        end
        bySet[rpp] = best
    end
    return best[1], best[2]
end

-- Score from the base; an item with random suffixes counts with its best suffix for these weights,
-- the second result
local function RowScore(row, weights, kind, memo)
    local score = ns.ForeverScoreStats(RowStats(row), weights, kind)
    if not row[SUFFIX] then return score end
    local add, suffix = SuffixBonus(row[SUFFIX], row[RPP] or 0, weights, kind, memo)
    return score + add, suffix
end

-- FLBiS answers of each group not fully scored yet: itemID -> score, false when FLBiS cannot score
-- the item. The next call asks only for the items still missing; ns.BisRankReset clears them.
local answers = {}
-- Items whose FLBiS score waits for their item data: their load builds the shown tooltip again
local waiting = {}
-- Items the game failed to load: not on this server, so FLBiS would answer pending for good. They
-- stay out of every pool for the session; ns.BisRankReset keeps them.
local failed = {}

-- Link of an item with one random suffix, laid out as the game writes it: the player's level as the
-- link level, and the suffix as the item's one bonus ID
local function SuffixLink(id, suffixID)
    return ("item:%d::::::::%d::::1:%d"):format(id, UnitLevel("player") or 1, suffixID)
end

-- Links FLBiS scores in one build (about 0.3 ms each); an item already started finishes its set
local LINK_BUDGET = 20
local linkBudget, budgetCut = 0, false

-- The suffix that won with FLBiS: [group][setID][rpp] -> suffixID. The same set and points give every
-- item the same suffix stats, so a later item asks for that suffix alone. Kept across resets (a gear
-- change) while FLBiS's weights stay the same.
local won, wonKey = {}, nil
local function Won(group, setID)
    local byGroup = won[group]
    if not byGroup then
        byGroup = {}
        won[group] = byGroup
    end
    local bySet = byGroup[setID]
    if not bySet then
        bySet = {}
        byGroup[setID] = bySet
    end
    return bySet
end

-- FLBiS score of an item with random suffixes: its best suffix. nil, true while the item data loads.
local function FLBiSSuffixScore(group, id, setID, rpp)
    local offHand, bySet = group == "offhand", Won(group, setID)
    local suffix = bySet[rpp]
    if suffix then
        local score, pending = ns.FLBiSScore(SuffixLink(id, suffix), offHand)
        if not pending then linkBudget = linkBudget - 1 end
        return score, pending
    end
    local best
    for _, suffixID in ipairs(ns.FOREVER_SUFFIX_SETS and ns.FOREVER_SUFFIX_SETS[setID] or {}) do
        local score, pending = ns.FLBiSScore(SuffixLink(id, suffixID), offHand)
        if pending then return nil, true end
        linkBudget = linkBudget - 1
        if score and (not best or score > best) then best, suffix = score, suffixID end
    end
    if not suffix then return ns.FLBiSScore(id, offHand) end -- no suffix scored: the base
    bySet[rpp] = suffix
    return best
end

-- FLBiS score of a pool row; nil, true while its item data loads or the link budget is spent
local function FLBiSAnswer(group, row)
    local id = row[ID]
    if failed[id] then return nil end
    local known = answers[group]
    if not known then
        known = {}
        answers[group] = known
    end
    if known[id] == nil then
        local score, pending
        if row[SUFFIX] then
            if linkBudget <= 0 then
                budgetCut = true
                return nil, true
            end
            score, pending = FLBiSSuffixScore(group, id, row[SUFFIX], row[RPP] or 0)
        else
            -- by ID: FLBiS scores its own base data, without asking the game for a link's item data
            score, pending = ns.FLBiSScore(id, group == "offhand")
        end
        if pending then
            waiting[id] = true
            return nil, true
        end
        known[id] = score or false
    end
    return known[id] or nil
end

-- itemID -> score of every pool item, whether all scored, whether the link budget cut the build short,
-- and itemID -> suffixID of the items that count with a random suffix. An item whose FLBiS score is
-- pending leaves the pool incomplete; the loop still asks for every item, so the game loads them all
-- at once. An item FLBiS cannot score stays out. The rows are parsed one at a time; only the scores
-- stay.
local ROWS_PER_SLICE = 120 -- chunked builds (warm-up) yield after this many rows: no hitch on a frame
local function BuildPool(group, chunked)
    local rows = 0
    local flbis = ns.WeightSource() == "flbis"
    local weights = not flbis and Weights()
    if not flbis and not weights then return end
    if flbis then
        local key = ns.FLBiSWeightsKey()
        if key ~= wonKey then
            wipe(won)
            wonKey = key
        end
        linkBudget, budgetCut = LINK_BUDGET, false
    end
    local kind, ctx = SLOT_KIND[group], Context()
    local suffixMemo = {} -- mUI weights: the best suffix per set and points
    local pool, complete, suffixes = {}, true, {}
    for _, code in ipairs(GROUP_CODES[group]) do
        if group ~= "offhand" or OffHandCode(code) then
            local text = ns.FOREVER_ITEMS and ns.FOREVER_ITEMS[code]
            for line in (text or ""):gmatch("[^;]+") do
                if chunked then
                    rows = rows + 1
                    if rows % ROWS_PER_SLICE == 0 then coroutine.yield() end
                end
                local row = ParseRow(code, line, ctx.side, ctx.classBit)
                if row and InPool(code, row, ctx) then
                    local id = row[ID]
                    local score, pending, suffix
                    if flbis then
                        score, pending = FLBiSAnswer(group, row)
                        suffix = row[SUFFIX] and Won(group, row[SUFFIX])[row[RPP] or 0]
                    else
                        score, suffix = RowScore(row, weights, kind, suffixMemo)
                    end
                    if pending then
                        complete = false
                    elseif score and (not pool[id] or score > pool[id]) then
                        pool[id], suffixes[id] = score, suffix
                    end
                end
            end
        end
    end
    return pool, complete, flbis and budgetCut, suffixes
end

-- The group's pool (itemID -> score) and the suffix its items count with (itemID -> suffixID). nil
-- while not fully scored; the third result is true when the link budget cut the build short.
local scored, scoredSuffixes = {}, {}
local function Pool(group)
    if not GROUP_CODES[group] then return end
    if scored[group] then return scored[group], scoredSuffixes[group] end
    local pool, complete, cut, suffixes = BuildPool(group)
    if pool and complete then
        scored[group], scoredSuffixes[group] = pool, suffixes
        answers[group] = nil
        return pool, suffixes
    end
    return nil, nil, cut
end

-- Warm-up ----------------------------------------------------------------------------------------

local GROUP_ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet",
    "finger", "trinket", "mainhand", "offhand", "twohand", "ranged", "relic" }
-- Seconds: after login, after a reset, between groups, between passes; and the most passes. A group
-- cut short by the link budget goes on at the next step. A group not complete yet (FLBiS still loads
-- its items, no weights before the talents are read) goes to the next pass. Combat delays the next
-- step by a pass interval.
local WARM_START, WARM_RESET, WARM_STEP, WARM_RETRY, WARM_PASSES = 5, 2, 0.1, 2, 30
local warmQueue, warmRetry, warmPasses, warmTimer = {}, {}, 0, nil

local function RankShown()
    if ns.UpgradeSimple() then return false end -- simple display: no rank, no lists to build
    return ns.UpgradeMode() ~= "off" and not (ns.db and ns.db.bisRank == false)
end

local WarmStep
local function WarmLater(delay)
    if warmTimer then warmTimer:Cancel() end
    warmTimer = ns.NewTimer("Timer BisRank.lua:533", delay, WarmStep)
end

-- One group per step: a timer chain, cancelled and started again by a reset. A group's pool is built
-- in slices (a coroutine, ROWS_PER_SLICE rows per frame): built in one go it took long enough to show
-- as a hitch when a tooltip asked for it.
local warmJob -- { group = ..., co = coroutine }
local ResumeSlice = ns.PerfProbe("BiS rank: pool slice", coroutine.resume) -- timed while /mui perf runs
local function FinishJob(job, ok, pool, complete, cut, suffixes)
    local group = job.group
    if ok and pool and complete then
        scored[group], scoredSuffixes[group] = pool, suffixes
        answers[group] = nil
    elseif ok and cut then
        table.insert(warmQueue, 1, group)
    else
        warmRetry[#warmRetry + 1] = group
    end
end

WarmStep = function()
    warmTimer = nil
    if not RankShown() then return end
    if InCombatLockdown() then return WarmLater(WARM_RETRY) end
    if not warmJob then
        local group = table.remove(warmQueue, 1)
        while group and scored[group] do group = table.remove(warmQueue, 1) end
        if group and GROUP_CODES[group] then
            warmJob = { group = group, co = coroutine.create(function() return BuildPool(group, true) end) }
        end
    end
    if warmJob then
        local job = warmJob
        local ok, pool, complete, cut, suffixes = ResumeSlice(job.co)
        if ok and coroutine.status(job.co) ~= "dead" then return WarmLater(0) end -- next slice, next frame
        warmJob = nil
        FinishJob(job, ok, pool, complete, cut, suffixes)
        return WarmLater(WARM_STEP)
    end
    if #warmRetry == 0 or warmPasses >= WARM_PASSES then return end
    warmQueue, warmRetry, warmPasses = warmRetry, {}, warmPasses + 1
    WarmLater(WARM_RETRY)
end

local function StartWarm(delay)
    warmJob = nil -- a build started before a reset would store stale scores
    warmQueue, warmRetry, warmPasses = {}, {}, 0
    for i, group in ipairs(GROUP_ORDER) do warmQueue[i] = group end
    WarmLater(delay)
end

-- The rank or the upgrade rating was turned on (settings): the warm-up stopped while they were off
function ns.BisWarmUp() StartWarm(WARM_RESET) end

-- A tooltip asked for a group that isn't scored yet: score it next, in the background
local function WarmFirst(group)
    for i, queued in ipairs(warmQueue) do
        if queued == group then table.remove(warmQueue, i) break end
    end
    if warmJob and warmJob.group == group then return end -- already being built
    table.insert(warmQueue, 1, group)
    if not warmTimer then WarmLater(0) end
end

-- Rank among the pool without the item itself (1 = best), and score / best score, the best of the
-- pool and the item. nil when the pool is empty or not fully scored yet, or when no score is above 0.
-- Reads only finished pools: building one parses up to ~40 KB of rows and must never run inside the
-- tooltip pass (that froze hovering after every gear change); a missing pool is queued instead.
function ns.BisRank(group, itemID, score)
    if type(score) ~= "number" then return end
    if not GROUP_CODES[group] then return end
    local pool = scored[group]
    if not pool then
        if RankShown() then WarmFirst(group) end
        return
    end
    if not pool or next(pool) == nil then return end
    local above, best = 0, score
    -- the item's own pool entry is left out of both: it may hold a better random suffix than the
    -- hovered one, which showed "#1" next to "80% of best"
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
    if not codes or type(itemID) ~= "number" or ns.WeightSource() == "flbis" then return end
    local mySide, classBit = MySide(), ClassBit()
    for _, code in ipairs(codes) do
        local text = ns.FOREVER_ITEMS and ns.FOREVER_ITEMS[code]
        local line = text and FindRow(text, itemID)
        local row = line and ParseRow(code, line, mySide, classBit)
        if row then
            if row[SUFFIX] then return end
            local weights = Weights()
            return weights and ns.ForeverScoreStats(RowStats(row), weights, SLOT_KIND[group]) or nil
        end
    end
end

-- The count best items of a group's pool, best first (a tie by item ID): { { id, score, suffix }, ... }
-- (suffix: the random suffix the item counts with), and the pool's size. nil while the pool is not
-- fully scored or there are no weights.
function ns.BisTop(group, count)
    local pool, suffixes = Pool(group)
    if not pool then return end
    local list = {}
    for id, score in pairs(pool) do list[#list + 1] = { id = id, score = score, suffix = suffixes[id] } end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.id < b.id
    end)
    local total = #list
    for i = total, count + 1, -1 do list[i] = nil end
    return list, total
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

-- The waiting and failed items stay: a load still builds the shown tooltip again, and a failed item
-- does not come back
function ns.BisRankReset()
    wipe(scored)
    wipe(scoredSuffixes)
    wipe(answers)
    wipe(standings)
    proficiency = Proficiency()
    StartWarm(WARM_RESET)
end

local function FactionChanged()
    for factionID, standing in pairs(standings) do
        if (ReadStanding(factionID) or false) ~= standing then
            ns.BisRankReset()
            return
        end
    end
end

-- A weapon skill or proficiency learned: the item cache still holds the item's red "can't use"
-- result too, so the whole engine resets (ns.ForeverReset reaches ns.BisRankReset)
local function SkillsChanged()
    if Proficiency() ~= proficiency then ns.ForeverReset() end
end

-- A failed load (no such item) leaves the item out; the next tooltip refresh shows the rank of the rest
local function ItemLoaded(_, itemID, success)
    if waiting[itemID] then
        waiting[itemID] = nil
        if success == false then failed[itemID] = true end
    end
end

ns:On("PLAYER_LOGIN", "BisRank.lua:704", function()
    proficiency = Proficiency()
    StartWarm(WARM_START)
    pcall(ns.On, ns, "QUEST_TURNED_IN", ns.BisRankReset)
    pcall(ns.On, ns, "UPDATE_FACTION", FactionChanged)
    pcall(ns.On, ns, "SKILL_LINES_CHANGED", SkillsChanged)
    pcall(ns.On, ns, "GET_ITEM_INFO_RECEIVED", ItemLoaded)
end)

-- "/mui bis <slot>" ----------------------------------------------------------------------------------

local TOP = 10

local function Decimal(value)
    return (("%.1f"):format(value):gsub("%.", L["DECIMAL_SEPARATOR"]))
end

-- An entry of the list as the game takes it: a link with its suffix (the full name), else the ID
local function EntryItem(entry)
    return entry.suffix and SuffixLink(entry.id, entry.suffix) or entry.id
end

-- The TOP best items of the group's pool. Names not in the game's cache yet are requested, and the
-- list prints a second later; a name still missing then shows as the item ID.
local function PrintTop(group, late)
    local list, total = ns.BisTop(group, TOP)
    if not list then return ns.Print(L["The BiS list is still loading. Try again in a moment."]) end
    if total == 0 then return ns.Print(L["The BiS list for this slot is empty."]) end
    if not late then
        local missing = false
        for _, entry in ipairs(list) do
            if not C_Item.GetItemInfo(EntryItem(entry)) then
                C_Item.RequestLoadItemDataByID(entry.id)
                missing = true
            end
        end
        if missing then return ns.After("Timer BisRank.lua:740", 1, function() PrintTop(group, true) end) end
    end
    ns.Print(L["BiS list, %s (%d items):"], ns.BIS_GROUP_LABEL[group] or group, total)
    for i, entry in ipairs(list) do
        local link = select(2, C_Item.GetItemInfo(EntryItem(entry))) or ("ID " .. entry.id)
        print(("  #%d  %s  |cff8ecbb4%s|r"):format(i, link, Decimal(entry.score)))
    end
end

ns.AddCommand("bis", L["Best items you can get now for a slot"], function(arg)
    local group = (arg or ""):lower()
    if not GROUP_CODES[group] then
        return ns.Print(L["Usage: /mui bis <slot>. Slots: %s"], table.concat(GROUP_ORDER, ", "))
    end
    PrintTop(group)
end)
