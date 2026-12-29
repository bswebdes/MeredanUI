-- MeredanUI core: flavor detection, secret-safe helpers, events, SavedVariables, slash commands.
local ADDON_NAME, ns = ...
local L = ns.L

-------------------------------------------------------------------------------
--  Flavor: Retail (Midnight) and WoW Forever share the Mainline API.
--  Forever reports WOW_PROJECT_ID 18 (WOW_PROJECT_CAMELOT). Prefer checking for API
--  existence over branching on the project ID.
-------------------------------------------------------------------------------
ns.IS_FOREVER = WOW_PROJECT_ID == (WOW_PROJECT_CAMELOT or 18)
ns.IS_RETAIL = WOW_PROJECT_ID == WOW_PROJECT_MAINLINE

local version = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or ""
ns.VERSION = version:find("^@") and "dev" or version

-------------------------------------------------------------------------------
--  Base + modules: every area (bags, map, chat ...) becomes its own addon folder MeredanUI_<Area>
--  that can be switched off in the addon list. mUI's own modules share this namespace through the
--  handle below - it is internal, not an API for other addons. Each module registers itself while
--  its files load; code outside a module asks ns.ModuleLoaded(area) before touching its parts.
-------------------------------------------------------------------------------
_G.MeredanUI_NS = ns
ns.loadedModules = {}
function ns.RegisterModule(area)
    ns.loadedModules[area] = true
end
function ns.ModuleLoaded(area)
    return ns.loadedModules[area] == true
end

-------------------------------------------------------------------------------
--  Every way mUI code gets run carries a name (file:line), so the stutter recorder (module mUI Dev)
--  and /mui perf can say which part ran in a slow frame: event handlers (ns:On), timers, frame
--  scripts, hooks (ns.PerfProbe, Perf.lua). Without a measurement a one-shot timer gets the bare
--  function; everything long-lived is always wrapped (one flag check per call).
--  Coverage: time in measured code, counted once at the outermost level (probes nest). The
--  recorder compares it with the profiler's time for mUI: what is left is code nothing names yet.
-------------------------------------------------------------------------------
local probeDepth, covered = 0, 0
function ns.ProbeEnter() probeDepth = probeDepth + 1 end
function ns.ProbeLeave(ms)
    probeDepth = probeDepth - 1
    if probeDepth <= 0 then
        probeDepth, covered = 0, covered + ms
        return true -- outermost
    end
end
-- per frame (recorder): measured time since the last call; also heals the depth after an error
function ns.TakeCovered()
    local value = covered
    covered, probeDepth = 0, 0
    return value
end

local function Probed(label, fn)
    if type(fn) ~= "function" or not ns.PerfProbe then return fn end
    return ns.PerfProbe(label, fn)
end
-- OnEvent: one name per event (made once, then cached)
local function ProbedOnEvent(label, fn)
    if type(fn) ~= "function" or not ns.PerfProbe then return fn end
    local byEvent = {}
    return function(self, event, ...)
        local probe = byEvent[event]
        if not probe then
            probe = ns.PerfProbe(label .. " " .. tostring(event), fn)
            byEvent[event] = probe
        end
        return probe(self, event, ...)
    end
end
ns.ProbedOnEvent = ProbedOnEvent
function ns.After(label, delay, fn)
    if ns.ProbesOn and ns.ProbesOn() then fn = Probed(label, fn) end
    return C_Timer.After(delay, fn)
end
function ns.NewTimer(label, delay, fn)
    if ns.ProbesOn and ns.ProbesOn() then fn = Probed(label, fn) end
    return C_Timer.NewTimer(delay, fn)
end
function ns.NewTicker(label, interval, fn, iterations)
    return C_Timer.NewTicker(interval, Probed(label, fn), iterations)
end
function ns.SetOnUpdate(frame, label, fn) frame:SetScript("OnUpdate", Probed(label, fn)) end
function ns.HookOnUpdate(frame, label, fn) frame:HookScript("OnUpdate", Probed(label, fn)) end
function ns.SetScript(frame, script, label, fn)
    frame:SetScript(script, script == "OnEvent" and ProbedOnEvent(label, fn) or Probed(label, fn))
end
function ns.HookScript(frame, script, label, fn)
    frame:HookScript(script, script == "OnEvent" and ProbedOnEvent(label, fn) or Probed(label, fn))
end
-- hooksecurefunc("Name", fn) or hooksecurefunc(table, "Name", fn)
function ns.Hook(label, a, b, c)
    if c ~= nil then return hooksecurefunc(a, b, Probed(label .. " " .. tostring(b), c)) end
    return hooksecurefunc(a, Probed(label .. " " .. tostring(a), b))
end
-- Addon folder of a module, nil while the area still lives inside this addon
function ns.ModuleAddon(area)
    local name = ADDON_NAME .. "_" .. area
    return C_AddOns.DoesAddOnExist and C_AddOns.DoesAddOnExist(name) and name or nil
end
-- mUI's modules in the order of the settings page: area, name (Config/Options.lua > Modules) and, for an
-- integration, the addon it needs
ns.MODULE_AREAS = {
    { "UnitFrames", "Unit frames" }, { "Nameplates", "Nameplates" }, { "ActionBars", "Action bars" },
    { "Combat", "Combat" }, { "BossMods", "Boss timers" }, { "Toasts", "Alerts" }, { "Minimap", "Minimap & info bar" }, { "Chat", "Chat" },
    { "Tooltip", "Tooltip" }, { "Bags", "Bags & bank" }, { "Loot", "Loot" }, { "Upgrades", "Upgrades" },
    { "Map", "Map" }, { "Quests", "Quests" }, { "NPC", "NPC windows" }, { "Professions", "Professions" },
    { "Character", "Character" }, { "Spellbook", "Spellbook & talents" },
    { "AuctionHouse", "Auction house" }, { "Skins", "Skins" }, { "Questie", "Questie", "Questie" }, { "RareScanner", "RareScanner", "RareScanner" }, { "Bagnon", "Bagnon", "Bagnon" },
    { "Details", "Details!", "Details" }, { "Plater", "Plater", "Plater" }, { "Immersion", "Immersion", "Immersion" },
    { "RestedXP", "RestedXP", "RXPGuides" },
    { "Themes", "Themes" }, { "Extras", "Extras" }, { "Dev", "Developer tools" },
}
-- Module addon switched on for this character (true while the area still lives in the base)
function ns.ModuleEnabled(area)
    local name = ns.ModuleAddon(area)
    if not name then return true end
    return C_AddOns.GetAddOnEnableState(name, UnitGUID("player")) > Enum.AddOnEnableState.None
end
-- Switch a module addon for this character, like its checkbox in the addon list (takes effect after
-- a reload)
function ns.SetModuleEnabled(area, on)
    local name = ns.ModuleAddon(area)
    if not name then return end
    if on then C_AddOns.EnableAddOn(name, UnitGUID("player")) else C_AddOns.DisableAddOn(name, UnitGUID("player")) end
end

