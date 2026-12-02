-- Crafting queue (#53, part 2): recipes you want to make, per character and profession, kept
-- after logout. Only the recipes you queue are stored ("goals", counted in casts); the steps are
-- planned fresh from the bags on every refresh, so whatever you craft, buy or fetch meanwhile is
-- taken into account:
--   - a missing reagent that the open profession can make becomes an intermediate step in front
--   - everything else goes onto the shopping list (bank and alts are shown as sources)
-- Each step is one CraftRecipe call, i.e. one click (Blizzard needs a hardware event per craft).
--
-- For merchants the plan also stores how many of each bought reagent the queue uses from the bags
-- (char.craftQueue[skillLine].uses). The merchant box compares that with the bags at the vendor,
-- so it works without the profession window open.
local _, ns = ...
if not ns.IS_FOREVER then return end

local Q = {}
ns.CraftQueue = Q

local MAX_DEPTH = 3

function Q.Enabled() return ns.db and ns.db.professionQueue ~= false and ns.Craft ~= nil end

local function Store()
    if not ns.char then return {} end
    ns.char.craftQueue = ns.char.craftQueue or {}
    return ns.char.craftQueue
end

local function Line(skillLine, create)
    if not skillLine then return nil end
    local store = Store()
    if not store[skillLine] and create then store[skillLine] = { goals = {}, uses = {} } end
    return store[skillLine]
end

function Q.Goals(skillLine)
    local line = Line(skillLine)
    return line and line.goals or {}
end

function Q.Count(skillLine)
    local n = 0
    for _, goal in ipairs(Q.Goals(skillLine)) do n = n + goal.casts end
    return n
end

function Q.Add(skillLine, recipeID, casts)
    local line = Line(skillLine, true)
    if not line then return end
    for _, goal in ipairs(line.goals) do
        if goal.id == recipeID then
            goal.casts = goal.casts + casts
            return
        end
    end
    line.goals[#line.goals + 1] = { id = recipeID, casts = casts }
end

function Q.Remove(skillLine, recipeID)
    local line = Line(skillLine)
    if not line then return end
    for i = #line.goals, 1, -1 do
        if line.goals[i].id == recipeID then table.remove(line.goals, i) end
    end
    if #line.goals == 0 then Store()[skillLine] = nil end
end

function Q.Clear(skillLine)
    Store()[skillLine] = nil
end

-- a craft of this recipe finished: counts against its goal (crafted from the queue or by hand)
function Q.OnCrafted(skillLine, recipeID)
    local line = Line(skillLine)
    if not line then return false end
    for _, goal in ipairs(line.goals) do
        if goal.id == recipeID then
            goal.casts = goal.casts - 1
            if goal.casts <= 0 then Q.Remove(skillLine, recipeID) end
            return true
        end
    end
    return false
end

-- Plan for the open profession (ns.Craft.BeginPass has run):
--   steps    = { { id, casts, goal = true|nil, ready = bool, missing = { {itemID, count} },
--                  users = { step, ... } (intermediates: the steps that use them) }, ... }
--   shopping = { { itemID, count, bank, alts }, ... } (what the bags still lack)
-- Also stores line.uses for the merchant box.
function Q.Plan(skillLine)
    local C = ns.Craft
    local line = Line(skillLine)
    local steps, shopping, uses = {}, {}, {}
    if not (C and line) then return steps, shopping end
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
    local function Need(recipeID, casts, depth, isGoal)
        local missing, ok, subs = {}, true, {}
        for _, r in ipairs(C.Reagents(recipeID)) do
            local total = r.need * casts
            local take = math.min(Avail(r.itemID), total)
            avail[r.itemID] = Avail(r.itemID) - take
            local rest = total - take
            local recipeFor = C.RecipeFor(r.itemID)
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
                local s = C.Schematic(sub)
                local made = math.max(1, s and s.quantityMin or 1)
                local subCasts = math.ceil(rest / made)
                if not Need(sub, subCasts, depth + 1, false) then ok = false end
                subs[#subs + 1] = intermediate[sub]
                avail[r.itemID] = Avail(r.itemID) + subCasts * made - rest -- leftover of the last cast
            else
                if not C.RecipeFor(r.itemID) or depth >= MAX_DEPTH then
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
            step = { id = recipeID, casts = casts, goal = isGoal or nil, missing = missing, ready = ok }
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

    for _, goal in ipairs(line.goals) do Need(goal.id, goal.casts, 0, true) end
    for _, itemID in ipairs(shortOrder) do
        local bags = C_Item.GetItemCount(itemID, false) or 0
        local bank = math.max(0, (C_Item.GetItemCount(itemID, true) or bags) - bags)
        shopping[#shopping + 1] = { itemID = itemID, count = short[itemID], bank = bank, alts = C.AltList(itemID) }
    end
    line.uses = uses
    return steps, shopping
end

-- what one step / the whole queue still costs and earns (nil parts = no price known)
function Q.Totals(skillLine, shopping)
    local C = ns.Craft
    local cost, profit, known = 0, 0, true
    for _, item in ipairs(shopping or {}) do
        local unit = C.UnitCost(item.itemID)
        local buy = math.max(0, item.count - item.bank)
        if unit then cost = cost + unit * buy elseif buy > 0 then known = false end
    end
    local anyProfit = false
    for _, goal in ipairs(Q.Goals(skillLine)) do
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
    local uses = {}
    for _, line in pairs(Store()) do
        if #line.goals > 0 then
            for itemID, n in pairs(line.uses or {}) do uses[itemID] = (uses[itemID] or 0) + n end
        end
    end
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
