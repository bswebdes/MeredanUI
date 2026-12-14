-- Attack with abilities (Comfort: attackWithAbilities): pressing a harmful spell on a mUI action
-- button also starts auto attack on a hostile target, like Retail. Out of mana/energy the spell
-- fails, but the auto attack still runs.
--
-- How: a secure wrapper on each button's OnClick (restricted code, works in combat). For a harmful
-- spell in the button's action slot it redirects the click to a macro
--     /startattack [@target,harm,nodead,nostealth]   (auto attack would break stealth before an opener)
--     /cast <spell name(rank)>
-- Addons can't read mana at click time, so this happens on every press, not only when out of mana.
-- Spell names come from a list built out of combat (restricted code can't look names up); a spell
-- missing from it simply keeps the normal button behaviour. Crowd control and utility spells (Sap,
-- Polymorph, Hunter's Mark ...), stances/forms and the auto attack toggles themselves are never redirected.
-- Hunters: autoRangedCombat makes /startattack switch between melee and Auto Shot (Blizzard's own
-- gamepad bar relies on the same CVar). When a shot fails (cooldown, no mana) only /startattack ran,
-- and that started melee at range (#195): shots (RANGED) also cast "!Auto Shot", which keeps it on
-- and does nothing up close, where melee stays.
-- Lists from the spell attributes of the Forever build (research/autoattack-flags: RANGED_SLOT =
-- ranged shots; traps, no-threat spells and breakable crowd control = never).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local LAB = LibStub("LibActionButton-1.0")
-- the redirect uses a virtual mouse button "muiattack" (attributes *type-muiattack / *macrotext-muiattack)
local MAX_SLOT = 200

-- Rank 1 IDs; matched by name, so every rank counts
local NEVER = {
    6603, 75, 5019,                 -- Attack, Auto Shot, Shoot (wand): toggles
    6770, 1776, 2094, 921, 1725,    -- Sap, Gouge, Blind, Pick Pocket, Distract
    118, 28271, 28272, 2855,        -- Polymorph (+ turtle, pig), Detect Magic
    19503, 19386, 1130, 1513,       -- Scatter Shot, Wyvern Sting, Hunter's Mark, Scare Beast
    5782, 710, 1098,                -- Fear, Banish, Enslave Demon
    2637, 339, 2908,                -- Hibernate, Entangling Roots, Soothe Animal
    9484, 605, 453, 2096,           -- Shackle Undead, Mind Control, Mind Soothe, Mind Vision
    2878, 20066,                    -- Turn Undead, Repentance
    5246,                           -- Intimidating Shout
    2480, 7919, 7918, 2764,         -- Shoot Bow/Crossbow/Gun, Throw: toggles
    781, 1543, 1221404,             -- Disengage (stops attack), Flare, Enchanted Flare (no threat)
    1499, 13809, 13795, 13813,      -- Freezing, Frost, Immolation, Explosive Trap (would pull)
    28270, 8122, 5484, 1277331, 1277455, -- Polymorph: Cow, Psychic Scream, Howl of Terror, Chastise, Confounding Flash
}

-- Hunter shots (rank 1 IDs): start Auto Shot instead of melee
local RANGED = {
    19434, 3044, 3674, 5116, 14274, -- Aimed, Arcane, Black Arrow, Concussive, Distracting Shot
    2643, 3043, 1978, 1310687,      -- Multi-Shot, Scorpid Sting, Serpent Sting, Sniper Shot
    19801, 3034,                    -- Tranquilizing Shot, Viper Sting
}
local AUTO_SHOT = 75

local controller
local wrapped = setmetatable({}, { __mode = "k" })

local function Enabled() return ns.db and ns.db.attackWithAbilities ~= false end

-- restricted pre-click body: decide per press whether to redirect
local PRE = [[
    if button ~= "LeftButton" or not owner:GetAttribute("enabled") then return end
    if IsModifiedClick("PICKUPACTION") then return end
    if self:GetAttribute("type") ~= "action" then return end
    local kind, id = GetActionInfo(self:GetAttribute("action"))
    if kind ~= "spell" or not id then return end
    local name = string.match(owner:GetAttribute("spells") or "", ";" .. id .. "=([^;]+);")
    if not name or not PlayerCanAttack("target") then return end
    local cast = owner:GetAttribute("mouseover") and "/cast [@mouseover,harm,nodead][] " or "/cast "
    local text = "/startattack [@target,harm,nodead,nostealth]\n"
    local autoShot = owner:GetAttribute("autoshot")
    if autoShot and string.match(owner:GetAttribute("ranged") or "", ";" .. id .. ";") then
        text = text .. "/cast [@target,harm,nodead] !" .. autoShot .. "\n"
    end
    self:SetAttribute("*type-muiattack", "macro")
    self:SetAttribute("*macrotext-muiattack", text .. cast .. name)
    return "muiattack"
]]

local function ExcludedNames()
    local names = {}
    for _, id in ipairs(NEVER) do
        local name = C_Spell.GetSpellName(id)
        if name then names[name] = true end
    end
    -- stances and forms (warrior, druid, rogue stealth ...): Forever may flag them harmful, and a
    -- stance on an action bar then started auto attack on every switch
    for i = 1, GetNumShapeshiftForms() do
        local spellID = select(4, GetShapeshiftFormInfo(i))
        local name = spellID and C_Spell.GetSpellName(spellID)
        if name then names[name] = true end
    end
    return names
end

local function LowRank(id)
    if not (C_SpellBook.FindSpellBookSlotForSpell and C_SpellBook.IsSpellBookItemLowRank) then return false end
    local slot, bank = C_SpellBook.FindSpellBookSlotForSpell(id, false, false, false, false)
    return slot and C_SpellBook.IsSpellBookItemLowRank(slot, bank) or false
end

-- "Arcane Shot(Rank 3)" for ranked spells, so a lower rank on the bar stays that rank. A plain
-- name casts the highest rank: fine for the top rank, so a low rank without its rank text (spell
-- text not loaded yet) is skipped until SPELL_TEXT_UPDATE rebuilds the list.
local function CastName(id)
    local name = C_Spell.GetSpellName(id)
    if not name or name:find("[;=]") then return nil end
    local sub = C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id)
    if type(sub) == "string" and sub:find("%d") then return ("%s(%s)"):format(name, sub) end
    if LowRank(id) then return nil end
    return name
end

local function BuildList()
    if InCombatLockdown() then return ns.AfterCombat(BuildList) end
    if not controller then return end
    local excluded = ExcludedNames()
    local rangedNames = {}
    for _, id in ipairs(RANGED) do
        local name = C_Spell.GetSpellName(id)
        if name then rangedNames[name] = true end
    end
    local parts, ranged, seen = { ";" }, { ";" }, {}
    for slot = 1, MAX_SLOT do
        if C_ActionBar.HasAction(slot) then
            local kind, id = GetActionInfo(slot)
            if kind == "spell" and id and not seen[id] then
                seen[id] = true
                local name = C_Spell.GetSpellName(id)
                if name and not excluded[name] and C_Spell.IsSpellHarmful(id) then
                    local cast = CastName(id)
                    if cast then
                        parts[#parts + 1] = id .. "=" .. cast .. ";"
                        if rangedNames[name] then ranged[#ranged + 1] = id .. ";" end
                    end
                end
            end
        end
    end
    controller:SetAttribute("spells", table.concat(parts))
    controller:SetAttribute("ranged", table.concat(ranged))
    local autoShot = select(2, UnitClass("player")) == "HUNTER" and C_Spell.GetSpellName(AUTO_SHOT)
    controller:SetAttribute("autoshot", autoShot and not autoShot:find("[;\n]") and autoShot or nil)
end

local function WrapButtons()
    if InCombatLockdown() then return ns.AfterCombat(WrapButtons) end
    for button in pairs(LAB:GetAllButtons()) do
        local name = button:GetName()
        if not wrapped[button] and name and name:find("^MeredanUI") then
            controller:WrapScript(button, "OnClick", PRE)
            wrapped[button] = true
        end
    end
end

function ns.ApplyAttackWithAbilities()
    if not controller then return end
    if InCombatLockdown() then return ns.AfterCombat(ns.ApplyAttackWithAbilities) end
    local on = Enabled()
    controller:SetAttribute("enabled", on or nil)
    controller:SetAttribute("mouseover", (ns.db and ns.db.mouseoverHeal) or nil)
    if on and select(2, UnitClass("player")) == "HUNTER" then
        ns.LookCVar("autoRangedCombat", "1") -- melee up close, Auto Shot at range
    end
    if on then
        WrapButtons()
        BuildList()
    end
end

local pending
local function BuildSoon()
    if pending then return end
    pending = true
    ns.After("Timer AutoAttack.lua:140", 0.5, function()
        pending = false
        if Enabled() then BuildList() end
    end)
end

ns:On("PLAYER_LOGIN", "AutoAttack.lua:146", function()
    controller = CreateFrame("Frame", "MeredanUIAttackController", UIParent, "SecureHandlerBaseTemplate")
    -- after the bars are built (ActionBars.lua, also PLAYER_LOGIN)
    ns.After("Timer AutoAttack.lua:149", 0, ns.ApplyAttackWithAbilities)
    -- mouseover casting switched: the macro follows it
    if ns.ApplyMouseoverCast then ns.Hook("Hook AutoAttack.lua:151", ns, "ApplyMouseoverCast", ns.ApplyAttackWithAbilities) end
end)
ns:On("ACTIONBAR_SLOT_CHANGED", "AutoAttack.lua:153", BuildSoon)
ns:On("SPELLS_CHANGED", "AutoAttack.lua:154", BuildSoon)
ns:On("LEARNED_SPELL_IN_SKILL_LINE", "AutoAttack.lua:155", BuildSoon)
ns:On("PLAYER_ENTERING_WORLD", "AutoAttack.lua:156", BuildSoon)
ns:On("SPELL_TEXT_UPDATE", "AutoAttack.lua:157", BuildSoon)
ns:On("UPDATE_SHAPESHIFT_FORMS", "AutoAttack.lua:158", BuildSoon)

-- developer log only (DevLog is never in a release): what Auto Shot, melee and the shots do per press
-- (#195: spamming a shot on cooldown seemed to restart Auto Shot every time)
if DevLog and select(2, UnitClass("player")) == "HUNTER" then
    local function Log(...) DevLog("AutoAttack", ("%.3f"):format(GetTime()), ...) end
    local watch = CreateFrame("Frame")
    for _, event in ipairs({ "START_AUTOREPEAT_SPELL", "STOP_AUTOREPEAT_SPELL", "PLAYER_ENTER_COMBAT", "PLAYER_LEAVE_COMBAT", "UI_ERROR_MESSAGE" }) do
        watch:RegisterEvent(event)
    end
    watch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    watch:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
    watch:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
    watch:SetScript("OnEvent", function(_, event, ...)
        if event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_FAILED" then
            local _, _, spellID = ...
            Log(event, spellID, C_Spell.GetSpellName(spellID) or "?")
        elseif event == "UNIT_SPELLCAST_SENT" then
            local _, _, _, spellID = ...
            Log(event, spellID, C_Spell.GetSpellName(spellID) or "?")
        elseif event == "UI_ERROR_MESSAGE" then
            local _, message = ...
            Log(event, message)
        else
            Log(event)
        end
    end)
end
