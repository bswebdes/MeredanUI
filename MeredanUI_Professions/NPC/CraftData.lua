-- Craft data for the professions window (#53): what a recipe needs, where each reagent can come
-- from and what it is worth. All read-only (C_TradeSkillUI schematics, item counts, the mUI auction
-- scan, learned vendor prices, alt counts from Tooltip/AltItems.lua).
--
--   Status(recipe)  -> flags: intermediate (a missing reagent can be crafted here), buy (a missing
--                      reagent is sold by vendors), alt (an alt holds a missing reagent)
--   Cost(recipe)    -> cheapest material cost: per reagent the lowest of auction, vendor, crafting
--   Value(recipe)   -> auction value of the output; Profit = value after the 5 % cut - cost
--
-- Vendor prices are learned on every merchant visit (MeredanUIDB.vendorPrices, account-wide), so
-- they are always the real price. A few classic trade supplies count as buyable before that.
-- Results are cached per pass (BeginPass on every list refresh).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end

local L = ns.L
local C = {}
ns.Craft = C

local AH_CUT = 0.05
local MAX_DEPTH = 3 -- intermediates of intermediates ...

-- Classic trade supplies sold by vendors (fluxes, threads, vials, spices, dyes, rods ...)
local VENDOR_ITEMS = {
    [2880] = true, [3466] = true, [2320] = true, [2321] = true, [4291] = true, [8343] = true, [14341] = true,
    [3371] = true, [3372] = true, [8925] = true, [18256] = true, [2678] = true, [2692] = true, [159] = true,
    [4289] = true, [2324] = true, [2604] = true, [6260] = true, [2325] = true, [6217] = true,
}

local schematics, costs, index, alts = {}, {}, {}, {} -- per pass

-- Recipe book per character (#60): what each profession makes and needs, noted whenever it is open,
-- so the shared queue can plan intermediates of another profession and show its steps while that
-- profession is closed. { [recipeID] = { s = skillLine, o = outputItemID, q = quantityMin,
-- r = { { itemID, need }, ... } } }
local function Book()
    if not ns.char then return {} end
    ns.char.recipeBook = ns.char.recipeBook or {}
    return ns.char.recipeBook
end
local bookIndex -- outputItemID -> recipeID over all professions in the book (built on demand)

local function BasicReagents(s)
    local list = {}
    for _, slot in ipairs(s and s.reagentSlotSchematics or {}) do
        local reagent = slot.reagents and slot.reagents[1]
        local basic = not Enum.CraftingReagentType or slot.reagentType == Enum.CraftingReagentType.Basic
        if reagent and reagent.itemID and basic and slot.required ~= false then
            list[#list + 1] = { reagent.itemID, slot.quantityRequired or 1 }
        end
    end
    return list
end

-- skillLine: the open profession (its recipes go into the book)
function C.BeginPass(recipeIDs, skillLine)
    wipe(schematics)
    wipe(costs)
    wipe(index)
    wipe(alts)
    local book = skillLine and Book()
    for _, id in ipairs(recipeIDs or {}) do
        local s = C.Schematic(id)
        if s and s.outputItemID then index[s.outputItemID] = id end
        if book and s then
            book[id] = { s = skillLine, o = s.outputItemID, q = s.quantityMin or 1, r = BasicReagents(s) }
        end
    end
    if book then bookIndex = nil end
end

-- recipe in any profession of this character that makes the item (the open one first)
function C.AnyRecipeFor(itemID)
    if index[itemID] then return index[itemID] end
    if not bookIndex then
        bookIndex = {}
        for id, e in pairs(Book()) do
            if e.o and not bookIndex[e.o] then bookIndex[e.o] = id end
        end
    end
    return bookIndex[itemID]
end

-- professions whose recipes are in this character's recipe book (opened at least once)
function C.KnownSkillLines()
    local set = {}
    for _, e in pairs(Book()) do if e.s then set[e.s] = true end end
    return set
end
function C.SkillLineOf(id) local e = Book()[id] return e and e.s end

-- output item and how many one craft makes (live schematic, else the book)
function C.Output(id)
    local s = C.Schematic(id)
    if s and s.outputItemID then return s.outputItemID, math.max(1, s.quantityMin or 1) end
    local e = Book()[id]
    if e then return e.o, math.max(1, e.q or 1) end
end

function C.Schematic(id)
    local s = schematics[id]
    if s == nil then
        s = C_TradeSkillUI.GetRecipeSchematic(id, false) or false
        schematics[id] = s
    end
    return s or nil
end

-- recipe that makes this item in the open profession
function C.RecipeFor(itemID) return index[itemID] end

-- basic reagents: { itemID, need, have (bags), bank }
function C.Reagents(id)
    local list = {}
    local s = C.Schematic(id)
    local pairsList = s and BasicReagents(s) or {}
    if #pairsList == 0 and Book()[id] then pairsList = Book()[id].r or {} end -- profession not open
    for _, pair in ipairs(pairsList) do
        local itemID, need = pair[1], pair[2]
        local bags = C_Item.GetItemCount(itemID, false) or 0
        local all = C_Item.GetItemCount(itemID, true) or bags
        list[#list + 1] = { itemID = itemID, need = need, have = bags, bank = math.max(0, all - bags) }
    end
    return list
end

-- other characters (bags, bank, mail): total and the one holding most
function C.AltCount(itemID)
    local total, bestName, bestCount = 0, nil, 0
    for key, entry in pairs(ns.root and ns.root.items or {}) do
        if key ~= ns.charKey and type(entry) == "table" and ns.SameSide(key, entry) then
            local n = 0
            for _, part in ipairs({ "bags", "bank", "mail" }) do n = n + ((entry[part] and entry[part][itemID]) or 0) end
            if n > 0 then
                total = total + n
                if n > bestCount then bestName, bestCount = key:match("^(.-) %- ") or key, n end
            end
        end
    end
    return total, bestName, bestCount
end

local function AltTotal(itemID)
    if alts[itemID] == nil then alts[itemID] = (C.AltCount(itemID)) end
    return alts[itemID]
end

-- How often the recipe can be made (#60, like Skillet): bags = from the bags (the client's count),
-- stock = with bank and alts too, vendor = also buying what vendors sell (math.huge when every
-- reagent is sold by vendors)
function C.Counts(id, bags)
    local stock, vendor = math.huge, math.huge
    local any = false
    for _, r in ipairs(C.Reagents(id)) do
        any = true
        local n = math.floor((r.have + r.bank + AltTotal(r.itemID)) / math.max(r.need, 1))
        stock = math.min(stock, n)
        if not C.IsVendorItem(r.itemID) then vendor = math.min(vendor, n) end
    end
    if not any then return bags, bags, bags end
    return bags, math.max(stock, bags), math.max(vendor, stock, bags)
end

-- every other character holding the item: { { name, count }, ... }, most first
function C.AltList(itemID)
    local list = {}
    for key, entry in pairs(ns.root and ns.root.items or {}) do
        if key ~= ns.charKey and type(entry) == "table" and ns.SameSide(key, entry) then
            local n = 0
            for _, part in ipairs({ "bags", "bank", "mail" }) do n = n + ((entry[part] and entry[part][itemID]) or 0) end
            if n > 0 then list[#list + 1] = { name = key:match("^(.-) %- ") or key, count = n } end
        end
    end
    table.sort(list, function(a, b) return a.count > b.count end)
    return list
end

-- Who holds the item, like the item tooltip (Tooltip/AltItems.lua): one row per character with
-- class colour, total and where ("Bank 54"). This character from the live counts.
local HOLD_PLACES = { "bags", "bank", "mail", "equip" }
local HOLD_LABEL = { bank = "Bank", mail = "Mail", equip = "Worn" }
function C.Holders(itemID)
    local rows = {}
    local all = ns.root and ns.root.items or {}
    -- this character always counts (its entry is missing while the Tooltip module is off)
    local list = { [ns.charKey or "?"] = all[ns.charKey] or { class = select(2, UnitClass("player")) } }
    for key, entry in pairs(all) do list[key] = list[key] or entry end
    for key, entry in pairs(list) do
        if type(entry) == "table" and ns.SameSide(key, entry) then
            local counts = {}
            if key == ns.charKey then
                local bags = C_Item.GetItemCount(itemID, false) or 0
                counts.bags, counts.bank = bags, math.max(0, (C_Item.GetItemCount(itemID, true) or bags) - bags)
            else
                for _, place in ipairs(HOLD_PLACES) do counts[place] = entry[place] and entry[place][itemID] or 0 end
            end
            local sum, parts = 0, {}
            for _, place in ipairs(HOLD_PLACES) do
                local n = counts[place] or 0
                if n > 0 then
                    sum = sum + n
                    if HOLD_LABEL[place] then parts[#parts + 1] = L[HOLD_LABEL[place]] .. " " .. n end
                end
            end
            if sum > 0 then
                rows[#rows + 1] = { name = key:match("^(.-) %- ") or key, class = entry.class, sum = sum,
                    detail = #parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or "" }
            end
        end
    end
    table.sort(rows, function(a, b) return a.sum > b.sum end)
    return rows
end

function C.VendorPrice(itemID) return ns.root and ns.root.vendorPrices and ns.root.vendorPrices[itemID] end
function C.IsVendorItem(itemID) return C.VendorPrice(itemID) ~= nil or VENDOR_ITEMS[itemID] == true end
function C.AHPrice(itemID) return ns.AH and ns.AH.PriceOf and ns.AH.PriceOf(itemID) end

-- cheapest price of one item: copper, source ("vendor" | "ah" | "craft"); nil if unknown
function C.UnitCost(itemID, depth)
    depth = depth or 0
    local best, source = C.VendorPrice(itemID), "vendor"
    local ah = C.AHPrice(itemID)
    if ah and (not best or ah < best) then best, source = ah, "ah" end
    local recipeID = depth < MAX_DEPTH and C.RecipeFor(itemID)
    if recipeID then
        local s = C.Schematic(recipeID)
        local cost = C.Cost(recipeID, depth + 1)
        local made = s and math.max(1, s.quantityMin or 1)
        if cost and (not best or cost / made < best) then best, source = cost / made, "craft" end
    end
    return best, source
end

-- material cost of one craft; nil if a reagent has no known price
function C.Cost(id, depth)
    depth = depth or 0
    if depth == 0 and costs[id] ~= nil then return costs[id] or nil end
    local total = 0
    for _, r in ipairs(C.Reagents(id)) do
        local unit = C.UnitCost(r.itemID, depth)
        if not unit then
            if depth == 0 then costs[id] = false end
            return nil
        end
        total = total + unit * r.need
    end
    if depth == 0 then costs[id] = total end
    return total
end

-- auction value of one craft (output price x amount made)
function C.Value(id)
    local s = C.Schematic(id)
    local price = s and s.outputItemID and C.AHPrice(s.outputItemID)
    return price and price * math.max(1, s.quantityMin or 1) or nil
end

function C.Profit(id)
    local cost, value = C.Cost(id), C.Value(id)
    if not (cost and value) then return nil end
    return math.floor(value * (1 - AH_CUT) - cost), cost, value
end

-- cost of only what is still missing (bags and bank count as yours); nil if a price is unknown
function C.ToBuy(id)
    local total = 0
    for _, r in ipairs(C.Reagents(id)) do
        local missing = r.need - r.have - r.bank
        if missing > 0 then
            local unit = C.UnitCost(r.itemID)
            if not unit then return nil end
            total = total + unit * missing
        end
    end
    return total
end

-- flags for the missing reagents of a recipe that can't be crafted from the bags right now
function C.Status(id)
    local flags = {}
    for _, r in ipairs(C.Reagents(id)) do
        local missing = r.need - r.have
        if missing > 0 then
            if C.RecipeFor(r.itemID) then flags.intermediate = true end
            if C.IsVendorItem(r.itemID) then flags.buy = true end
            if r.bank >= missing or C.AltCount(r.itemID) >= missing then flags.alt = true end
        end
    end
    return flags
end

-- Learn vendor prices: unlimited items with a plain gold price, per single item
local function LearnMerchant()
    if not (C_MerchantFrame and C_MerchantFrame.GetItemInfo) then return end
    ns.root.vendorPrices = ns.root.vendorPrices or {}
    for i = 1, GetMerchantNumItems() do
        local info = C_MerchantFrame.GetItemInfo(i)
        local itemID = GetMerchantItemID(i)
        if info and itemID and info.price and info.price > 0 and (info.numAvailable or -1) < 0
            and not info.hasExtendedCost then
            ns.root.vendorPrices[itemID] = info.price / math.max(1, info.stackCount or 1)
        end
    end
end
ns:On("MERCHANT_SHOW", "CraftData.lua:307", function() ns.After("Timer CraftData.lua:307", 0.3, LearnMerchant) end)
ns:On("MERCHANT_UPDATE", "CraftData.lua:308", LearnMerchant)

-- Short money text for list rows: the two biggest units with coin icons ("1g 12s", "35s", "80c")
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:0:0:1:0|t"
function C.Short(copper)
    copper = math.floor(math.abs(copper or 0) + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return g .. COIN:format("Gold") .. (s > 0 and (" " .. s .. COIN:format("Silver")) or "") end
    if s > 0 then return s .. COIN:format("Silver") .. (c > 0 and s < 10 and (" " .. c .. COIN:format("Copper")) or "") end
    return c .. COIN:format("Copper")
end
