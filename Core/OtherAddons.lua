-- Other addons for the same job as an mUI module. Areas where the player picks mUI or the
-- other addon; the other addon always wins while it is enabled, so nothing ever shows twice:
--   nameplates  -> mUI nameplates      (ns.db.nameplates)
--   bags        -> mUI bags/bank/guild bank (ns.db.bags)
--   bossmods    -> mUI boss timers     (ns.db.bossMods)
--   meter       -> mUI damage meter    (ns.db.damageMeter)
--   actionbars  -> mUI action bars + micro menu (ns.db.actionBarModule)
--   map         -> mUI world map      (ns.db.mapWindow; with OpenMap also both: ns.db.mapOpenMap)
--   professions -> mUI profession window (ns.db.professionWindow)
-- Picking mUI disables the other addon for this character and reloads; picking the addon just
-- remembers the answer (the mUI module is already off). Asked in the setup (step "Other addons") or
-- once in a dialog when a new one shows up.
-- Detection works at file load already (enable state), not only after the other addon has loaded.
local _, ns = ...
local L = ns.L

ns.OTHER_ADDON_AREAS = {
    { id = "nameplates", module = "Nameplates", key = "nameplates", label = L["Nameplates"],
        addons = { "Plater", "Platynator", "Kui_Nameplates", "TidyPlates_ThreatPlates" } },
    { id = "bags", module = "Bags", key = "bags", label = L["Bags & bank"],
        addons = { "Bagnon", "BetterBags", "AdiBags", "ArkInventory", "Baganator" } },
    -- not asked on Forever: mUI has no boss timers there (no encounter timeline), choosing mUI would
    -- leave the player without any
    { id = "bossmods", module = "BossMods", key = "bossMods", label = L["Boss timers"], retailOnly = true,
        addons = { "DBM-Core", "BigWigs" } },
    { id = "meter", module = "Combat", key = "damageMeter", label = L["Damage meter"],
        addons = { "Details", "Skada", "Recount" } },
    { id = "actionbars", module = "ActionBars", key = "actionBarModule", label = L["Action bars"],
        addons = { "Bartender4", "Dominos" } },
    -- only addons that take over or rework the world map; terrain overlays etc. live alongside ours
    { id = "map", module = "Map", key = "mapWindow", label = L["Map"],
        addons = { "OpenMap", "Mapster", "Leatrix_Maps" } },
    -- both take over Blizzard's ProfessionsFrame: running together breaks its recipe form
    { id = "professions", module = "Professions", key = "professionWindow", label = L["Professions"],
        addons = { "Skillet" } },
}

local AREA_BY_KEY = {}
for _, area in ipairs(ns.OTHER_ADDON_AREAS) do AREA_BY_KEY[area.key] = area end

-- The AddOn API wants the player GUID (like Blizzard's addon list): a name doesn't match any
-- character in Forever (first + last name), so the "all characters" state was read instead.
local function Character() return UnitGUID("player") end

-- Enabled for this character and able to load (or already loaded)
local function Active(name)
    if not C_AddOns.DoesAddOnExist(name) then return false end
    if C_AddOns.IsAddOnLoaded(name) then return true end
    -- after login every enabled non-LoD addon is loaded: not loaded = off for this character
    if IsLoggedIn() and not C_AddOns.IsAddOnLoadOnDemand(name) then return false end
    if C_AddOns.GetAddOnEnableState(name, Character()) == 0 then return false end
    if C_AddOns.IsAddOnLoadOnDemand(name) then return false end
    return (C_AddOns.IsAddOnLoadable(name, Character())) == true
end

local function Title(name)
    local title = C_AddOns.GetAddOnTitle(name)
    title = title and title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "") or name
    title = strtrim(title)
    if name == "DBM-Core" then return "DBM" end
    if name == "Kui_Nameplates" then return "KuiNameplates" end
    if name == "TidyPlates_ThreatPlates" then return "Threat Plates" end
    return title ~= "" and title or name
end
ns.OtherAddonTitle = Title

-- First active other addon of an area (folder name) or nil
function ns.OtherAddonFor(areaOrKey)
    local area = AREA_BY_KEY[areaOrKey]
    if not area then
        for _, a in ipairs(ns.OTHER_ADDON_AREAS) do if a.id == areaOrKey then area = a end end
    end
    if not area then return nil end
    for _, name in ipairs(area.addons) do
        if Active(name) then return name end
    end
    return nil
