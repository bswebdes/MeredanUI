-- Forever weight profiles: editable copies of the default stat weights (ForeverWeights.lua).
-- A profile holds one weight table per talent tree (1-3, plus "bear" for druids).
-- Saved account-wide in ns.root.weightProfiles[CLASS] = { nextId = n, list = { profile, ... } },
-- created on the first write. The chosen profile is saved per character in ns.char.weightProfile.
-- Another character may delete a profile this one has chosen: Selected() then returns nil and
-- Trees() falls back to the defaults. The defaults are never modified; profiles are deep copies.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end

-- Stat keys the editor shows, in display order
ns.WEIGHT_KEYS = {
    "str", "agi", "sta", "int", "spi", "ap", "rap", "feral", "sp", "heal",
    "arcane", "fire", "frost", "holy", "nature", "shadow",
    "hit", "crit", "haste", "exp", "arp", "spellpen",
    "def", "dodge", "parry", "block", "blockvalue", "armor", "mp5",
    "mhdps", "ohdps", "rangeddps", "wskill",
}

-- Text from an edit box to a weight. Comma or dot as decimal mark, "" is 0, invalid text is nil.
function ns.ParseWeight(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub(",", ".")
    if text == "" then return 0 end
    if not (text:match("^[+-]?%d+%.?%d*$") or text:match("^[+-]?%.%d+$")) then return nil end
    return tonumber(text)
end

local WeightProfiles = {}
ns.WeightProfiles = WeightProfiles

local function DeepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = DeepCopy(v) end
    return copy
end

local function PlayerClass()
    return (select(2, UnitClass("player")))
end

local function Changed()
    if ns.WeightsChanged then ns.WeightsChanged() end
end

-- Class store, or nil when it does not exist (or the saved variables are not loaded yet)
local function Store(class)
    local all = ns.root and ns.root.weightProfiles
    return all and all[class]
end

-- Class store, created when missing. nil before the saved variables exist.
local function StoreForWrite(class)
    if not ns.root then return nil end
    ns.root.weightProfiles = ns.root.weightProfiles or {}
    local all = ns.root.weightProfiles
    all[class] = all[class] or { nextId = 1, list = {} }
    return all[class]
end

-- Profiles in creation order. pairs tolerates holes left by an outside edit.
local function Sorted(store)
    local out = {}
    if store and store.list then
        for _, profile in pairs(store.list) do out[#out + 1] = profile end
        table.sort(out, function(a, b) return a.id < b.id end)
    end
    return out
end

-- Called on every tooltip (Selected, Get, Trees): walks the list without building a sorted copy
local function Find(class, id)
    local store = Store(class)
    if not (store and store.list) then return end
    for _, profile in pairs(store.list) do
        if profile.id == id then return profile end
    end
end

local function Add(class, name, trees)
    local store = StoreForWrite(class)
    if not store then return nil end
    local id = store.nextId or 1
    for _, profile in ipairs(Sorted(store)) do
        if profile.id >= id then id = profile.id + 1 end
    end
    store.nextId = id + 1
    store.list = Sorted(store)
    store.list[#store.list + 1] = { id = id, name = name, trees = trees }
    Changed()
    return id
end

function WeightProfiles.List(class)
    local out = {}
    for _, profile in ipairs(Sorted(Store(class))) do
        out[#out + 1] = { id = profile.id, name = profile.name }
    end
    return out
end

function WeightProfiles.Get(class, id)
    return Find(class, id)
end

function WeightProfiles.Create(class, name)
    local defaults = ns.FOREVER_WEIGHTS and ns.FOREVER_WEIGHTS[class]
    if not defaults then return nil end
    return Add(class, name, DeepCopy(defaults))
end

function WeightProfiles.Duplicate(class, id, name)
    local source = Find(class, id)
    if not source then return nil end
    return Add(class, name, DeepCopy(source.trees))
end

function WeightProfiles.Rename(class, id, name)
    local profile = Find(class, id)
    if not profile then return false end
    profile.name = name
    Changed()
    return true
end

function WeightProfiles.Selected()
    local id = ns.char and ns.char.weightProfile
    if id and Find(PlayerClass(), id) then return id end
    return nil
end

function WeightProfiles.Select(id)
    if not ns.char then return end
    ns.char.weightProfile = id
    Changed()
end

function WeightProfiles.Delete(class, id)
    local store = Store(class)
    if not store or not Find(class, id) then return false end
    local kept = {}
    for _, profile in ipairs(Sorted(store)) do
        if profile.id ~= id then kept[#kept + 1] = profile end
    end
    store.list = kept
    if ns.char and ns.char.weightProfile == id and class == PlayerClass() then
        ns.char.weightProfile = nil
    end
    Changed()
    return true
end

function WeightProfiles.SetWeight(class, id, tree, key, value)
    local profile = Find(class, id)
    local weights = profile and profile.trees[tree]
    if not weights or type(key) ~= "string" then return false end
    if value ~= nil and type(value) ~= "number" then return false end
    weights[key] = (value ~= nil and value ~= 0) and value or nil
    Changed()
    return true
end

-- Writes changes[tree][key] = value together, with one Changed() call. All of it is checked first:
-- with anything invalid nothing is written and the result is false. 0 removes the key, as in SetWeight.
function WeightProfiles.SetWeights(class, id, changes)
    local profile = Find(class, id)
    if not profile or type(changes) ~= "table" then return false end
    for at, weights in pairs(changes) do
        if type(weights) ~= "table" or not profile.trees[at] then return false end
        for key, value in pairs(weights) do
            if type(key) ~= "string" or type(value) ~= "number" then return false end
        end
    end
    local wrote = false
    for at, weights in pairs(changes) do
        for key, value in pairs(weights) do
            profile.trees[at][key] = value ~= 0 and value or nil
            wrote = true
        end
    end
    if wrote then Changed() end
    return true
end

function WeightProfiles.ResetTree(class, id, tree)
    local profile = Find(class, id)
    local defaults = ns.FOREVER_WEIGHTS and ns.FOREVER_WEIGHTS[class]
    if not profile or not defaults or not defaults[tree] then return false end
    profile.trees[tree] = DeepCopy(defaults[tree])
    Changed()
    return true
end

-- Weight trees for scoring: the chosen profile, else the defaults
function WeightProfiles.Trees(class)
    if class == PlayerClass() then
        local id = WeightProfiles.Selected()
        local profile = id and Find(class, id)
        if profile then return profile.trees end
    end
    return ns.FOREVER_WEIGHTS and ns.FOREVER_WEIGHTS[class]
end
