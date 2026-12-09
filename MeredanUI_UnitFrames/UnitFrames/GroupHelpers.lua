-- Small group helpers:
--   - Auto-accept invites from friends (incl. Battle.net) and guild members (default off).
--   - Ready check: toast when food, flask or augment rune is missing (Forever: food, elixir or flask).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

-- Invites -------------------------------------------------------------------------------------

local function Trusted(guid)
    if not guid or issecretvalue(guid) then return false end
    return C_FriendList.IsFriend(guid) or C_BattleNet.GetGameAccountInfoByGUID(guid) ~= nil
        or (IsInGuild() and IsGuildMember(guid))
end

ns:On("PARTY_INVITE_REQUEST", "GroupHelpers.lua:16", function(_, name, _, _, _, _, _, guid, questSessionActive)
    if ns.db.autoInvite ~= true or questSessionActive or not Trusted(guid) then return end
    AcceptGroup()
    ns.After("Timer GroupHelpers.lua:19", 0, function() StaticPopup_Hide("PARTY_INVITE") end)
    if not issecretvalue(name) and name then ns.Print(L["Accepted group invite from %s."]:format(name)) end
end)

-- Ready check ----------------------------------------------------------------------------------

local FOOD_ICON = 136000 -- "Well Fed" icon, used by almost all food buffs
-- Forever: classic elixirs count like flasks (battle/guardian elixirs, Flask of the Titans ...)
local FLASK_NAMES = ns.IS_FOREVER and { "Flask", "Fläschchen", "Elixir", "Elixier" }
    or { "Flask", "Phial", "Fläschchen", "Phiole" }
local RUNE_NAMES = { "Augment", "Augmentation" }

local function HasAny(name, list)
    for _, word in ipairs(list) do
        if name:find(word, 1, true) then return true end
    end
end

-- Only readable auras count (own buffs are readable out of combat)
local function MissingConsumables()
    local food, flask, rune = false, false, false
    local wellFed = C_Spell.GetSpellName(19705)
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then return {} end
    for i = 1, 255 do
        if C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
            and C_Secrets.ShouldUnitAuraIndexBeSecret("player", i, "HELPFUL") then break end
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        local name, icon = aura.name, aura.icon
        if not issecretvalue(name) and not issecretvalue(icon) and name then
            if icon == FOOD_ICON or name == wellFed then food = true end
            if HasAny(name, FLASK_NAMES) then flask = true end
            if HasAny(name, RUNE_NAMES) then rune = true end
        end
    end
    local missing = {}
    if not food then missing[#missing + 1] = L["Food"] end
    if not flask then missing[#missing + 1] = ns.IS_FOREVER and L["Elixir or flask"] or L["Flask"] end
    if not rune and not ns.IS_FOREVER then missing[#missing + 1] = L["Augment rune"] end -- no runes in Forever
    return missing
end

ns:On("READY_CHECK", "GroupHelpers.lua:61", function()
    if ns.db.readyCheckReminder == false or InCombatLockdown() then return end
    local missing = MissingConsumables()
    if #missing == 0 then return end
    local text = L["Missing: %s"]:format(table.concat(missing, ", "))
    local toast = { title = L["Ready check"], text = text, icon = 136000, color = { 0.95, 0.3, 0.25 } }
    if not (ns.AddToast and ns.AddToast(toast)) then ns.Print(text) end
end)
