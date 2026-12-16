-- Small comfort helpers (modelled on Leatrix Plus):
--   - Camera: maximum zoom-out distance, for everyone (only raised, never lowered)
--   - autoSummon (Comfort): accept summons out of combat after a short grace time (cancel = decline)
--   - autoResurrect (Comfort): accept resurrections unless the caster is in combat
--   - declineDuels (Comfort): decline duels, except from friends and guild members
--   - skipCinematics (Comfort): skip movies and in-game cinematics you have seen before
--     (remembered account-wide in MeredanUIDB.seenCinematics)
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local function On(key) return ns.db and ns.db[key] == true end

-- Camera ------------------------------------------------------------------------------------------

local MAX_ZOOM = 2.6 -- engine maximum; higher values are clamped

local function RaiseZoom()
    if InCombatLockdown() then return ns.AfterCombat(RaiseZoom) end
    local current = tonumber(GetCVar("cameraDistanceMaxZoomFactor")) or 0
    if current < MAX_ZOOM then ns.LookCVar("cameraDistanceMaxZoomFactor", tostring(MAX_ZOOM)) end
end
ns:On("PLAYER_LOGIN", "Comfort.lua:23", RaiseZoom)

-- Summon ------------------------------------------------------------------------------------------

local SUMMON_DELAY = 5 -- seconds to cancel by declining the popup

ns:On("CONFIRM_SUMMON", "Comfort.lua:29", function()
    if not On("autoSummon") or UnitAffectingCombat("player") then return end
    local who, where = C_SummonInfo.GetSummonConfirmSummoner(), C_SummonInfo.GetSummonConfirmAreaName()
    if not (ns.Readable(who) and ns.Readable(where)) then return end
    ns.Print(L["Accepting the summon from %s (%s) in %d seconds."]:format(who or "?", where or "?", SUMMON_DELAY))
    ns.After("Timer Comfort.lua:34", SUMMON_DELAY, function()
        if UnitAffectingCombat("player") then return end
        -- declined or replaced meanwhile: the summoner/area no longer match
        if C_SummonInfo.GetSummonConfirmTimeLeft() <= 0 then return end
        if C_SummonInfo.GetSummonConfirmSummoner() ~= who or C_SummonInfo.GetSummonConfirmAreaName() ~= where then return end
        C_SummonInfo.ConfirmSummon()
        StaticPopup_Hide("CONFIRM_SUMMON")
    end)
end)

-- Resurrection ------------------------------------------------------------------------------------

ns:On("RESURRECT_REQUEST", "Comfort.lua:46", function(_, caster)
    if not On("autoResurrect") or not ns.Readable(caster) or not caster then return end
    -- only players in combat are a risk (rezzed into a running fight); out-of-group casters read false
    if UnitAffectingCombat(caster) then return end
    AcceptResurrect()
    for _, which in ipairs({ "RESURRECT", "RESURRECT_NO_SICKNESS", "RESURRECT_NO_TIMER" }) do
        StaticPopup_Hide(which)
    end
end)

-- Duels -------------------------------------------------------------------------------------------

local function Trusted(name)
    if not name then return false end
    if C_FriendList.IsFriend and C_FriendList.GetFriendInfo and C_FriendList.GetFriendInfo(name) then return true end
    if IsInGuild() then
        for i = 1, GetNumGuildMembers() do
            local member = GetGuildRosterInfo(i)
            if member and Ambiguate(member, "none") == Ambiguate(name, "none") then return true end
        end
    end
    return false
end

ns:On("DUEL_REQUESTED", "Comfort.lua:70", function(_, name)
    if not On("declineDuels") or not ns.Readable(name) or Trusted(name) then return end
    CancelDuel()
    StaticPopup_Hide("DUEL_REQUESTED")
end)

-- Cinematics --------------------------------------------------------------------------------------

local function Seen()
    local db = _G["MeredanUIDB"]
    if type(db) ~= "table" then return nil end
    db.seenCinematics = db.seenCinematics or {}
    return db.seenCinematics
end

