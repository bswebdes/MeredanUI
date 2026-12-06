-- Crafting queue (#53, part 2; shared across professions since #60): recipes you want to make,
-- per character, kept after logout. Only the recipes you queue are stored ("goals", counted in
-- casts, each with its profession); the steps are planned fresh from the bags on every refresh, so
-- whatever you craft, buy or fetch meanwhile is taken into account:
--   - a missing reagent that one of your professions can make becomes an intermediate step in front
--     (also from another profession, known from the recipe book in NPC/CraftData.lua)
--   - an intermediate lying in the bank is fetched instead of crafted again
--   - everything else goes onto the shopping list (bank and alts are shown as sources)
-- Each step is one CraftRecipe call, i.e. one click (Blizzard needs a hardware event per craft), and
-- only in the step's own profession (the queue page opens it).
--
-- For merchants the plan also stores how many of each bought reagent the queue uses from the bags
-- (char.craftQueue.uses). The merchant box compares that with the bags at the vendor, so it works
-- without the profession window open.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("CraftQueue") -- module MeredanUI_CraftQueue
if not ns.IS_FOREVER then return end

local Q = {}
ns.CraftQueue = Q

local MAX_DEPTH = 3

function Q.Enabled() return ns.db and ns.db.professionQueue ~= false and ns.Craft ~= nil end

-- { goals = { { id, casts, skill }, ... }, uses = { [itemID] = n } }
local function Store()
    if not ns.char then return { goals = {}, uses = {} } end
    local store = ns.char.craftQueue
    if type(store) ~= "table" then store = {} end
    if not store.goals then -- before #60: one queue per profession, { [skillLine] = { goals, uses } }
        local merged = { goals = {}, uses = {} }
        for skillLine, line in pairs(store) do
            if type(line) == "table" and type(line.goals) == "table" then
                for _, goal in ipairs(line.goals) do
                    merged.goals[#merged.goals + 1] = { id = goal.id, casts = goal.casts, skill = skillLine }
                end
            end
        end
        store = merged
    end
    ns.char.craftQueue = store
    return store
end

function Q.Goals() return Store().goals end

-- casts queued (all professions, or one)
function Q.Count(skillLine)
    local n = 0
    for _, goal in ipairs(Q.Goals()) do
        if not skillLine or goal.skill == skillLine then n = n + goal.casts end
    end
    return n
end

function Q.Add(skillLine, recipeID, casts)
    local goals = Store().goals
    for _, goal in ipairs(goals) do
        if goal.id == recipeID then
            goal.casts = goal.casts + casts
            return
        end
    end
    goals[#goals + 1] = { id = recipeID, casts = casts, skill = skillLine }
end

function Q.Remove(recipeID)
    local goals = Store().goals
    for i = #goals, 1, -1 do
        if goals[i].id == recipeID then table.remove(goals, i) end
    end
end

function Q.Clear()
    local store = Store()
    wipe(store.goals)
    wipe(store.uses)
end

-- One finished cast (its GUID) counts once against the goal of that recipe. Two callers: every
-- successful spell of the player by its spell ID (recipe IDs are spell IDs, so crafts started any
-- way count) and the profession window with the recipe it started (in case the IDs differ).
local lastCounted
function Q.CountCast(guid, recipeID)
    if not guid or guid == lastCounted or not recipeID then return false end
    for _, goal in ipairs(Q.Goals()) do
        if goal.id == recipeID then
            lastCounted = guid
            goal.casts = goal.casts - 1
            if goal.casts <= 0 then Q.Remove(recipeID) end
            if ns.RefreshProfessions then ns.RefreshProfessions() end
            return true
        end
    end
    return false
end
ns:On("UNIT_SPELLCAST_SUCCEEDED", "CraftQueue.lua:99", function(_, unit, guid, spellID)
    if unit ~= "player" or not Q.Enabled() then return end
    if issecretvalue and (issecretvalue(guid) or issecretvalue(spellID)) then return end
    Q.CountCast(guid, spellID)
end)

-- a craft of this recipe finished: counts against its goal (crafted from the queue or by hand)
function Q.OnCrafted(recipeID)
    for _, goal in ipairs(Q.Goals()) do
        if goal.id == recipeID then
            goal.casts = goal.casts - 1
            if goal.casts <= 0 then Q.Remove(recipeID) end
            return true
        end
    end
    return false
end

-- Plan of the whole queue:
--   steps    = { { id, casts, skill, goal = true|nil, ready = bool, missing = { {itemID, count} },
--                  users = { step, ... } (intermediates: the steps that use them) }, ... }
--   shopping = { { itemID, count, bank, alts }, ... } (what the bags still lack)
-- Also stores line.uses for the merchant box.
function Q.Plan()
    local C = ns.Craft
    local line = Store()
    local steps, shopping, uses = {}, {}, {}
    if not C or #line.goals == 0 then
        line.uses = uses
        return steps, shopping
    end
    local avail, banked = {}, {}
    local function Avail(itemID)
        if avail[itemID] == nil then avail[itemID] = C_Item.GetItemCount(itemID, false) or 0 end
        return avail[itemID]
    end
    -- in the bank (not the bags): an intermediate lying there is fetched, not crafted again (#60)
    local function Banked(itemID)
        if banked[itemID] == nil then
            banked[itemID] = math.max(0, (C_Item.GetItemCount(itemID, true) or 0) - (C_Item.GetItemCount(itemID, false) or 0))
        end
        return banked[itemID]
    end
    local short, shortOrder = {}, {}
    local intermediate = {} -- recipeID -> step (merged; the first place is early enough for all users)

    -- returns true when nothing is missing for this craft, its intermediates included
    local function Need(recipeID, casts, depth, isGoal, skill)
        local missing, ok, subs = {}, true, {}
        for _, r in ipairs(C.Reagents(recipeID)) do
            local total = r.need * casts
            local take = math.min(Avail(r.itemID), total)
            avail[r.itemID] = Avail(r.itemID) - take
            local rest = total - take
            local recipeFor = C.AnyRecipeFor(r.itemID)
            local fetch = 0 -- taken from the bank instead of crafting
            if rest > 0 and recipeFor then
                fetch = math.min(Banked(r.itemID), rest)
                banked[r.itemID] = Banked(r.itemID) - fetch
                rest = rest - fetch
            end
            if fetch > 0 then
                if not short[r.itemID] then shortOrder[#shortOrder + 1] = r.itemID end
                short[r.itemID] = (short[r.itemID] or 0) + fetch
                missing[#missing + 1] = { itemID = r.itemID, count = fetch }
                ok = false
            end
            local sub = rest > 0 and depth < MAX_DEPTH and recipeFor
            if sub then
                local _, made = C.Output(sub)
                made = made or 1
                local subCasts = math.ceil(rest / made)
                if not Need(sub, subCasts, depth + 1, false, C.SkillLineOf(sub) or skill) then ok = false end
                subs[#subs + 1] = intermediate[sub]
                avail[r.itemID] = Avail(r.itemID) + subCasts * made - rest -- leftover of the last cast
            else
                if not recipeFor or depth >= MAX_DEPTH then
                    uses[r.itemID] = (uses[r.itemID] or 0) + total
                end
                if rest > 0 then
                    if not short[r.itemID] then shortOrder[#shortOrder + 1] = r.itemID end
                    short[r.itemID] = (short[r.itemID] or 0) + rest
                    missing[#missing + 1] = { itemID = r.itemID, count = rest }
                    ok = false
                end
            end
        end
        -- the same intermediate for several recipes: one step, placed before its first user
        local step = (not isGoal) and intermediate[recipeID] or nil
        if step then
            step.casts = step.casts + casts
            for _, m in ipairs(missing) do step.missing[#step.missing + 1] = m end
            step.ready = step.ready and ok
        else
            step = { id = recipeID, casts = casts, skill = skill, goal = isGoal or nil, missing = missing, ready = ok }
            steps[#steps + 1] = step
            if not isGoal then intermediate[recipeID] = step end
        end
        -- which steps use an intermediate ("for step 3")
        for _, s in ipairs(subs) do
            s.users = s.users or {}
            local known = false
            for _, u in ipairs(s.users) do if u == step then known = true end end
            if not known then s.users[#s.users + 1] = step end
        end
        return ok
    end

    for _, goal in ipairs(line.goals) do Need(goal.id, goal.casts, 0, true, goal.skill or C.SkillLineOf(goal.id)) end
    for _, itemID in ipairs(shortOrder) do
        local bags = C_Item.GetItemCount(itemID, false) or 0
        local bank = math.max(0, (C_Item.GetItemCount(itemID, true) or bags) - bags)
        shopping[#shopping + 1] = { itemID = itemID, count = short[itemID], bank = bank, alts = C.AltList(itemID) }
    end
    line.uses = uses
    return steps, shopping
end

-- what one step / the whole queue still costs and earns (nil parts = no price known)
function Q.Totals(shopping)
    local C = ns.Craft
    local cost, profit, known = 0, 0, true
    for _, item in ipairs(shopping or {}) do
        local unit = C.UnitCost(item.itemID)
        local buy = math.max(0, item.count - item.bank)
        if unit then cost = cost + unit * buy elseif buy > 0 then known = false end
    end
    local anyProfit = false
    for _, goal in ipairs(Q.Goals()) do
        local p = C.Profit(goal.id)
        if p then profit, anyProfit = profit + p * goal.casts, true end
    end
    return known and cost or nil, anyProfit and profit or nil
end

-- Merchant box: reagents this vendor sells that the queue (all professions) still lacks in the bags.
-- { { index, itemID, count (to buy), unitPrice }, ... }
function Q.ForMerchant()
    local list = {}
    if not Q.Enabled() then return list end
    local store, uses = Store(), {}
    if #store.goals == 0 then return list end
    for itemID, n in pairs(store.uses or {}) do uses[itemID] = n end
    if not next(uses) then return list end
    for index = 1, GetMerchantNumItems() do
        local itemID = GetMerchantItemID(index)
        local need = itemID and uses[itemID]
        if need then
            local info = C_MerchantFrame.GetItemInfo(index)
            local missing = need - (C_Item.GetItemCount(itemID, false) or 0)
            if missing > 0 and info and info.isPurchasable ~= false and not info.hasExtendedCost and info.price then
                list[#list + 1] = { index = index, itemID = itemID, count = missing,
                    unitPrice = info.price / math.max(1, info.stackCount or 1) }
                uses[itemID] = nil -- the same item sold twice: once is enough
            end
        end
    end
    return list
end
