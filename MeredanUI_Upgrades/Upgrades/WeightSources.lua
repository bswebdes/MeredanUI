-- Forever weight source: the mUI profile, a Pawn scale or Forever Leveling BiS (FLBiS).
-- The wanted source is saved per character (ns.char.weightSource). The effective source
-- falls back to the mUI weights when the wanted addon or its data is gone.
-- Pawn values are read at runtime only. Pawn and FLBiS calls go through pcall.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end

ns.WEIGHTS_VERSION = ns.WEIGHTS_VERSION or 1

local PAWN_IGNORE = -1000
local pawnCache, pawnCacheKey, pawnCached

local function Ratings()
    return ns.FOREVER_RATING_PER_PERCENT
        or { crit = 14, hit = 10, haste = 10, exp = 10, dodge = 12, parry = 15, block = 5 }
end

-- Pawn ---------------------------------------------------------------------

local function PawnScaleValues(name)
    if not name or not C_AddOns.IsAddOnLoaded("Pawn") then return nil end
    local ok, values = pcall(function()
        local scale = PawnCommon and PawnCommon.Scales and PawnCommon.Scales[name]
        return scale and scale.Values
    end)
    if ok and type(values) == "table" then return values end
end

-- Name of the chosen scale, nil when it no longer exists (deleted or renamed in Pawn: the source
-- falls back to mUI instead of using another spec's scale). No scale chosen yet: the first visible one.
function ns.PawnScaleName()
    if not C_AddOns.IsAddOnLoaded("Pawn") then return nil end
    local wanted = ns.char and ns.char.pawnScale
    if wanted then return PawnScaleValues(wanted) and wanted or nil end
    if not PawnGetAllScalesEx then return nil end
    local ok, all = pcall(PawnGetAllScalesEx)
    if not ok or type(all) ~= "table" then return nil end
    for _, entry in ipairs(all) do
        if entry.IsVisible then return entry.Name end
    end
end

function ns.PawnScales()
    local out = {}
    if not C_AddOns.IsAddOnLoaded("Pawn") or not PawnGetAllScalesEx then return out end
    local ok, all = pcall(PawnGetAllScalesEx)
    if not ok or type(all) ~= "table" then return out end
    for _, entry in ipairs(all) do
        out[#out + 1] = { value = entry.Name, label = entry.LocalizedName or entry.Name }
    end
    return out
end

-- A scale counts only when it converts to at least one mUI weight
local function PawnUsable()
    local weights = ns.PawnWeights()
    return weights ~= nil and next(weights) ~= nil
end

-- Pawn value of a stat, nil when missing, not a number, or marked ignored
local function PawnStat(values, key)
    local v = values[key]
    if type(v) ~= "number" or v <= PAWN_IGNORE then return nil end
    return v
end

local function PawnMax(values, a, b)
    local x, y = PawnStat(values, a), PawnStat(values, b)
    if x and y then return math.max(x, y) end
    return x or y
end

local function PawnSum(values, ...)
    local total, any = 0, false
    for i = 1, select("#", ...) do
        local v = PawnStat(values, (select(i, ...)))
        if v then total = total + v; any = true end
    end
    return any and total or nil
end

-- mUI key -> Pawn key, copied as is
local PAWN_DIRECT = {
    str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit",
    ap = "Ap", rap = "Rap", feral = "FeralAp", heal = "Healing",
    arcane = "ArcaneSpellDamage", fire = "FireSpellDamage", frost = "FrostSpellDamage",
    holy = "HolySpellDamage", nature = "NatureSpellDamage", shadow = "ShadowSpellDamage",
    spellpen = "SpellPenetration", armor = "Armor", blockvalue = "BlockValue", mp5 = "Mp5",
    def = "DefenseRating", arp = "ArmorPenetration",
}

local function ConvertPawn(values)
    local out = {}
    local function put(key, v)
        if v and v ~= 0 then out[key] = v end
    end
    for key, pawnKey in pairs(PAWN_DIRECT) do put(key, PawnStat(values, pawnKey)) end
    put("sp", PawnMax(values, "SpellDamage", "SpellPower"))
    -- Pawn rates are per 1 %, the mUI weights are per rating point
    local per = Ratings()
    local function rating(key, v) put(key, v and v / per[key]) end
    rating("hit", PawnMax(values, "HitRating", "SpellHitRating"))
    rating("crit", PawnMax(values, "CritRating", "SpellCritRating"))
    rating("haste", PawnMax(values, "HasteRating", "SpellHasteRating"))
    rating("exp", PawnStat(values, "ExpertiseRating"))
    rating("dodge", PawnStat(values, "DodgeRating"))
    rating("parry", PawnStat(values, "ParryRating"))
    rating("block", PawnStat(values, "BlockRating"))
    put("mhdps", PawnSum(values, "Dps", "MeleeDps", "MainHandDps"))
    put("ohdps", PawnSum(values, "Dps", "MeleeDps", "OffHandDps"))
    put("rangeddps", PawnSum(values, "Dps", "RangedDps"))
    return out
end

function ns.PawnWeights()
    local name = ns.PawnScaleName()
    if pawnCached and pawnCacheKey == name then return pawnCache end
    local values = PawnScaleValues(name)
    pawnCache = values and ConvertPawn(values) or nil
    pawnCacheKey, pawnCached = name, true
    return pawnCache
end

-- Source -------------------------------------------------------------------

local function FLBiSReady()
    local api = ForeverLevelingBiS_API
    return type(api) == "table" and type(api.version) == "number" and api.version >= 4
        and type(api.ScoreItem) == "function"
end

function ns.WantedWeightSource()
    local key = ns.char and ns.char.weightSource
    if key == "pawn" or key == "flbis" then return key end
    return "mui"
end

function ns.WeightSource()
    local wanted = ns.WantedWeightSource()
    if wanted == "pawn" and PawnUsable() then return "pawn" end
    if wanted == "flbis" and FLBiSReady() then return "flbis" end
    return "mui"
end

function ns.SetWeightSource(key)
    if not ns.char then return end
    ns.char.weightSource = key
    ns.WeightsChanged()
end

function ns.SetPawnScale(name)
    if not ns.char then return end
    ns.char.pawnScale = name
    ns.WeightsChanged()
end

-- Weights for scoring. With FLBiS the mUI weights stay as the fallback.
function ns.ActiveWeights(class, tree, bear)
    if ns.WeightSource() == "pawn" then return ns.PawnWeights() end
    local trees = ns.WeightProfiles.Trees(class)
    if not trees then return nil end
    return bear and trees.bear or trees[tree] or trees[1]
end

-- FLBiS score of an item: the score; nil, true while the item data loads (the load is requested);
-- nil when FLBiS cannot score the item
function ns.FLBiSScore(link, offHand)
    if not FLBiSReady() then return nil end
    local ok, score, pending = pcall(ForeverLevelingBiS_API.ScoreItem, link, offHand)
    if not ok then return nil end
    if pending then
        local id = type(link) == "number" and link or tonumber(tostring(link):match("item:(%d+)"))
        if id then C_Item.RequestLoadItemDataByID(id) end
        return nil, true
    end
    if type(score) ~= "number" then return nil end
    return score
end

-- FLBiS's weights for the main spec as one string, to tell when the weights FLBiS scores with change.
-- "" when FLBiS cannot give them.
function ns.FLBiSWeightsKey()
    if not FLBiSReady() or type(ForeverLevelingBiS_API.GetWeights) ~= "function" then return "" end
    local ok, weights = pcall(ForeverLevelingBiS_API.GetWeights)
    if not ok or type(weights) ~= "table" then return "" end
    local parts = {}
    for key, value in pairs(weights) do parts[#parts + 1] = tostring(key) .. "=" .. tostring(value) end
    table.sort(parts)
    return table.concat(parts, "/")
end

-- Line for the tooltip: where the weights come from. nil for the default mUI weights.
function ns.WeightSourceTag()
    local source = ns.WeightSource()
    if source == "pawn" then
        local name = ns.PawnScaleName()
        local ok, label = pcall(PawnGetScaleLocalizedName, name)
        return "Pawn: " .. ((ok and label) or name)
    elseif source == "flbis" then
        return "FLBiS"
    end
    local id = ns.WeightProfiles.Selected()
    local profile = id and ns.WeightProfiles.Get((select(2, UnitClass("player"))), id)
    return profile and profile.name or nil
end

function ns.WeightsChanged()
    ns.WEIGHTS_VERSION = ns.WEIGHTS_VERSION + 1
    pawnCache, pawnCacheKey, pawnCached = nil, nil, nil
    if ns.ForeverReset then ns.ForeverReset() end -- reaches ns.BisRankReset as well
end

-- A function that runs fn once, 0.2 s after the first call of a burst
function ns.Debounce(fn)
    local pending
    return function()
        if pending then return end
        pending = true
        ns.After("Timer WeightSources.lua:220", 0.2, function()
            pending = false
            fn()
        end)
    end
end

-- No forced tooltip rebuild here: GameTooltip:RefreshData() from addon code rebuilds Blizzard's
-- tooltip in our tainted execution (infoList, shouldRefreshData ...), also for unit tooltips in
-- combat. New scores show on the next refresh: item owners refresh their tooltip themselves
-- (UpdateTooltip every 0.2 s), others on the next hover.

-- Pawn and FLBiS announce their own changes. Collapse bursts to one reset per 0.2 s. Checked against
-- the wanted source: a change that makes the addon unusable (scale deleted, API gone) moves the
-- effective source to mUI, and the cached weights must be reset then too.
local function Watcher(source, after)
    return ns.Debounce(function()
        if ns.WantedWeightSource() ~= source then return end
        ns.WeightsChanged()
        if after then after() end
    end)
end

ns:On("PLAYER_LOGIN", "WeightSources.lua:243", function()
    if PawnResetTooltips then
        ns.Hook("Hook WeightSources.lua:245", "PawnResetTooltips", Watcher("pawn"))
    end
    if FLBiSReady() and ForeverLevelingBiS_API.OnChanged then
        pcall(ForeverLevelingBiS_API.OnChanged, Watcher("flbis"))
    end
end)