ns:On("PLAY_MOVIE", "Comfort.lua:85", function(_, movieID)
    local seen = Seen()
    if not (seen and movieID) then return end
    local key = "m" .. movieID
    if seen[key] and On("skipCinematics") then
        -- MovieFrame started it in the same event: finish it one frame later
        ns.After("Timer Comfort.lua:91", 0, function()
            if MovieFrame and MovieFrame:IsShown() and MovieFrame.FinishMovie then MovieFrame:FinishMovie() end
        end)
    end
    seen[key] = true
end)

ns:On("CINEMATIC_START", "Comfort.lua:98", function(_, canBeCancelled)
    local seen = Seen()
    if not seen then return end
    local key = "c" .. (C_Map.GetBestMapForUnit("player") or 0) .. ":" .. (GetSubZoneText() or "")
    if seen[key] and canBeCancelled and On("skipCinematics") then
        ns.After("Timer Comfort.lua:103", 0.1, function()
            if InCinematic() and CinematicFrame_CancelCinematic then CinematicFrame_CancelCinematic() end
        end)
    end
    seen[key] = true
end)

-- Carrot on a Stick (#197, Forever, Comfort): equipped in a trinket slot when mounting, the trinket
-- that was there goes back on when dismounting. Gear can't change in combat (knocked off the
-- mount): then right after combat. The swapped trinket is kept per character (reload while riding).
local CARROT = 11122
local CARROT_SLOT = 14 -- second trinket slot, the first keeps its trinket

local function CarrotSlot()
    for _, slot in ipairs({ 13, 14 }) do
        if GetInventoryItemID("player", slot) == CARROT then return slot end
    end
end

local carrotQueued
local function UpdateCarrot()
    if not (ns.IS_FOREVER and On("carrotOnMount") and ns.char) then return end
    if InCombatLockdown() then
        if not carrotQueued then
            carrotQueued = true
            ns.AfterCombat(function() carrotQueued = false; UpdateCarrot() end)
        end
        return
    end
    if UnitIsDeadOrGhost("player") or UnitOnTaxi("player") then return end
    -- gear can't change while casting: a Hearthstone used on the mount dismounts and casts at
    -- once (BUG-011) - wait until the cast is over (UNIT_SPELLCAST_STOP below)
    local cast, channel = UnitCastingInfo("player"), UnitChannelInfo("player")
    if issecretvalue(cast) or issecretvalue(channel) or cast or channel then return end
    if IsMounted() then
        if CarrotSlot() or C_Item.GetItemCount(CARROT) == 0 then return end
        ns.char.carrotSwap = { slot = CARROT_SLOT, link = GetInventoryItemLink("player", CARROT_SLOT) }
        C_Item.EquipItemByName(CARROT, CARROT_SLOT)
        return
    end
    local swap = ns.char.carrotSwap
    if not swap then return end
    -- the carrot is no longer in its slot: swapped back, or moved by hand - done either way.
    -- The swap is only forgotten here, so a swap the game refused is tried again later.
    if CarrotSlot() ~= swap.slot or not swap.link or C_Item.GetItemCount(swap.link) == 0 then
        ns.char.carrotSwap = nil
        return
    end
    C_Item.EquipItemByName(swap.link, swap.slot)
end
-- Dismounting waits a moment: the Hearthstone's cast starts right after the dismount
ns:On("PLAYER_MOUNT_DISPLAY_CHANGED", "Comfort.lua:Carrot", function()
    if IsMounted() then UpdateCarrot() else ns.After("Timer Comfort.lua:Carrot", 0.3, UpdateCarrot) end
end)
ns:On("PLAYER_EQUIPMENT_CHANGED", "Comfort.lua:CarrotGear", function()
    if ns.char and ns.char.carrotSwap and not IsMounted() then UpdateCarrot() end
end)
for _, event in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
    ns:On(event, "Comfort.lua:CarrotCast", function(_, unit)
        if unit == "player" and ns.char and (ns.char.carrotSwap or IsMounted()) then UpdateCarrot() end
    end)
end
ns:On("PLAYER_ENTERING_WORLD", "Comfort.lua:CarrotLogin", UpdateCarrot)