-- Integration modules follow their addon in the addon list: unticked while the addon is missing or
-- off, ticked again once it is back. Only boxes mUI unticked itself come back (ns.root.autoOffModules);
-- a box the player unticked stays off. Takes effect after the next reload (login: Core/OtherAddons.lua, setup end).
function ns.SyncIntegrationModules()
    if not (ns.root and C_AddOns.DoesAddOnExist) then return {} end
    local auto = ns.root.autoOffModules or {}
    ns.root.autoOffModules = auto
    local char = UnitGUID("player")
    local found = {}
    for _, entry in ipairs(ns.MODULE_AREAS) do
        local area, label, addon = entry[1], entry[2], entry[3]
        if addon and ns.ModuleAddon(area) then
            local present = C_AddOns.DoesAddOnExist(addon)
                and C_AddOns.GetAddOnEnableState(addon, char) > Enum.AddOnEnableState.None
            local on = ns.ModuleEnabled(area)
            if not present and on then
                ns.SetModuleEnabled(area, false)
                auto[area] = true
            elseif present and not on and auto[area] then
                ns.SetModuleEnabled(area, true)
                auto[area] = nil
                found[#found + 1] = label
            elseif present and on then
                auto[area] = nil
            end
        end
    end
    return found -- names of integrations switched on again (shown in "New addons found")
end

-- Half-finished update (old module folders next to a new base or the other way round): the parts
-- don't fit together, errors would follow. One warning per login names the modules (ElvUI does
-- the same for its folders).
local function CheckModuleVersions()
    if ns.VERSION == "dev" then return end
    local stale = {}
    for area in pairs(ns.loadedModules) do
        local name = ns.ModuleAddon(area)
        local v = name and C_AddOns.GetAddOnMetadata(name, "Version")
        if v and v ~= "" and v ~= ns.VERSION then stale[#stale + 1] = ("%s (%s)"):format(name, v) end
    end
    if #stale == 0 then return end
    table.sort(stale)
    ns.Print(L["Some mUI modules don't match mUI %s: %s. Please update mUI completely (all folders), then restart the game."],
        ns.VERSION, table.concat(stale, ", "))
end

-------------------------------------------------------------------------------
--  Secret values: ALWAYS test for secrets first - even `v == nil` on a secret
--  throws. Only pass secrets through to Blizzard widgets.
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end
ns.issecretvalue = issecretvalue

-- Value is readable (not a secret, not nil).
function ns.Readable(v)
    return not issecretvalue(v) and v ~= nil
end

-- Value, or nil if secret.
function ns.Plain(v)
    if not issecretvalue(v) then return v end
end

-------------------------------------------------------------------------------
--  Output
-------------------------------------------------------------------------------
-- Chat brand "mUI": "m" light (#e9e6dd), "UI" in Surf Green (#8ecbb4);
-- only the login greeting shows the full name "MeredanUI".
local BRAND_SHORT = "|cffe9e6ddm|r|cff8ecbb4UI|r"
local BRAND_LONG = "|cffe9e6ddMeredan|r|cff8ecbb4UI|r"
local PREFIX = BRAND_SHORT .. ": "

function ns.Print(fmt, ...)
    local text = select("#", ...) > 0 and fmt:format(...) or fmt
    print(PREFIX .. text)
    if DevLog then DevLog(ADDON_NAME, text) end -- dev helper (workspace addon DevLog), no-op otherwise
end

function ns.Debug(fmt, ...)
    if ns.db and ns.db.debug then ns.Print("|cff888888" .. fmt .. "|r", ...) end
end

-------------------------------------------------------------------------------
--  Events: ns:On("EVENT", function(event, ...) end)
-------------------------------------------------------------------------------
local handlers = {}
-- Each handler is isolated: an error goes to the error handler (BugSack) and the remaining
-- handlers still run (otherwise one error breaks the whole login chain).
local SafeCall = securecallfunction or function(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
end
local labels = {} -- [event][handler] = "EVENT file:line" (ns:On with a label)
local function Label(event, fn)
    local names = labels[event]
    return names and names[fn] or event
end
local eventFrame = CreateFrame("Frame")

-- Start-up: load time per addon (from the previous addon's ADDON_LOADED to this one's, so the time
-- of its files) and every PLAYER_LOGIN / first PLAYER_ENTERING_WORLD handler. Always on: these
-- events come once. The recorder (module mUI Dev) saves it.
-- Behind the first loading screen everything mUI runs is timed (loading): every event handler, probe,
-- hook and timer by name, the outermost time summed (loadingTotal), and a timeline of the phases
-- (marks: ms since the base started). Ends with the first LOADING_SCREEN_DISABLED.
ns.startup = { addons = {}, login = {}, loading = {}, loadingTotal = 0, marks = {} }
local lastLoaded = debugprofilestop() -- the base starts here (its locales before are tiny)
local loadStart = lastLoaded
local capturing = true
function ns.LoadingCapture() return capturing end
local function Mark(label)
    local marks = ns.startup.marks
    marks[#marks + 1] = { label, debugprofilestop() - loadStart }
end
function ns.LoadingRecord(label, ms, outer)
    local entry = ns.startup.loading[label]
    if not entry then
        entry = { 0, 0 }
        ns.startup.loading[label] = entry
    end
    entry[1], entry[2] = entry[1] + ms, entry[2] + 1
    if outer then ns.startup.loadingTotal = ns.startup.loadingTotal + ms end
end
local loadFrame = CreateFrame("Frame")
loadFrame:RegisterEvent("ADDON_LOADED")
loadFrame:RegisterEvent("PLAYER_LOGIN")
loadFrame:RegisterEvent("LOADING_SCREEN_DISABLED")
loadFrame:SetScript("OnEvent", function(self, event, name)
    local now = debugprofilestop()
    if event == "PLAYER_LOGIN" then return Mark("PLAYER_LOGIN") end
    if event == "LOADING_SCREEN_DISABLED" then
        Mark("loading screen off")
        capturing = false
        if ns.EndLoadingCapture then ns.EndLoadingCapture() end
        self:UnregisterEvent("LOADING_SCREEN_DISABLED")
        ns.startup.done = true
        return
    end
    local list = ns.startup.addons
    if #list < 200 then list[#list + 1] = { name, now - lastLoaded } end
    lastLoaded = now
    if capturing and type(name) == "string" and (name == ADDON_NAME or name:find("^" .. ADDON_NAME .. "_")) then
        Mark(name)
    end
end)
local startupEvents = { PLAYER_LOGIN = true, PLAYER_ENTERING_WORLD = true }

local function Dispatch(_, event, ...)
    local list = handlers[event]
    if not list then return end
    if startupEvents[event] then
        startupEvents[event] = nil
        Mark(event .. " handlers")
        for i = 1, #list do
            ns.ProbeEnter()
            local start = debugprofilestop()
            SafeCall(list[i], event, ...)
            local ms = debugprofilestop() - start
            local login = ns.startup.login
            login[#login + 1] = { Label(event, list[i]), ms }
            ns.LoadingRecord(Label(event, list[i]), ms, ns.ProbeLeave(ms))
        end
        Mark(event .. " handlers done")
        return
    end
    if capturing then
        for i = 1, #list do
            ns.ProbeEnter()
            local start = debugprofilestop()
            SafeCall(list[i], event, ...)
            local ms = debugprofilestop() - start
            ns.LoadingRecord(Label(event, list[i]), ms, ns.ProbeLeave(ms))
        end
        return
    end
    for i = 1, #list do SafeCall(list[i], event, ...) end
end
eventFrame:SetScript("OnEvent", Dispatch)

-- Measurement (/mui perf, Core/Perf.lua): while a sink is set the dispatcher is swapped for a
-- timed one; otherwise there is no extra cost at all.
-- Each handler is timed on its own and named "EVENT file:line" (or just the event).
local eventSink
local function DispatchTimed(frame, event, ...)
    local list = handlers[event]
    if not list then return end
    if startupEvents[event] then return Dispatch(frame, event, ...) end
    for i = 1, #list do
        local fn = list[i]
        ns.ProbeEnter()
        local start, startKB = debugprofilestop(), collectgarbage("count")
        SafeCall(fn, event, ...)
        local ms = debugprofilestop() - start
        ns.ProbeLeave(ms)
        eventSink(Label(event, fn), ms, collectgarbage("count") - startKB)
    end
end
function ns.SetEventSink(sink)
    eventSink = sink
    eventFrame:SetScript("OnEvent", sink and DispatchTimed or Dispatch)
end
function ns.GetEventSink() return eventSink end
-- set by the stutter recorder (module mUI Dev): /mui perf hands the dispatcher back to it when done
ns.recorderEventSink = nil

-- ns:On(event, fn) or ns:On(event, "file:line", fn)
function ns:On(event, label, fn)
    if fn == nil then
        fn = label
    else
        labels[event] = labels[event] or {}
        labels[event][fn] = event .. " " .. label
    end
    if not handlers[event] then
        -- events differ between Retail and Forever: an unknown one would throw and abort the calling file
        if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then
            if ns.Debug then ns.Debug("unknown event %s", event) end
            return
        end
        handlers[event] = {}
        eventFrame:RegisterEvent(event)
    end
    table.insert(handlers[event], fn)
end

function ns:Off(event)
    handlers[event] = nil
    eventFrame:UnregisterEvent(event)
end

-- "Quests changed": QUEST_LOG_UPDATE comes in bursts (every kill, loot, objective). Subscribers
-- run once per burst, 0.2 s after the first event.
local questSubscribers, questPending = {}, false
-- ns.OnQuestsChanged(fn) or ns.OnQuestsChanged("file:line", fn)
function ns.OnQuestsChanged(label, fn)
    if fn == nil then fn = label else fn = Probed("Quests changed " .. label, fn) end
    if #questSubscribers == 0 then
        ns:On("QUEST_LOG_UPDATE", "Core.lua:367", function()
            if questPending then return end
            questPending = true
            ns.After("Timer Core.lua:370", 0.2, function()
                questPending = false
                for i = 1, #questSubscribers do SafeCall(questSubscribers[i]) end
            end)
        end)
    end
    questSubscribers[#questSubscribers + 1] = fn
end

-- Is another addon for the same job loaded? Returns its folder name (first loaded from the
-- list) or nil. Names must match the AddOns folder exactly.
function ns.OtherAddon(names)
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded
    if not loaded then return end
    for _, name in ipairs(names) do
        if loaded(name) then return name end
    end
end

-- Auction house addons: if one is loaded, the mUI auction house stays off entirely (no skin, no hooks).
ns.AUCTION_ADDONS = { "Auctionator", "TradeSkillMaster", "Auc-Advanced", "AuctionFaster", "aux-addon" }
-- Mail addons hook Blizzard's mail frame - ours would cover them
ns.MAIL_ADDONS = { "Postal", "TradeSkillMaster", "MailLogger" }
-- Gossip/quest addons replace Blizzard's NPC dialog - ours would open on top of theirs
ns.NPC_ADDONS = { "Immersion" }

-- Run outside combat (immediately or on PLAYER_REGEN_ENABLED).
local afterCombat = {}
-- Tooltip postcall that marks its lines as mUI's own: lines other addons add afterwards (e.g.
-- Questie) get a divider above them (Tooltip.lua)
function ns.AddTooltipPostCall(kind, fn)
    TooltipDataProcessor.AddTooltipPostCall(kind, function(tooltip, ...)
        tooltip.muiAdding = true
        fn(tooltip, ...)
        tooltip.muiAdding = nil
    end)
end

-- Writers of mUI's own tooltip lines (auction price, wishlist, characters, trainer advice). They
-- run in registration order inside one mUI post-call (ns.WriteTooltipLines, Tooltip/Section.lua)
-- and write to the tooltip's section, which goes into the tooltip in one piece.
-- kind: an Enum.TooltipDataType value or TooltipDataProcessor.AllTypes; fn(tooltip, data).
ns.tooltipLineWriters = {}
function ns.AddTooltipLines(kind, fn)
    local writers = ns.tooltipLineWriters
    writers[#writers + 1] = { kind = kind, fn = fn }
end

function ns.AfterCombat(fn)
    if not InCombatLockdown() then return fn() end
    table.insert(afterCombat, fn)
end
ns:On("PLAYER_REGEN_ENABLED", "Core.lua:422", function()
    local queue = afterCombat
    afterCombat = {}
    -- each on its own: one failing callback (a module or a plugin) must not drop the rest
    for i = 1, #queue do xpcall(queue[i], geterrorhandler()) end
end)

-- Keep Blizzard frames where mUI wants them, without hooking them. A SetPoint/SetParent/Layout hook
-- runs mUI code inside Blizzard's own pass (Edit Mode layout, vehicle bar switch) and taints the rest
-- of it (StanceBar:SetClampRectInsets blocked, #30). Instead: after the events on which Blizzard moves
-- frames, plus a cheap 1 s check, each entry is restored in mUI's own execution (out of combat).
-- check() returns true while the frame is still placed right; apply() restores it.
local keepers = {}
local keepPending
local function RunKeepers()
    keepPending = nil
    if InCombatLockdown() then return end
    for _, k in ipairs(keepers) do
        if not k.check() then k.apply() end
    end
end
local function QueueKeepers()
    if keepPending then return end
    keepPending = true
    ns.After("Timer Core.lua:446", 0, RunKeepers) -- next frame: Blizzard's handler has finished
end
local KEEP_EVENTS = {
    "PLAYER_ENTERING_WORLD", "EDIT_MODE_LAYOUTS_UPDATED", "PLAYER_REGEN_ENABLED",
    "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_POSSESS_BAR", "UPDATE_BONUS_ACTIONBAR",
    "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE", "PET_BATTLE_CLOSE", "PLAYER_LEVEL_UP", "DISPLAY_SIZE_CHANGED",
}
local keepTicker
function ns.KeepPlaced(check, apply)
    keepers[#keepers + 1] = { check = check, apply = apply }
    if not keepTicker then
        for _, event in ipairs(KEEP_EVENTS) do ns:On(event, "Core.lua:457", QueueKeepers) end -- skips unknown events
        if EventRegistry then EventRegistry:RegisterCallback("EditMode.Exit", QueueKeepers, keepers) end
        keepTicker = ns.NewTicker("Timer Core.lua:459", 1, RunKeepers)
    end
    if not InCombatLockdown() then apply() end
end

-- True if frame's first anchor is exactly (point, relativeTo, relativePoint, x, y)
function ns.IsAnchored(frame, point, relativeTo, relativePoint, x, y)
    if frame:GetNumPoints() ~= 1 then return false end
    local p, rel, rp, px, py = frame:GetPoint(1)
    return p == point and rel == relativeTo and rp == relativePoint
        and math.abs((px or 0) - (x or 0)) < 0.01 and math.abs((py or 0) - (y or 0)) < 0.01
end

-------------------------------------------------------------------------------
--  SavedVariables (account-wide) with profiles:
--    MeredanUIDB.profiles[name] = settings (DEFAULTS), ns.db = active profile
--    MeredanUIDB.chars["First Last - Realm"] = { profile, setupDone, specAuto, specProfiles }
--    New characters get their own profile named after them (see ADDON_LOADED).
--    MeredanUIDB.newCharProfile = profile for newly logged-in characters (optional)
--  Missing defaults are filled in on load. Profiles.lua manages profiles. The layout
--  (Core/Layouts.lua) is remembered per character and profile (char.layouts[profile]), with the
--  profile's ns.db.layout as start value.
-------------------------------------------------------------------------------
ns.DEFAULT_PROFILE = "Standard"
-- One built-in profile (cannot be deleted/renamed); the role lives in the layout.
ns.BUILTIN_PROFILES = { ns.DEFAULT_PROFILE }
ns.DEFAULT_LAYOUT = "melee" -- melee DPS: base of all layouts

-- Group frames: one set per group size (5, 10, 25, 40); parts take a spot of 9 (C = name)
local function GroupLayoutDefaults()
    return {
        spots = { missing = "TL", debuffs = "BL", hots = "BR", marker = "TR", tankcd = "T" },
        overlays = { crown = "TL", role = "TR" },
        crown = true, missingBuff = true, raidMarkShow = true, raidMark = "edge",
        nameSize = "standard", nameColor = "white", -- nameFormat: General's (ns.GroupLayoutDefault)
        healthSize = "standard", healthReplaces = true, -- healthText: by layout (ns.GroupLayoutDefault)
        hotStyle = "icon", hotSize = "standard", hotSpells = {}, -- [class .. index] = { off = true, color = { r, g, b } }
        debuffShow = "dispellable", debuffTypes = { Magic = true, Curse = true, Poison = true, Disease = true },
        debuffHideLong = false, debuffSize = "standard", debuffColour = true, -- debuffCount, debuffThick: by layout
        bossShow = true, bossPlace = "centre",
        targetBorder = true, targetThick = true, targetColor = { 0.56, 0.8, 0.71 },
        aggro = "notTanks", aggroThick = true, aggroWarn = true, hoverLighter = true,
        tankShow = false, tankIs = "auto", tankSize = "standard", tankSpells = {}, -- [spell key] = false when off
        mana = "all",
    }
end

local DEFAULTS = {
    debug = false,
    nameFormat = "first", -- names (Forever: first and last name): "first", "full", "firstInitial", "initialLast", "last"
    screenMargin = "medium", -- distance to the screen edge: "small" 15, "medium" 25, "large" 40 (Core/Style.lua)
    panelOpacity = "normal", -- opacity of all mUI backgrounds: "normal", "light", "transparent" (Core/Style.lua)
    fontSize = "medium", -- font size of all mUI texts: "small", "medium", "large" (Core/Style.lua)
    layout = "melee", -- Core/Layouts.lua; melee DPS is the base
    theme = "class", -- "class", "dark" or "green"
    frameMaterial = "iron", -- setting "Rahmen": "iron", "bronze", "class" or "air" (Core/Style.lua ns.Material)
    iconStyle = "3d", -- status and role icons: "3d" (rendered, colour baked in) or "flat" (white, tinted)
    roleIconTank = true, roleIconHealer = true, roleIconDamager = false, -- role icons on group frames
    -- displayFont: "cinzel" or "mui" for titles/headings; nil = account default (ns.DisplayFontChoice)
    minimapExtras = "always", -- texts (zone, clock, coordinates) and icons: "always" or "mouseover"
    friendBuffsTarget = "short", -- buffs on friendly targets: "off", "short" (up to 5 min), "all"
    friendBuffRowsTarget = 1, -- 8 per row, 1-4 rows
    frameSize = "medium", -- player + target (pet, target of target, focus scale along): "small", "medium", "large"
    bossSize = "medium",  -- boss frames: "small", "medium", "large"
    chatShortChannels = true, -- shorten channel names in chat ([G], [P], [1] ...)
    bagnonStyle = true,
    immersionStyle = true,    -- Immersion's talk box in the mUI look (Skins/Immersion.lua)
    detailsStyle = true,
    platerStyle = true,
    dbmStyle = true,
    bigwigsStyle = true,      -- BigWigs bar style and profile in the mUI look (BossMods/BigWigsSkin.lua)          -- DBM profile "MeredanUI" in the mUI look (BossMods/DBMSkin.lua)       -- Plater profile values in the mUI look (NamePlates/PlaterProfile.lua)      -- Details! in the mUI look (DamageMeter/DetailsSkin.lua)       -- Bagnon in the mUI look and spot (Bags/BagnonSkin.lua)
    barPortrait = false,      -- 3D model of player/target faint inside the health bar (UnitFrames/UnitFrames.lua)
    chatClassIcons = true,    -- class icon before names in guild, group, raid and whispers
    chatTimestamps = true,    -- plain timestamps (12:04) before chat lines
    chatFontSize = "medium",  -- chat font size: "small", "medium", "large" (Chat/ChatStyle.lua)
    chatFadeTime = 20,        -- seconds a new chat line stays fully visible: 20, 40, 60 (Chat/ChatStyle.lua)
    chatSecond = false,
    healthText = "value",      -- player/target health text: value, percent, both, max, off (UnitFrames.lua)
    powerText = "off",         -- player/target power text: off, value, percent
    powerTextColor = "white",  -- power text: white or power (colour of the bar)       -- second chat window bottom right with Trade + LFG (Chat/SecondChat.lua)
    chatBackground = 0,       -- chat background strength in % (0 = off, glass look; Chat/ChatStyle.lua, #57)
    chatSize = "medium",      -- main chat window size: "small", "medium", "large" (Chat/ChatStyle.lua)
    chatEmoji = true,         -- smileys and emojis as images in chat
    chatReputation = true,    -- reputation in chat with a bar instead of Blizzard's line
    chatMentionSound = true,  -- sound when your name/nickname is mentioned
    chatArrowKeys = true,     -- arrow keys move the cursor / recall sent lines without Alt (Chat/ChatExtras.lua)
    chatHoverTips = true,     -- tooltip when hovering item/spell/quest links in chat
    chatScrollKeys = true,    -- Ctrl+wheel: top/bottom, Shift+wheel: page
    chatInviteLinks = true,   -- "inv" in messages becomes a click-to-invite link
    chatSpamFilter = true,    -- same message from the same player in public channels only every 3 minutes
    chatLevels = true,        -- known levels after player names (not at max level)
    whisperManager = false,   -- BETA: one window for all whispers at the chat (Chat/Whispers.lua, #186)
    whisperList = "top",      -- whisper manager: conversations "top" (row) or "left" (column)
    whisperView = "chat",     -- whisper manager: history as "chat" lines or "messenger" (speech bubbles)
    whisperHideInChat = false, -- whisper manager: whispers only in its window, not in the chat
    whisperFontSize = "medium", -- whisper manager: "small", "medium", "large" (like the chat)
    whisperNames = "full",      -- whisper manager, names in the history: "full", "first", "initial", "initials"
    whisperTimestamps = true,   -- whisper manager: time before each line
    -- Tooltip: position "corner" (bottom right) or "cursor"; player lines individually
    tooltipAnchor = "corner",
    tooltipHideInCombat = false, -- hide in combat (Shift still shows it)
    tooltipCompareSwap = false, -- comparing: looked-at item beside, equipped one on the tooltip's spot (#179)
    tooltipItemLevel = true, tooltipMythic = true, tooltipTarget = true,
    tooltipClassIcon = true,     -- class icon in front of the level line
    tooltipClassification = true, -- "Rare" / "Elite" behind NPC names
    classAccent = false,         -- accent in muted class colour instead of Surf Green (reload)
    chatBubbles = true,          -- mUI-styled chat bubbles (Chat/ChatBubbles.lua)
    chatBubbleClassColor = true, -- class-colour line at the bottom of player bubbles
    emoteBar = "hidden",         -- emote bar (Chat/EmoteBar.lua): "always", "mouseover", "hidden"
    emoteBarEmotes = {},         -- [emote] = true/false; missing = default (ns.EMOTE_DEFAULTS)
    emoteBarVoiceEmotes = {},    -- same for the voice emotes (ns.VOICE_DEFAULTS)
    emoteBarVoice = false,       -- the bar shows the voice emotes right now
    tooltipAuraSource = true,    -- buff/debuff tooltip: "From: name"
    tooltipIDs = true,           -- IDs (spells, items, NPCs ...) at the bottom of the tooltip
    mplusChests = true,          -- M+ timer: time left for +3/+2
    mplusForces = "detail",      -- enemy forces: "detail" (percent + count, e.g. 62.47% 287/460) or "percent" (Blizzard)
    mplusSplits = true,          -- boss split times in the objective lines
    mplusMobTooltip = true,      -- enemy forces value of a mob in the tooltip
    mplusAutoKeystone = true,    -- insert keystone automatically at the pedestal
    mplusAutoGossip = true,      -- auto-select the only gossip option in the key dungeon
    mplusGroupKeys = true,       -- group keystones next to the Mythic+ window
    hideErrors = true,           -- red error messages + error speech off (Core/Quiet.lua)
    hideTalkingHead = true,
    combatAlert = true,          -- "+ Combat"/"- Combat" above screen center (Toasts/CombatAlert.lua)
    toastsGroupLoot = true,      -- toasts: roll results and group loot
    rollResultHold = 0,          -- roll result toasts: seconds after the mouse leaves, 0 = until closed (#52)
    spellRanks = true,           -- Forever: arrow + toast for outdated spell ranks on the bars
    trainerReminder = true,      -- Forever: toast on level-up when spells await at the trainer
    trainerAdvice = true,        -- Forever: leveling advice per spell rank (trainer, spellbook, level-up)
    lootRolls = true,            -- custom loot roll frames (Loot/LootRoll.lua)
    lootWindow = true,           -- custom loot window (Loot/LootWindow.lua)
    -- Automatic rolls (#168, Loot/AutoRoll.lua): Comfort, never on by itself (Core/Presets.lua)
    autoRoll = false,
    autoRollDelay = 3,           -- seconds of countdown in the roll window (0 = at once)
    autoRollDungeons = true, autoRollRaids = true, autoRollWorld = false,
    autoRollChat = true,         -- a chat line for each automatic roll
    autoRollUpgrade = "manual",  -- upgrade for you: "need", "greed" or "manual" (left to you)
    autoRollUpgradeMin = 0,      -- counts as upgrade from: any gain (0), +2 %, +5 %
    autoRollEmptySlot = true,    -- an item for an empty gear slot counts as upgrade
    autoRollWishlist = true, autoRollCollect = true, autoRollQuest = true, -- left to you
    autoRollRecipeAction = "manual", -- recipes you can learn: "need", "greed" or "manual" (left to you)
    autoRollUncommon = "greed", autoRollRare = "manual", autoRollEpic = "manual", -- greed/disenchant/pass/manual
    autoRollDisenchant = true,   -- greed becomes disenchant where possible
    autoRollBoP = false,         -- also bind on pickup (mUI confirms Blizzard's question)
    fastLoot = true,             -- loot instantly with auto-loot (Loot/FastLoot.lua)
    bagFavRow = true,            -- bags: favorites take a whole row, no category next to them
    bagFavCorners = true,        -- bags: gold corners on favorites
    bagArrange = true,           -- bags: arrange button in the header (#217); the own order and right-click stay without it
    fishingBag = true,           -- Forever: fishing bag + logbook, opens with a fishing pole (Loot/Fishing.lua)
    fishingDoubleClick = false,  -- Forever: double right-click casts Fishing (Comfort)
    actionBarArt = "class",      -- end caps at the bottom action bars: none/blizzard/class (ActionBars/Gryphons.lua)
    sparkle = false,             -- Comfort: glitter on the nearby herb/ore/quest object (Loot/Sparkle.lua)
    sparkleOther = true,         -- sparkle also on other objects (benches, chests, mailboxes) in white
    classQuestReminder = false,  -- Comfort, Forever: toast when a class quest unlocks (Quests/ClassQuestReminder.lua)
    castbar = "full",            -- castbar: "simple" (bar only) or "full" (GCD line + tick marks)
    -- castbarSpot: nil = by layout, "frame" or "bars" (ns.CastbarAboveBars, Core/Layouts.lua)
    executeLine = true,          -- execute line in target health bar and on nameplates
    npOwnDebuffs = true,         -- enemy plates: only your debuffs; false = everyone's, others gray
    npAllBuffs = false,          -- enemy plates: all buffs instead of important and dispellable ones
    npMuiNames = true,           -- mUI names instead of Blizzard's world names (NamePlates.lua, ns.SetMuiNames)
    npNameSize = "medium",       -- name size on friendly name plates: small 12, medium 14, large 16
    npNpcTitle = true,           -- title under NPC names ("Mining Trainer")
    npPetOwner = true,           -- owner under pets ("Koratal's Pet")
    plateClassification = true,  -- rare/elite icon before the name on nameplates
    autoInvite = false,          -- accept invites from friends/guild (off by default)
    questAutoAccept = false,     -- Comfort: accept available quests (NPC/AutoQuest.lua, Shift pauses)
    questAutoTurnIn = false,     -- Comfort: hand in finished quests (no reward choice, no costs)
    autoSummon = false,          -- Comfort: accept summons out of combat after 5 s (Core/Comfort.lua)
    autoResurrect = false,       -- Comfort: accept resurrections unless the caster is in combat
    declineDuels = false,        -- Comfort: decline duels (not from friends/guild)
    skipCinematics = false,      -- Comfort: skip movies/cinematics seen before
    carrotOnMount = false,       -- Comfort, Forever: Carrot on a Stick while mounted (Core/Comfort.lua in Extras)
    buffReminder = true,         -- Comfort, Forever: missing/outdated class buffs, expired weapon enchant (Toasts/BuffReminder.lua)
    tooltipStatGains = true,     -- Comfort, Forever: what a stat brings behind item stat lines (Tooltip/StatGains.lua, #63)
    ahTooltipPrice = true,       -- Comfort: cheapest auction price in item tooltips (AuctionHouse/AHScan.lua)
    altItemCount = true,         -- Comfort: item counts of all characters in item tooltips (Tooltip/AltItems.lua)
    questBestReward = true,      -- Comfort: coin on the choice reward with the highest vendor value (NPC/Quest.lua)
    readyCheckReminder = true,   -- ready check: toast when food/flask/rune is missing
    durabilityWarning = true,    -- toast when an item drops below 20% durability
    achievementScreenshot = true, -- screenshot on new achievements
    characterItemLevels = true,  -- item levels on slots in the character/inspect window
    characterEnchants = true,    -- Comfort, Forever: count of missing enchants below the doll (#106)
    afkScreen = true,            -- AFK "cinema" screen (AFK/AFK.lua)
    groupManager = true,         -- group bar (replaces Blizzard's raid manager)
    groupFrames = true,          -- mUI group frames (party + raid) instead of Blizzard's
    groupSolo = false, -- show group frames solo too (for testing)
    -- Group frame layout per group size ("5", "10", "25", "40"; UnitFrames/GroupFrames.lua):
    -- spots of the parts (9 spots, C = name, fixed), overlays below the parts, raid mark place
    groupLayout = { ["5"] = GroupLayoutDefaults(), ["10"] = GroupLayoutDefaults(), ["25"] = GroupLayoutDefaults(),
        ["40"] = GroupLayoutDefaults() }, -- group frames per group size (Settings > Group & raid)
    fontEverywhere = true,       -- mUI font for all game font objects (Core/Fonts.lua)
    bossMods = true,             -- mUI boss timers and warnings instead of Blizzard's display
    bossModsSound = true,        -- short sound right before a boss ability
    toasts = true,               -- mUI toasts instead of Blizzard popups (off: after reload)
    characterWindow = true,      -- custom mUI character window (Forever; off: after reload)
    guildOverview = true,        -- guild: "Overview" tab (classes, levels) - Skins/Communities.lua
    guildInactive = true,        -- guild: subtle red after 14 days offline (ranks containing "Twink"/"Alt" excluded)
    guildSkin = true,            -- Blizzard guild window in mUI style (Skins/Communities.lua)
    damageMeter = true,          -- custom mUI damage meter instead of Blizzard's window (off: after reload)
    damageMeterSecond = false,   -- second damage meter window below (own type selectable)
    damageMeterFade = true,      -- fade damage meter out of combat (mouseover shows it)
    bagsShowSlots = false,       -- bag slots at the bottom of the bag window (button at the top of the window)
    mapReveal = true,            -- world map: reveal the whole map (Comfort)
    mapZoneLevels = true,        -- world map: level range at the zone name (Comfort)
    mapFadeMoving = true,        -- world map: fades to 60 % while the player moves (Comfort)
    mapCompact = false,          -- world map: small map above the chat, no quest log (button next to close)
    mapCompactWidth = 600,       -- small map width (resize grip bottom right; height keeps 3:2)
    emptySlots = true,           -- bags: mark items for empty gear slots (Comfort)
    upgrades = "damage",         -- upgrade rating: "damage" (% total damage), "item" (% of item), "off"
    bisRank = true,              -- item tooltip: rank in the BiS list of the slot (Forever)
    upgradeDisplay = "advanced", -- Forever item tooltip: "simple" = arrow + percent only, "advanced" = score, gain, rank
    tooltipLinesPosition = "top", -- item tooltip: mUI's lines "top" (right after the item's own lines) or "bottom" (below other addons)
    -- own buffs/debuffs left of the minimap (apply after reload)
    auraBuffSize = "small",    -- own buffs: "small", "medium", "large" (small = the old medium)
    auraDebuffSize = "medium", -- own debuffs: "small", "medium", "large"
    auraTime = "below",        -- time left "below" (under the icon) or "inside" (in the icon)
    microMenu = "always", -- micro menu bottom right: "always", "mouseover", "hidden"
    addonBar = "mouseover", -- other addons' minimap buttons as a bar above the micro menu
    addonBarHidden = {},    -- [key] = true: hide addon from the bar
    -- Info bar at the bottom: visibility ("always", "mouseover", "hidden") and fields
    infoBar = {
        mode = "always",
        fields = { gold = true, bags = true, durability = true, fps = true,
            spec = false, guild = false, friends = false, time = false, weaponskill = true, volume = false },
    },
    -- Progress bars: one visibility for XP, reputation, honor, house favor
    xpBar = { mode = "always", petMode = "always", repMode = "always", honorMode = "always", quests = "all" }, -- quests: "all", "complete", "none"
    ammoCounter = true,          -- ammo counter below the player frame (Forever only, with ammo only)
    autoSpellRanks = true,       -- Comfort, Forever: a new rank replaces the previous top rank on the bars (ActionBars/AutoSpells.lua)
    autoPlaceSpells = true,      -- Comfort, Forever: new spells go to the first free bar slot (ActionBars/AutoSpells.lua)
    attackWithAbilities = true,  -- Comfort: harmful spells on mUI buttons also start auto attack (ActionBars/AutoAttack.lua)
    aspectIndicator = true,      -- Comfort, Forever hunters: Cheetah/Pack button pulses on the action bars (UnitFrames/AspectIndicator.lua)
    hardcoreMode = false,        -- fun: death screen with logout countdown (AFK/Hardcore.lua)
    petHelper = true,            -- pet helper: paw on the pet frame, feeding + happiness toast (Forever only, hunters)
    buffHelper = true,           -- Comfort, Forever: button above the main bar buffs nearby players (UnitFrames/BuffHelper.lua)
    lfgHighlight = true,         -- highlight group finder messages in chat (Chat/LFGHighlight.lua, Forever only)
    chatRoleWords = true,        -- Comfort: role words in chat with icon + role colour (Chat/RoleWords.lua)
    professionReminder = true,   -- profession reminder: next rank learnable (Toasts/ProfessionReminder.lua, Forever only)
    weaponSkillReminder = true,  -- Comfort, Forever: equipped weapon with a low skill (Toasts/WeaponSkillReminder.lua)
    professionCraftInfo = true,  -- Comfort, Forever: status, sources and profit in the profession window (NPC/CraftData.lua)
    professionQueue = true,      -- Comfort, Forever: crafting queue + shopping list, merchant box (module Professions, NPC/CraftQueue.lua)
    autoBuy = false,             -- restock ammo/reagents at merchants (Bags/AutoBuy.lua)
    autoBuyAmounts = {},         -- [item ID | "ammo"] = desired amount; missing = default, 0 = don't buy
    reagentShow = {},            -- [item ID | "ammo"] = true/false; missing = default (only the first per class)
    flightTimer = true,          -- flight timer bar top center (Minimap/FlightTimer.lua)
    flightTurnIns = true,        -- Forever: "?" at quest turn-ins on the mUI flight map (Map/FlightMap.lua)
    swingTimer = true,           -- Forever: swing timer below the main bar
    threatBar = "group", -- threat bar: "group" (in group or with pet), "always", "hidden"
    barVariant = "center",       -- bar arrangement: "center" (centered 2x6) or "stacked" (3 x 12 at the bottom)
    mouseoverHeal = false,       -- mouseover casting on the bars (CVar enableMouseoverCast)
    -- Action bar visibility: "always", "mouseover", "hidden"
    actionBars = {
        bar1 = "always", bar2 = "always", bar3 = "always", bar4 = "always", bar5 = "always",
        bar6 = "hidden", bar7 = "hidden", bar8 = "hidden", -- extra bars: enabled in settings
        petbar = "always", stancebar = "mouseover",
    },
    actionBarTexts = {}, -- [bar] = { hotkey = false, macro = false } hides texts; missing = shown
    actionBarFont = "medium", -- keybinding font size: "small", "medium", "large"
    bar2Buttons = 12, bar3Buttons = 12, bar7Buttons = 12, bar8Buttons = 12, -- buttons per bar (even, 2-12)
}

ns.DEFAULTS = DEFAULTS -- e.g. for "Reset" in settings

function ns.ApplyDefaults(db, defaults)
    for k, v in pairs(defaults) do
        if db[k] == nil then
            db[k] = type(v) == "table" and CopyTable(v) or v
        elseif type(v) == "table" and type(db[k]) == "table" then
            ns.ApplyDefaults(db[k], v)
        end
    end
end

-- Rename a profile incl. all references (characters, spec assignments, new characters)
local function MoveProfile(root, old, new)
    root.profiles[new] = root.profiles[old]
    root.profiles[old] = nil
    if root.newCharProfile == old then root.newCharProfile = new end
    for _, char in pairs(root.chars) do
        if char.profile == old then char.profile = new end
        for spec, profile in pairs(char.specProfiles or {}) do
            if profile == old then char.specProfiles[spec] = new end
        end
        if char.layouts and char.layouts[old] then char.layouts[new], char.layouts[old] = char.layouts[old], nil end
    end
end

-- Profile migration v2: "Standard (DPS)" becomes "Standard"; the empty legacy profiles
-- "Standard (Tank)"/"(Heal)" are removed if unused, otherwise kept as custom profiles.
local function MigrateProfiles(root)
    if root.profilesVersion == 2 then return end
    root.profilesVersion = 2
    if root.profiles["Standard (DPS)"] and not root.profiles[ns.DEFAULT_PROFILE] then
        MoveProfile(root, "Standard (DPS)", ns.DEFAULT_PROFILE)
    end
    for _, old in ipairs({ "Standard (Tank)", "Standard (Heal)" }) do
        local used = root.newCharProfile == old
        for _, char in pairs(root.chars) do
            if char.profile == old then used = true end
            for _, profile in pairs(char.specProfiles or {}) do
                if profile == old then used = true end
            end
        end
        if root.profiles[old] and not used then root.profiles[old] = nil end
    end
end

-- Settings migration v2: sliders became stages, some options became fixed. Old values are
-- converted once, unused keys removed.
local REMOVED_KEYS = { "font", "texture", "minimapTexts", "minimapIcons", "frameWidth", "frameHeight",
    "chatFadeSeconds", "chatLineSpacing", "chatChannelGap", "tooltipGuild", "tooltipItemBorder", "combatTextFont",
    "gcdBar", "channelTicks", "groupWidth", "groupHeight", "raidWidth", "raidHeight", "raid40Width", "raid40Height",
    "toastArt", "buffSize", "debuffSize", "buffsPerRow", "debuffsPerRow", "auraCancel", "bagsBar",
    "bagsBarDefaultHidden", "trackingBars", "rpHideNames", "questlogMaxHeight", "ammoWarnAt", "skins", "skinWindows" }

local function Stage(value, smallBelow, largeFrom)
    if type(value) ~= "number" then return nil end
    if value <= smallBelow then return "small" elseif value >= largeFrom then return "large" end
    return "medium"
end

local function MigrateSettingsV2(db)
    db.frameSize = db.frameSize or Stage(db.frameWidth, 250, 300)
    db.auraSize = db.auraSize or Stage(db.buffSize, 32, 40)
    if type(db.chatFontSize) == "number" then db.chatFontSize = Stage(db.chatFontSize, 12, 16) end
    if db.castbar == nil and db.gcdBar == false and db.channelTicks == false then db.castbar = "simple" end
    if db.minimapExtras == nil and (db.minimapTexts == "mouseover" or db.minimapIcons == "mouseover") then
        db.minimapExtras = "mouseover"
    end
    local function Simple(mode) return (mode == "combat" or mode == "nocombat") and "always" or mode end
    for key, mode in pairs(db.actionBars or {}) do db.actionBars[key] = Simple(mode) end
    if db.xpBar then
        db.xpBar.mode = Simple(db.xpBar.mode)
        -- reputation/honor had no own setting before: start from the old shared one
        if db.xpBar.repMode == nil then db.xpBar.repMode = db.xpBar.mode end
        if db.xpBar.honorMode == nil then db.xpBar.honorMode = db.xpBar.mode end
    end
    if db.infoBar then db.infoBar.mode = Simple(db.infoBar.mode) end
    for _, key in ipairs(REMOVED_KEYS) do db[key] = nil end
end

local function MigrateSettings(db)
    local version = db.settingsVersion or 1
    if version < 2 then MigrateSettingsV2(db) end
    -- v3 (rune look): the class animals at the action bars are on for everyone, once
    if version < 3 then db.actionBarArt = true end
    -- v4: end caps became a choice (none / Blizzard / class animals)
    if version < 4 then db.actionBarArt = db.actionBarArt == false and "none" or "class" end
    -- v5: buffs and debuffs got their own size (the old one size for both goes); the time bar is gone
    if version < 5 then
        local old = db.auraSize
        if old then
            db.auraBuffSize = db.auraBuffSize or (old == "large" and "medium" or "small")
            db.auraDebuffSize = db.auraDebuffSize or old
            db.auraSize = nil
        end
        if db.auraTime == "bar" then db.auraTime = "below" end
    end
    -- v6: background opacity "Solid" (100 %) is gone, only 7 % above the theme value
    if version < 6 and db.panelOpacity == "solid" then db.panelOpacity = "normal" end
    -- the pet XP bar used to follow the XP bar's visibility: start from that
    if db.xpBar and db.xpBar.petMode == nil then db.xpBar.petMode = db.xpBar.mode end
    db.settingsVersion = 6
end

-- Clock text for a local time (nil = now): "14:05" or "2:05 PM", following the game's
-- "24-hour mode" checkbox in the clock window (CVar timeMgrUseMilitaryTime).
function ns.Use24hClock()
    return GetCVarBool("timeMgrUseMilitaryTime")
end
function ns.ClockText(t)
    local hour, minute = tonumber(date("%H", t)), tonumber(date("%M", t))
    if GameTime_GetFormattedTime then return GameTime_GetFormattedTime(hour, minute, true) end
    if ns.Use24hClock() then return ("%02d:%02d"):format(hour, minute) end
    return ("%d:%02d %s"):format((hour + 11) % 12 + 1, minute, hour < 12 and "AM" or "PM")
end
-- Widest clock text, for fields that reserve their width
function ns.ClockSample()
    return ns.Use24hClock() and "00:00" or "00:00 PM"
end
-- Checkbox toggled: chat timestamps are a CVar format, the info bar reserves the clock's width
-- (the minimap clock ticks every second anyway)
local function ClockFormatChanged()
    if ns.ApplyChatTimestamps and ns.db then ns.ApplyChatTimestamps() end
    if ns.RefreshInfoBar then ns.RefreshInfoBar() end
end
ns:On("CVAR_UPDATE", "Core.lua:clock", function(_, name)
    if type(name) == "string" and name:lower() == "timemgrusemilitarytime" then ClockFormatChanged() end
end)

-- Short realm name: Forever's "CAMWOW EU5 Realm 10 RP" -> short "RP", long "EU5-10 RP".
-- Other realms stay unchanged.
function ns.ShortRealm(realm)
    local region, number, kind = (realm or ""):match("^%S+ (%S+) Realm (%d+) (.+)$")
    if not kind then return realm, realm end
    return kind, region .. "-" .. number .. " " .. kind
end

-- "Name - Realm" key for display: "Koratal Rabenruf (RP)"
function ns.CharDisplayName(key)
    local name, realm = (key or ""):match("^(.-) %- (.+)$")
    if not name then return key end
    return name .. " (" .. (ns.ShortRealm(realm)) .. ")"
end

-- Name parts for the character key; realm "" while the game doesn't know it yet
local function CharNameParts()
    local first, last = UnitName("player")
    if last and (issecretvalue and issecretvalue(last) or last == "") then last = nil end
    local realm = GetRealmName() or ""
    if realm == "" then realm = GetNormalizedRealmName and GetNormalizedRealmName() or "" end
    return first or "", last, realm
end

local function NamePartsComplete(last, realm)
    return realm ~= "" and (last ~= nil or not ns.IS_FOREVER)
end

-- Incomplete name parts: the one known character they fit, nil if none or several
local function GuessCharKey(chars, first, last, realm)
    local hit
    for key in pairs(chars) do
        local name, known = key:match("^(.-) %- (.*)$")
        if name and known ~= "" and (realm == "" or known == realm) then
            local fits
            if last then fits = name == first .. " " .. last
            else fits = name == first or name:sub(1, #first + 1) == first .. " " end
            if fits then
                if hit then return nil end
                hit = key
            end
        end
    end
    return hit
end

-- Own profile named after the character; on a name clash append the short realm
-- ("(RP)", then "(EU5-10 RP)", then a number)
local function NewCharProfileName(root, fullName, realm)
    local name, n = fullName, 1
    if realm ~= "" then
        local short, long = ns.ShortRealm(realm)
        if root.profiles[name] then name = fullName .. " (" .. short .. ")" end
        if root.profiles[name] then name = fullName .. " (" .. long .. ")" end
    end
    local base = name
    while root.profiles[name] do n = n + 1; name = base .. " " .. n end
    return name
end

local function ProfileInUse(root, name)
    for _, data in pairs(root.chars) do
        if data.profile == name then return true end
        for _, specProfile in pairs(data.specProfiles or {}) do
            if specProfile == name then return true end
        end
    end
    return root.newCharProfile == name
end

-- Earlier versions saved "Name - " when the realm was still empty; drop that duplicate (and its
-- profile if nothing else uses it) once the real entry exists
local function DropRealmlessEntry(root, fullName, realKey)
    local stale = fullName .. " - "
    local entry = stale ~= realKey and root.chars[stale]
    if not entry then return end
    root.chars[stale] = nil
    if root.gold then root.gold[stale] = nil end
    local profile = entry.profile
    if profile and profile ~= ns.DEFAULT_PROFILE and root.profiles[profile] and not ProfileInUse(root, profile) then
        root.profiles[profile] = nil
    end
end

ns:On("ADDON_LOADED", "Core.lua:933", function(_, name)
    -- Only react to our own addon but keep the event registered: modules wait for
    -- Blizzard load-on-demand addons (e.g. Blizzard_TimeManager).
    if name ~= ADDON_NAME then return end
    local freshInstall = MeredanUIDB == nil
    MeredanUIDB = MeredanUIDB or {}
    local root = MeredanUIDB
    -- Cinzel headings came with v0.5: existing installs keep the mUI font until they switch,
    -- new installs start with Cinzel. Decided once per account, every profile follows unless set.
    root.displayFontDefault = root.displayFontDefault or (freshInstall and "cinzel" or "mui")

    -- Migrate pre-profile flat settings into the default profile
    if not root.profiles then
        local old = {}
        for key, value in pairs(root) do old[key] = value end
        wipe(root)
        root.profiles = { [ns.DEFAULT_PROFILE] = old }
    end
    root.chars = root.chars or {}
    MigrateProfiles(root)
    for _, name in ipairs(ns.BUILTIN_PROFILES) do root.profiles[name] = root.profiles[name] or {} end
    -- Frame moving was removed: drop old saved positions
    for _, profile in pairs(root.profiles) do profile.positions = nil end
    ns.root = root

    -- Setup flag used to be account-wide (root.setupDone), now per character; existing characters
    -- count as set up.
    if root.setupDone then
        for _, known in pairs(root.chars) do known.setupDone = true end
        root.setupDone = nil
    end

    -- Character key = first AND last name + realm (two characters with the same first name on one
    -- realm would otherwise share key, profile and setup). Forever returns the last name as the
    -- second value of UnitName; Retail has none, so the key stays first name only.
    -- At ADDON_LOADED the realm (and on Forever the last name) is sometimes still empty: a key built
    -- from that looks like a new character and brings up the setup again. Then use the matching
    -- known character, or a stand-in that PLAYER_LOGIN corrects (ResolvePendingChar).
    local first, last, realm = CharNameParts()
    local complete = NamePartsComplete(last, realm)
    local fullName = last and (first .. " " .. last) or first
    ns.charName = fullName
    ns.charKey = fullName .. " - " .. realm
    if not complete then
        local guess = GuessCharKey(root.chars, first, last, realm)
        if guess then
            ns.charKey, ns.charName = guess, guess:match("^(.-) %- ")
        else
            ns.charKeyPending = true
        end
    end
    local char = root.chars[ns.charKey]
    if not char then
        char = {}
        root.chars[ns.charKey] = char
        -- Previously stored by first name only? Take over its settings
        local oldKey = first .. " - " .. realm
        local old = complete and oldKey ~= ns.charKey and root.chars[oldKey] or nil
        local shared = root.newCharProfile
        if shared and root.profiles[shared] then
            -- "Default for new characters" chosen: share that profile, it is already set up
            char.profile, char.setupDone = shared, true
        else
            char.profile = NewCharProfileName(root, fullName, realm)
            local source = old and old.profile and root.profiles[old.profile]
            root.profiles[char.profile] = source and CopyTable(source) or {}
            if ns.charKeyPending then ns.pendingProfile = char.profile end
            -- Carry over other character data (talent advisor, chat history ...) but NOT the setup
            -- flag: it came from the account-wide flag and doesn't apply to this character
            for key, value in pairs(old or {}) do
                if key ~= "profile" and key ~= "setupDone" then
                    char[key] = type(value) == "table" and CopyTable(value) or value
                end
            end
        end
        if old and root.gold then root.gold[oldKey] = nil end -- gold list: re-added under the new name
    end
    if complete then
        -- Delete the old first-name-only entry after migrating, otherwise every further character
        -- with the same first name inherits its profile and setup flag
        if last then
            local oldKey = first .. " - " .. realm
            if oldKey ~= ns.charKey then root.chars[oldKey] = nil end
        end
        DropRealmlessEntry(root, fullName, ns.charKey)
    end
    -- One-time reset: all setup flags came from the account-wide flag or the first-name entry,
    -- so every character is offered the setup again
    if not root.setupPerChar then
        for _, known in pairs(root.chars) do known.setupDone = nil end
        root.setupPerChar = true
    end
    char.profile = root.profiles[char.profile] and char.profile or ns.DEFAULT_PROFILE
    char.specProfiles = char.specProfiles or {}
    -- Leftovers of the former per-character layout; the layout now lives in the profile
    char.layout, char.specLayouts, root.newCharLayout = nil, nil, nil
    ns.char = char
    ns.UseProfile(char.profile)
    -- remember the layout this character starts with, so another character on the same profile
    -- can't change it later (#42)
    char.layouts = char.layouts or {}
    if not char.layouts[char.profile] and ns.db.layout then char.layouts[char.profile] = ns.db.layout end
end)

-- Load a profile as active settings (ns.db); created if missing.
function ns.UseProfile(name)
    local profiles = ns.root.profiles
    profiles[name] = profiles[name] or {}
    MigrateSettings(profiles[name])
    ns.ApplyDefaults(profiles[name], DEFAULTS)
    ns.db = profiles[name]
    ns.profileName = name
    if ns.UI and ns.UI.ApplyClassAccent then ns.UI.ApplyClassAccent() end
    if ns.ApplySettings then ns.ApplySettings() end -- theme border colour before any frame is built
end

-- Name parts were incomplete at ADDON_LOADED: now they are known. A known character takes over
-- (stand-in entry and its fresh profile go), a new one is filed under its real key.
local function ResolvePendingChar()
    if not ns.charKeyPending then return end
    local first, last, realm = CharNameParts()
    if not NamePartsComplete(last, realm) then return end
    ns.charKeyPending = nil
    local root = ns.root
    local fullName = last and (first .. " " .. last) or first
    local key = fullName .. " - " .. realm
    local standIn = ns.char
    if key ~= ns.charKey then
        root.chars[ns.charKey] = nil
        local real = root.chars[key]
        if real then
            local temp = ns.pendingProfile
            if temp and temp ~= real.profile and not ProfileInUse(root, temp) then root.profiles[temp] = nil end
            real.profile = root.profiles[real.profile] and real.profile or ns.DEFAULT_PROFILE
            real.specProfiles = real.specProfiles or {}
            ns.char = real
            if real.profile ~= ns.profileName then ns.UseProfile(real.profile) end
        else
            root.chars[key] = standIn
        end
    end
    ns.charName, ns.charKey, ns.pendingProfile = fullName, key, nil
    DropRealmlessEntry(root, fullName, key)
end

ns:On("PLAYER_LOGIN", "Core.lua:1078", function()
    ResolvePendingChar()
    ns.Debug("v%s, %s", ns.VERSION, ns.IS_FOREVER and "Forever" or "Retail")
    -- Greeting: full brand name, muted version, name in class color, hint to /mui
    local _, class = UnitClass("player")
    local color = class and RAID_CLASS_COLORS[class]
    local name = UnitName("player") or ""
    if color then name = color:WrapTextInColorCode(name) end
    print(("%s |cff99978fv%s|r  ·  %s  ·  |cff99978f%s|r"):format(BRAND_LONG, ns.VERSION,
        L["Welcome back, %s!"]:format(name), L["/mui opens the settings"]))
end)

-------------------------------------------------------------------------------
--  Slash commands: /meredanui or /mui [command]
-------------------------------------------------------------------------------
local commands = {}

-- dev = developer tool: only listed and usable in developer mode (/mui debug)
function ns.AddCommand(name, help, fn, dev)
    commands[name] = { help = help, fn = fn, dev = dev }
end
function ns.CommandExists(name) return commands[name] ~= nil end

-- Only player commands are listed; aliases, "help" and developer commands work but never show
local function ShowHelp()
    ns.Print(L["Commands:"])
    local names = {}
    for name, cmd in pairs(commands) do
        if cmd.help then names[#names + 1] = name end
    end
    table.sort(names)
    local function Line(name, help)
        print(("  |cff8ecbb4/mui%s|r  %s"):format(name ~= "" and " " .. name or "", help))
    end
    Line("", L["Open settings"])
    for _, name in ipairs(names) do
        local cmd = commands[name]
        if not cmd.dev then Line(name, cmd.help) end
    end
end

ns.AddCommand("help", nil, ShowHelp)
-- Developer mode: always usable, but not listed for players
commands.debug = { help = L["Developer mode on/off"], fn = function()
    ns.db.debug = not ns.db.debug
    ns.Print(L["Developer mode: %s"], ns.db.debug and L["on"] or L["off"])
end, dev = true }

-- Developer: show mUI in another language without switching the client (needs DevLog, which keeps
-- the choice; see Locales/Locales.lua). "/mui lang" alone goes back to the client language.
local LANGS = { de = "deDE", en = "enUS", fr = "frFR", es = "esES", mx = "esMX", it = "itIT", pt = "ptBR" }
ns.AddCommand("lang", nil, function(arg)
    if not DevLogDB then return ns.Print("/mui lang needs the DevLog addon.") end
    arg = (arg or ""):lower()
    local code = LANGS[arg] or (arg ~= "" and arg) or nil
    DevLogDB.muiLocale = code
    -- directly from the slash command: ReloadUI is only allowed from a key press (not via a timer)
    ReloadUI()
end, true)

SLASH_XMEREDANUI1 = "/meredanui"
SLASH_XMEREDANUI2 = "/mui"
SlashCmdList["XMEREDANUI"] = function(msg)
    local name, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
    if name == "" and ns.OpenSettings then return ns.OpenSettings() end
    local cmd = commands[name:lower()]
    if cmd and cmd.dev and name:lower() ~= "debug" and not (ns.db.debug or DevLog) then cmd = nil end
    if cmd then cmd.fn(rest) else ShowHelp() end
end

-- Click on the addon compartment entry (minimap menu);
-- opens settings (Settings.lua sets ns.OnCompartmentClick).
function MeredanUI_OnAddonCompartmentClick()
    if ns.OnCompartmentClick then ns.OnCompartmentClick() else ShowHelp() end
end

-------------------------------------------------------------------------------
--  Never anchor secure buttons (Secure...Template) to insecure frames: WoW then protects the
--  frame they hang on, incl. its window, which can no longer be shown/hidden in combat.
--  So the secure layer is anchored only to UIParent, mirroring the window's rect, and buttons
--  attach only to that layer. Positions are set out of combat (the layer is hidden in combat).
-------------------------------------------------------------------------------
-- Place frame over target's rect, anchored only to relativeTo (default: UIParent)
function ns.MirrorRect(frame, target, relativeTo)
    if InCombatLockdown() then return end
    relativeTo = relativeTo or UIParent
    local l, b, w, h = target:GetRect()
    local rl, rb = relativeTo:GetRect()
    if not (l and rl) then return end
    local scale = frame:GetEffectiveScale()
    local s, rs = target:GetEffectiveScale() / scale, relativeTo:GetEffectiveScale() / scale
    frame:ClearAllPoints()
    frame:SetPoint("BOTTOMLEFT", relativeTo, "BOTTOMLEFT", l * s - rl * rs, b * s - rb * rs)
    frame:SetSize(w * s, h * s)
end

-- Layer follows target (window dragged or resized): small watcher on the window
function ns.FollowFrame(layer, target)
    local watcher = CreateFrame("Frame", nil, target)
    local lastL, lastB, lastW, lastH
    ns.SetOnUpdate(watcher, "OnUpdate Core.lua:1178", function()
        if InCombatLockdown() then return end
        local l, b, w, h = target:GetRect()
        if not l then return end
        -- compare numbers, not a formatted string: this runs every frame while the window is open
        if l == lastL and b == lastB and w == lastW and h == lastH then return end
        lastL, lastB, lastW, lastH = l, b, w, h
        ns.MirrorRect(layer, target)
    end)
    ns.MirrorRect(layer, target)
end

-- Layer stays directly in front of its window: same strata, raised together. Another window brought to
-- the front covers both (in a higher strata the layer's buttons showed through it, BUG-027).
-- A higher frame level alone is not enough: raised windows are sorted by their raised level first, and
-- only toplevel frames get one (without SetToplevel the layer stayed at 0, DevLog 2026-12-29).
function ns.StackLayer(layer, window)
    local watcher = CreateFrame("Frame", nil, window)
    layer:SetFrameStrata(window:GetFrameStrata())
    layer:SetToplevel(true)
    -- the game raises a toplevel frame when it shows (also after combat): take the window along
    local shown = true
    ns.HookScript(layer, "OnShow", "OnShow Core.lua:1200", function() shown = true end)
    ns.SetOnUpdate(watcher, "OnUpdate Core.lua:1201", function()
        if layer.stackFailed or not layer:IsShown() or InCombatLockdown() then return end
        if not shown and layer:GetRaisedFrameLevel() > window:GetRaisedFrameLevel() then return end
        shown = false
        window:Raise()
        layer:Raise()
        if layer:GetRaisedFrameLevel() <= window:GetRaisedFrameLevel() then
            -- buttons behind their own window could not be clicked: rather always on top
            layer.stackFailed = true
            layer:SetFrameStrata("DIALOG")
        end
        if DevLog then
            DevLog("MeredanUI", ("Layer %s: raised %s, window %s, %s"):format(tostring(layer:GetName()),
                tostring(layer:GetRaisedFrameLevel()), tostring(window:GetRaisedFrameLevel()), layer:GetFrameStrata()))
        end
    end)
end

-- Game settings mUI needs for its look: set as temporary CVars (not saved by the game), reapplied at
-- every login. Without mUI the player's own values are back on the next start. value nil = drop
-- mUI's temporary value. Falls back to a normal CVar where the temporary call isn't available.
function ns.LookCVar(name, value)
    if C_CVar.GetCVar(name) == nil then return end
    -- dropping needs RemoveTempCVar: SetTempCVar(name, nil) leaves an override active, so the
    -- player's own setting (options, key bindings) no longer takes effect
    if value == nil and C_CVar.RemoveTempCVar then
        local ok, err = pcall(C_CVar.RemoveTempCVar, name)
        if ok then return end
        if DevLog then DevLog("MeredanUI", "LookCVar remove " .. name .. ": " .. tostring(err)) end
    end
    if C_CVar.SetTempCVar then
        local ok, err = pcall(C_CVar.SetTempCVar, name, value)
        if ok then return end
        if DevLog then DevLog("MeredanUI", "LookCVar fallback " .. name .. ": " .. tostring(err)) end
    end
    if value == nil then value = C_CVar.GetCVarDefault and C_CVar.GetCVarDefault(name) end
    if value ~= nil then C_CVar.SetCVar(name, value) end
end

ns:On("PLAYER_LOGIN", "Core.lua:1240", function()
    ns.After("Timer Core.lua:1241", 5, function()
        CheckModuleVersions()
    end)
end)
