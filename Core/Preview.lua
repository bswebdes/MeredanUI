-- Global preview: one toggle shows all mUI elements at once with sample data (button in the settings
-- window and /mui t). Out of combat only; entering combat ends it.
-- Party and raid can't show together: size is selectable (5 / 25 / 40, Group page).
local _, ns = ...
local L = ns.L

local active = false
local groupKind = "group"
local options = { boss = true, castbars = true, arena = false } -- unit frame preview (settings window)
local topic -- nil: everything ("Show all"); else a settings page key (TOPICS)

-- What each settings page previews (names of ns.*Demo parts; "TestMode" = unit and group frames)
local TOPICS = {
    unitframes = { "TestMode", "ReagentsDemo", "BuffHelperDemo", "PvPMarkDemo" },
    groupframes = { "TestMode", "ReadyCheckDemo" },
    auras = { "AurasDemo" },
    actionbars = { "AspectDemo" },
    minimap = { "MinimapDemo", "FlightTimerDemo", "QueueStatusDemo" },
    chat = { "ChatDemo" },
    chatwhispers = { "WhisperDemo" },
    alerts = { "ToastsDemo", "CombatAlertDemo", "ShardTransferDemo", "LevelUpDemo", "LossOfControlDemo" },
    tooltip = { "TooltipDemo" },
    bags = { "FishingDemo", "SparkleDemo" },
    quests = { "QuestDemo", "GuideArrowDemo" },
    dungeons = { "DamageMeterDemo", "BossModsDemo" },
}
local RETAIL_ONLY = { BossModsDemo = true, QuestDemo = true }

local ALL = { "ReagentsDemo", "AurasDemo", "MinimapDemo", "FlightTimerDemo", "DamageMeterDemo", "TooltipDemo",
    "ToastsDemo", "QueueStatusDemo", "ChatDemo", "WhisperDemo", "CombatAlertDemo", "ShardTransferDemo", "ReadyCheckDemo", "FishingDemo",
    "SparkleDemo", "LevelUpDemo", "AspectDemo", "BuffHelperDemo", "LossOfControlDemo", "PvPMarkDemo", "BossModsDemo", "QuestDemo",
    "GuideArrowDemo" }

-- Per-module previews (each with Start/Stop/IsActive) of the current topic; missing ones (module off) are skipped
local function Parts(forTopic)
    local parts = {}
    for _, name in ipairs(forTopic and TOPICS[forTopic] or ALL) do
        if not (RETAIL_ONLY[name] and ns.IS_FOREVER) and name ~= "TestMode" and ns[name] then parts[#parts + 1] = ns[name] end
    end
    return parts
end
local function WantsTestMode(forTopic)
    if not forTopic then return true end
    for _, name in ipairs(TOPICS[forTopic] or {}) do if name == "TestMode" then return true end end
end
-- does this settings page have anything to preview (module loaded)?
local function HasTopic(key)
    if not TOPICS[key] then return false end
    if WantsTestMode(key) and ns.TestMode then return true end
    return #Parts(key) > 0
end

local function Start(forTopic)
    if active then return end
    if InCombatLockdown() then return ns.Print(L["Not possible in combat."]) end
    active = true
    topic = forTopic
    if WantsTestMode(topic) and ns.TestMode then
        ns.TestMode.Start(true) -- unit frames, group, threat, swing timer, loot rolls
        if groupKind == "solo" then
            if ns.GroupDemoStop then ns.GroupDemoStop() end -- the test mode starts the party itself
        elseif groupKind ~= "group" and ns.GroupDemo then
            ns.GroupDemo(groupKind)
        end
    end
    for _, part in pairs(Parts(topic)) do
        if part and part.Start then xpcall(part.Start, geterrorhandler()) end -- report errors, keep starting the rest
    end
    ns.Print(L["Preview on. %s again to end it."], "/mui t")
    if ns.OnPreviewChanged then ns.OnPreviewChanged() end -- settings window button
end

local function Stop()
    if not active or InCombatLockdown() then return end
    active = false
    for _, part in pairs(Parts(topic)) do
        if part and part.Stop and (not part.IsActive or part.IsActive()) then xpcall(part.Stop, geterrorhandler()) end
    end
    if ns.GroupDemoStop then ns.GroupDemoStop() end
    if ns.TestMode and ns.TestMode.IsActive() then ns.TestMode.Stop(true) end
    ns.Print(L["Preview off."])
    if ns.OnPreviewChanged then ns.OnPreviewChanged() end
end

ns.Preview = {
    Start = Start,
    Stop = Stop,
    IsActive = function() return active end,
    -- forTopic: a settings page key (only that page's parts), nil = everything
    Toggle = function(forTopic) if active then Stop() else Start(forTopic) end end,
    HasTopic = HasTopic,
    Topic = function() return topic end,
    -- "solo", "group" (5), "group10/15/20", "raid" (25), "raid40"; switches immediately while the preview runs
    GroupKind = function() return groupKind end,
    SetGroupKind = function(kind)
        groupKind = kind
        if not (active and WantsTestMode(topic)) or InCombatLockdown() then return end
        if kind == "solo" then
            if ns.GroupDemoStop then ns.GroupDemoStop() end
        elseif ns.GroupDemo then
            ns.GroupDemo(kind)
        end
    end,
    -- pages whose preview shows unit/group frames get the size choice at the button
    Options = function() return options end,
    -- boss frames / cast bars / arena: the running unit frame preview restarts with the new choice
    SetOption = function(key, value)
        options[key] = value
        if active and WantsTestMode(topic) and ns.TestMode and ns.TestMode.IsActive() and not InCombatLockdown() then
            ns.TestMode.Stop(true)
            ns.TestMode.Start(true)
            if groupKind == "solo" then
                if ns.GroupDemoStop then ns.GroupDemoStop() end
            elseif groupKind ~= "group" and ns.GroupDemo then
                ns.GroupDemo(groupKind)
            end
        end
    end,
    HasGroupSize = function(key) return key ~= nil and WantsTestMode(key) and ns.TestMode ~= nil end,
}

ns:On("PLAYER_REGEN_DISABLED", "Preview.lua:122", function()
    if active then Stop() end
end)