end

-- OpenMap inside mUI's map (ns.db.mapOpenMap): mUI's map window stays, OpenMap's map (Blizzard's
-- WorldMapFrame) fills its map area (MeredanUI_Map/Map/WorldMap.lua). Possible while OpenMap is the only
-- active map addon and lets other addons place its window (OpenMapAPI version 6: HoldWindow).
function ns.CanHostOpenMap()
    for _, name in ipairs(AREA_BY_KEY.mapWindow.addons) do
        if name ~= "OpenMap" and Active(name) then return false end
    end
    return Active("OpenMap") and type(OpenMapAPI) == "table" and type(OpenMapAPI.HoldWindow) == "function"
end

function ns.MapHostsOpenMap()
    return ns.db ~= nil and ns.db.mapOpenMap == true and ns.CanHostOpenMap()
end

-- mUI module for key on? Own switch on, its module addon loaded and no other addon for the job.
function ns.ModuleOn(key)
    if not ns.db or ns.db[key] == false then return false end
    local area = AREA_BY_KEY[key]
    if area and area.module and not ns.ModuleLoaded(area.module) then return false end
    if key == "mapWindow" and ns.MapHostsOpenMap() then return true end
    return area == nil or ns.OtherAddonFor(key) == nil
end

-- Areas with an active other addon: { area, addon } in list order
function ns.OtherAddonsFound()
    local found = {}
    for _, area in ipairs(ns.OTHER_ADDON_AREAS) do
        -- the matching mUI module is switched off: nothing to choose, the other addon does the job
        local name = not (area.retailOnly and ns.IS_FOREVER)
            and (not area.module or ns.ModuleLoaded(area.module)) and ns.OtherAddonFor(area.id)
        if name then found[#found + 1] = { area = area, addon = name } end
    end
    return found
end

-- Remember the answer per character and addon (so the dialog asks only once)
local function Remember(name, choice)
    ns.char.otherAddons = ns.char.otherAddons or {}
    ns.char.otherAddons[name] = choice
end

-- choice "mui": disable all other addons of the area for this character (reload needed, returns true)
function ns.ChooseOtherAddon(areaID, choice)
    for _, area in ipairs(ns.OTHER_ADDON_AREAS) do
        if area.id == areaID then
            local changed = false
            for _, name in ipairs(area.addons) do
                if Active(name) then
                    Remember(name, choice)
                    if choice == "mui" then
                        C_AddOns.DisableAddOn(name, Character())
                        changed = true
                    end
                end
            end
            if choice == "mui" and ns.db[area.key] == false then ns.db[area.key] = nil end
            if area.id == "map" then ns.db.mapOpenMap = nil end
            return changed
        end
    end
    return false
end

-- Map area, third choice: OpenMap inside mUI's map (on) or back to OpenMap alone (off). Reload needed.
-- Remembered as "addon" for OpenMap: OpenMap stays on, so the login dialog doesn't ask again.
function ns.SetMapHostsOpenMap(on)
    ns.db.mapOpenMap = on and true or nil
    if on then
        if ns.db.mapWindow == false then ns.db.mapWindow = nil end
        Remember("OpenMap", "addon")
    end
end

-- At login: integration modules follow their addons, then everything new goes into one window
-- ("New addons found", Config/Setup.lua). After the setup only: before it, its step asks.
ns:On("PLAYER_LOGIN", "OtherAddons.lua:155", function()
    ns.After("Timer OtherAddons.lua:156", 4, function()
        local modules = ns.SyncIntegrationModules and ns.SyncIntegrationModules() or {}
        if not ns.char or not ns.char.setupDone then return end
        local asked = ns.char.otherAddons or {}
        local entries = {}
        for _, entry in ipairs(ns.OtherAddonsFound()) do
            -- "hint": answered back when bar addons were only hinted at - ask properly now
            if not asked[entry.addon] or asked[entry.addon] == "hint" then entries[#entries + 1] = entry end
        end
        if ns.ShowFoundAddons then ns.ShowFoundAddons(entries, modules) end
    end)
end)
