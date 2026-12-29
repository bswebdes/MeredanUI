-- Stats for the character window (player and pet): same groups and entries as Blizzard's
-- PAPERDOLL_STATCATEGORIES, but computed ourselves. Many values can be secret
-- (SecretWhenUnitStatsRestricted): what needs no maths is still shown live (the game formats secret
-- values), every other row keeps its last readable value (WithLast).
--
-- ns.Char.StatRows(unit) -> { { header = "General", group = "general" }, { label, value, color, tip = function() ... } ... }
-- ns.Char.Resistances(unit) -> { { name, value, color, icon } x 5 }
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L
local Char = ns.Char

local GREEN = { 0.43, 0.82, 0.47 }
local RED = { 0.9, 0.35, 0.35 }

local function Secret(...)
    for i = 1, select("#", ...) do
        if issecretvalue(select(i, ...)) then return true end
    end
    return false
end

local function Pct(v) return (("%.1f %%"):format(v):gsub("%.", L["DECIMAL_SEPARATOR"], 1)) end
local function Num(v) return BreakUpLargeNumbers and BreakUpLargeNumbers(v) or tostring(v) end

-- Tooltip for a row: title + lines (nil lines are skipped, " " = gap). Long explanations get a
-- minimum width like Blizzard's pane, otherwise they wrap into a narrow column.
local function Tip(title, ...)
    local lines, long = {}, false
    for i = 1, select("#", ...) do
        local line = select(i, ...)
        if line then
            lines[#lines + 1] = line
            if #line > 60 then long = true end
        end
    end
    -- no gap at the end (an explanation after it was missing)
    while lines[#lines] == " " do lines[#lines] = nil end
    return function()
        GameTooltip:SetText(title, 1, 1, 1)
        if long then GameTooltip:SetMinimumWidth(270) end
        for _, line in ipairs(lines) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
    end
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok or issecretvalue(a) or issecretvalue(b) then return nil end
    return a, b
end

-- Blizzard's own explanation texts (GlobalStrings, already localized) as the Camelot character
-- pane uses them (Blizzard_UIPanels_Game/Camelot/PaperDollFrameStats.lua). nil if the string is
-- missing, a value is secret or the format does not fit.
local function Explain(name, ...)
    local text = _G[name]
    if type(text) ~= "string" then return nil end
    for i = 1, select("#", ...) do
        if issecretvalue(select(i, ...)) then return nil end
    end
    local ok, result = pcall(format, text, ...)
    if ok then return result end
end

local function PlayerClass() return select(2, UnitClass("player")) end

-- class variant first (WARRIOR_AGILITY_TOOLTIP), then the default one
local function ClassString(fmt, fallback)
    local name = fmt:format(PlayerClass())
    if _G[name] then return name end
    return fallback
end

local function BuffColor(pos, neg)
    if neg and neg < 0 then return RED end
    if pos and pos > 0 then return GREEN end
end

-- Groups ---------------------------------------------------------------------------------------

local function General(rows, unit)
    local health = UnitHealthMax(unit)
    rows[#rows + 1] = { label = HEALTH, value = Num(health) }
    -- Item level: average of equipped gear
    if unit == "player" then
        local best, equipped = GetAverageItemLevel()
        if equipped and not Secret(equipped, best) and equipped > 0 then
            rows[#rows + 1] = { label = L["Item level"], value = tostring(math.floor(equipped)),
                tip = best and best > equipped + 0.5 and Tip(L["Item level"] .. " " .. math.floor(equipped),
                    L["With your best items from your bags: %d"]:format(math.floor(best))) or nil }
        end
    end
    local powerType, token = UnitPowerType(unit)
    if unit == "player" or (unit == "pet" and select(2, UnitClass("player")) == "WARLOCK") then
        local max = UnitPowerMax(unit, powerType)
        if not Secret(max) and max > 0 then
            rows[#rows + 1] = { label = _G[token] or MANA, value = Num(max) }
        end
    end
    local _, run, _, swim = GetUnitSpeed(unit)
    if not Secret(run, swim) and run then
        local speed = (unit == "player" and IsSwimming() and swim or run) / 7 * 100
        rows[#rows + 1] = { label = Char.G("STAT_MOVEMENT_SPEED", "Speed"), value = ("%d %%"):format(speed + 0.5) }
    end
end

-- constants of Blizzard's Camelot paper doll (locals there)
local ARMOR_PER_AGILITY, BLOCK_VALUE_PER_STRENGTH, MANA_PER_INTELLECT = 2, 20, 15
local STAMINA_BREAK, INTELLECT_BREAK, SPIRIT_STANDING = 20, 20, 0.75
local STAT_KEYS = { "STRENGTH", "AGILITY", "STAMINA", "INTELLECT", "SPIRIT" }

-- the same sentence Blizzard's pane shows for a primary stat (PaperDollFrame_SetStatTooltip2)
local function PrimaryText(i, effective)
    local class = PlayerClass()
    local name = ClassString("%s_" .. STAT_KEYS[i] .. "_TOOLTIP", "DEFAULT_" .. STAT_KEYS[i] .. "_TOOLTIP")
    local melee = class == "WARRIOR" or class == "ROGUE"
    if i == 1 then
        return Explain(name, Call(GetAttackPowerForStat, 1, effective) or 0, math.floor(effective / BLOCK_VALUE_PER_STRENGTH))
    elseif i == 2 then
        local crit = (Call(GetCritChanceFromStat, 2, effective) or 0) * 100
        local ap, rap = Call(GetAttackPowerForStat, 2, effective) or 0, Call(GetRangedAttackPowerForStat, 2, effective) or 0
        local armor, dodge = effective * ARMOR_PER_AGILITY, (Call(GetDodgeChanceFromAttribute) or 0) * 100
        if class == "ROGUE" or class == "HUNTER" then return Explain(name, crit, ap, rap, armor, dodge) end
        if class == "DRUID" then return Explain(name, crit, effective, armor, dodge) end
        if class == "WARRIOR" then return Explain(name, crit, rap, armor, dodge) end
        return Explain(name, crit, armor, dodge)
    elseif i == 3 then
        local health = math.min(STAMINA_BREAK, effective)
            + (math.max(STAMINA_BREAK, effective) - STAMINA_BREAK) * (Call(UnitHPPerStamina, "player") or 10)
        return Explain(name, tostring(health))
    elseif i == 4 then
        local spellCrit = (Call(GetSpellCritChanceFromStat, 4, effective) or 0) * 100
        if melee then return Explain(name, spellCrit) end
        local mana = math.min(INTELLECT_BREAK, effective) + (math.max(INTELLECT_BREAK, effective) - INTELLECT_BREAK) * MANA_PER_INTELLECT
        return Explain(name, tostring(mana), spellCrit)
    elseif i == 5 then
        local healthSpirit = Call(GetHealthRegenFromSpirit)
        local manaSpirit, health, mana = Call(GetManaRegenFromSpirit), Call(GetHealthRegen), Call(GetManaRegen)
        if not (healthSpirit and health) then return nil end
        local text
        if melee then
            text = Explain(name, healthSpirit * SPIRIT_STANDING * 5, health * 5)
        elseif manaSpirit and mana then
            text = Explain(name, healthSpirit * SPIRIT_STANDING * 5, manaSpirit * 5, health * 5, mana * 5)
        end
        if text and type(SPIRIT_STANDING_WARNING) == "string" then text = text .. "\n\n" .. SPIRIT_STANDING_WARNING end
        return text
    end
end

local function Primary(rows, unit)
    for i = 1, 5 do
        local _, effective, pos, neg = UnitStat(unit, i)
        local name = _G["SPELL_STAT" .. i .. "_NAME"] or ("Stat " .. i)
        if Secret(effective, pos, neg) then
            rows[#rows + 1] = { label = name, value = Num(effective) }
        else
            local base = effective - pos - neg
            local lines = {}
            if pos ~= 0 or neg ~= 0 then
                lines[#lines + 1] = ("%s %d  %s  %s"):format(L["Base"], base, pos > 0 and ("|cff6ed278+" .. pos .. "|r") or "",
                    neg < 0 and ("|cffe65959" .. neg .. "|r") or "")
            end
            -- Blizzard's explanation; without it what the stat gives right now (#63, Tooltip/StatGains.lua)
            local text = unit == "player" and PrimaryText(i, effective)
            if text then
                if #lines > 0 then lines[#lines + 1] = " " end
                lines[#lines + 1] = text
            else
                local gains = unit == "player" and ns.StatGainsNow and ns.StatGainsNow(i)
                if gains then lines[#lines + 1] = gains end
            end
            rows[#rows + 1] = {
                label = name, value = Num(effective), color = BuffColor(pos, neg),
                tip = #lines > 0 and Tip(name .. " " .. effective, unpack(lines)) or nil,
            }
        end
    end
end

local function DamageText(low, high)
    return ("%d–%d"):format(math.max(math.floor(low), 1), math.ceil(high))
end

-- the same for secret values: no maths, the format does the rounding
local function LiveDamage(low, high) return ("%.0f–%.0f"):format(low, high) end

-- Weapon skill line under the damage tooltip, like Blizzard's pane (CharacterDamageFrame_OnEnter)
local SKILL_BY_SUBCLASS -- Enum.ItemWeaponSubclass -> skill line ID
local function WeaponSkillLine(slot)
    local S = Enum.ItemWeaponSubclass
    if not (S and C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID) then return nil end
    if not SKILL_BY_SUBCLASS then
        SKILL_BY_SUBCLASS = {
            [S.Sword1H] = 43, [S.Axe1H] = 44, [S.Bows] = 45, [S.Guns] = 46, [S.Mace1H] = 54, [S.Sword2H] = 55,
            [S.Staff] = 136, [S.Mace2H] = 160, [S.Axe2H] = 172, [S.Dagger] = 173, [S.Thrown] = 176,
            [S.Crossbow] = 226, [S.Wand] = 228, [S.Polearm] = 229, [S.Unarmed] = 162,
        }
    end
    local skillID
    if PlayerClass() == "DRUID" and GetShapeshiftForm() ~= 0 then
        skillID = 3014 -- feral
    else
        local itemID = GetInventoryItemID("player", slot)
        if not itemID then
            skillID = slot == INVSLOT_MAINHAND and 162 or nil -- unarmed
        else
            local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
            if classID == Enum.ItemClass.Weapon then skillID = SKILL_BY_SUBCLASS[subclassID] end
        end
    end
    local info = skillID and Call(C_SkillInfo.GetSkillLineInfoByID, skillID)
    if not (info and info.name and info.rank and info.maxRank) then return nil end
    if issecretvalue(info.modifier) then return nil end
    local rank = (info.modifier and info.modifier ~= 0) and ("%d (%+d)/%d"):format(info.rank, info.modifier, info.maxRank)
        or ("%d/%d"):format(info.rank, info.maxRank)
    local label = Explain("WEAPON_SKILL_PAPERDOLLFRAME_FORMAT", info.name) or info.name
    return label .. " " .. rank
end

-- Blizzard's attack power sentence (PaperDollFrame_SetAttackPower)
local function AttackPowerText(unit, total, ranged)
    local bonus = BreakUpLargeNumbers(math.max(total, 0) / 14)
    if unit == "pet" then
        local extra = Call(ComputePetBonus, "PET_BONUS_AP_CONVERSION", 100)
        return Explain("MELEE_ATTACK_POWER_PET_" .. PlayerClass() .. "_TOOLTIP", bonus, extra)
    end
    if ranged then return Explain("RANGED_ATTACK_POWER_TOOLTIP", bonus) end
    local override = Call(GetOverrideSpellPowerByAP)
    if override and override > 0 then
        return Explain("MELEE_ATTACK_POWER_SPELL_POWER_TOOLTIP", bonus, BreakUpLargeNumbers(total * override + 0.5))
    end
    return Explain(ClassString("%s_MELEE_ATTACK_POWER_TOOLTIP", "MELEE_ATTACK_POWER_TOOLTIP"), bonus)
end

local function Weapons(rows, unit)
    local minMain, maxMain, minOff, maxOff, pos, neg = UnitDamage(unit)
    local label = unit == "pet" and DAMAGE or Char.G("INVTYPE_WEAPONMAINHAND", "Main hand")
    if Secret(minMain, maxMain) then
        rows[#rows + 1] = { label = label, value = LiveDamage(minMain, maxMain) }
        if unit == "player" and IsDualWielding() then
            rows[#rows + 1] = { label = Char.G("INVTYPE_WEAPONOFFHAND", "Off hand"), value = LiveDamage(minOff, maxOff) }
        end
    elseif minMain then
        local speed, offSpeed = UnitAttackSpeed(unit)
        local tip
        if not Secret(speed) and speed and speed > 0 then
            tip = Tip(label, ("%s %.2f"):format(Char.G("WEAPON_SPEED", "Speed"), speed),
                ("%s %.1f"):format(L["DPS"], (minMain + maxMain) / 2 / speed),
                unit == "player" and WeaponSkillLine(INVSLOT_MAINHAND) or nil)
        end
        rows[#rows + 1] = { label = label, value = DamageText(minMain, maxMain), color = not Secret(pos, neg) and BuffColor(pos, neg) or nil, tip = tip }
        if unit == "player" and IsDualWielding() and not Secret(minOff, maxOff) and minOff and maxOff > 0 then
            rows[#rows + 1] = { label = Char.G("INVTYPE_WEAPONOFFHAND", "Off hand"), value = DamageText(minOff, maxOff),
                tip = (not Secret(offSpeed) and offSpeed) and Tip(Char.G("INVTYPE_WEAPONOFFHAND", "Off hand"),
                    ("%s %.2f"):format(Char.G("WEAPON_SPEED", "Speed"), offSpeed), WeaponSkillLine(INVSLOT_OFFHAND)) or nil }
        end
    end
    if unit == "player" and IsRangedWeapon and IsRangedWeapon() then
        local speed, low, high = UnitRangedDamage(unit)
        if Secret(speed, low, high) then
            rows[#rows + 1] = { label = Char.G("INVTYPE_RANGED", "Ranged"), value = LiveDamage(low, high) }
        elseif high and high > 0 then
            rows[#rows + 1] = { label = Char.G("INVTYPE_RANGED", "Ranged"), value = DamageText(low, high),
                tip = speed > 0 and Tip(Char.G("INVTYPE_RANGED", "Ranged"), ("%s %.2f"):format(Char.G("WEAPON_SPEED", "Speed"), speed),
                    ("%s %.1f"):format(L["DPS"], (low + high) / 2 / speed), WeaponSkillLine(INVSLOT_RANGED)) or nil }
        end
    end
    local ap, apPos, apNeg = UnitAttackPower(unit)
    if not Secret(ap, apPos, apNeg) and ap then
        local total = ap + apPos + apNeg
        if total > 0 then
            rows[#rows + 1] = { label = Char.G("STAT_ATTACK_POWER", "Attack power"), value = Num(total), color = BuffColor(apPos, apNeg),
                tip = Tip(Char.G("STAT_ATTACK_POWER", "Attack power") .. " " .. total,
                    AttackPowerText(unit, total) or L["Adds %.1f damage per second."]:format(total / 14)) }
        end
    end
    if unit == "player" and IsRangedWeapon and IsRangedWeapon() then
        local rap, rPos, rNeg = UnitRangedAttackPower(unit)
        if not Secret(rap, rPos, rNeg) and rap then
            local total = rap + rPos + rNeg
            if total > 0 then
                rows[#rows + 1] = { label = Char.G("RANGED_ATTACK_POWER", "Ranged attack power"), value = Num(total), color = BuffColor(rPos, rNeg),
                    tip = Tip(Char.G("RANGED_ATTACK_POWER", "Ranged attack power") .. " " .. total,
                        AttackPowerText(unit, total, true) or L["Adds %.1f damage per second."]:format(total / 14)) }
            end
        end
    end
end

-- Highest readable value of several queries (like Blizzard: melee, ranged, spell ...)
local function MaxOf(...)
    local best
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v and not issecretvalue(v) and (not best or v > best) then best = v end
    end
    return best
end

-- Sum of readable values; nil as soon as one is secret (some are secret in combat)
local function Sum(...)
    local total = 0
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v ~= nil and issecretvalue(v) then return nil end
        total = total + (v or 0)
    end
    return total
end

-- only lines for values above 0 (like Blizzard), nil when the value is missing
local function IfPositive(value, name, ...)
    if value and value > 0 then return Explain(name, value, ...) end
end

local RANGED_CLASSES = { WARRIOR = true, HUNTER = true, ROGUE = true }

local function Modifiers(rows, unit)
    local function Add(label, value, tip)
        if value and not issecretvalue(value) and value > 0 then rows[#rows + 1] = { label = label, value = Pct(value), tip = tip } end
    end
    if unit == "player" then
        local ranged = RANGED_CLASSES[PlayerClass()]
        local ratingHit = Call(GetCombatRatingBonus, CR_HIT_MELEE)
        local melee = Sum(ratingHit, Call(GetHitModifier))
        local offhand = Sum(ratingHit, Call(GetOffhandHitModifier))
        local rangedHit = Sum(Call(GetCombatRatingBonus, CR_HIT_RANGED), Call(GetRangedHitModifier))
        local spellHit = Sum(Call(GetCombatRatingBonus, CR_HIT_SPELL), Call(GetSpellHitModifier))
        local hitLabel = Char.G("STAT_HIT_CHANCE", "Hit")
        local hit = MaxOf(melee, rangedHit, spellHit)
        Add(hitLabel, hit, hit and Tip(hitLabel .. " " .. Pct(hit),
            IfPositive(melee, "CR_HIT_MELEE_TOOLTIP"),
            (offhand and offhand ~= melee and IsDualWielding()) and IfPositive(offhand, "CR_HIT_OFFHAND_TOOLTIP") or nil,
            ranged and IfPositive(rangedHit, "CR_HIT_RANGED_TOOLTIP") or nil,
            IfPositive(spellHit, "CR_HIT_SPELL_TOOLTIP"),
            Explain(ClassString("CR_%s_HIT_CAP_TOOLTIP", "CR_DEFAULT_HIT_CAP_TOOLTIP"), UnitLevel("player"))))

        local spellCrit
        for school = 2, 7 do spellCrit = MaxOf(spellCrit, Call(GetSpellCritChance, school)) end
        local meleeCrit, rangedCrit = Call(GetCritChance), Call(GetRangedCritChance)
        local critLabel = Char.G("STAT_CRITICAL_STRIKE", "Critical strike")
        local crit = MaxOf(meleeCrit, rangedCrit, spellCrit)
        Add(critLabel, crit, crit and Tip(critLabel .. " " .. Pct(crit),
            meleeCrit and Explain("STAT_CRIT_MELEE", meleeCrit) or nil,
            (ranged and rangedCrit) and Explain("STAT_CRIT_RANGED", rangedCrit) or nil,
            spellCrit and Explain("STAT_CRIT_SPELL", spellCrit) or nil,
            " ", Explain(ClassString("STAT_%s_CRIT_BONUS", "STAT_CRIT_BONUS"))))

        local meleeHaste, spellHaste = Call(GetMeleeHaste), Call(UnitSpellHaste, unit)
        local rangedBase, ammo = Call(GetRangedHaste)
        local rangedHaste = Sum(rangedBase, ammo)
        local hasteLabel = Char.G("STAT_HASTE", "Haste")
        local haste = MaxOf(meleeHaste, rangedHaste, spellHaste)
        Add(hasteLabel, haste, haste and Tip(hasteLabel .. " " .. Pct(haste),
            IfPositive(meleeHaste, "CR_HASTE_MELEE_TOOLTIP"),
            ranged and IfPositive(rangedHaste, "CR_HASTE_RANGED_TOOLTIP") or nil,
            IfPositive(spellHaste, "CR_HASTE_SPELL_TOOLTIP")))

        local expertise = Call(GetExpertise)
        if expertise and expertise > 0 then
            local label = Char.G("STAT_EXPERTISE", "Expertise")
            rows[#rows + 1] = { label = label, value = tostring(expertise),
                tip = Tip(label .. " " .. expertise, Explain("CR_EXPERTISE_TOOLTIP", ("%.1f%%"):format(expertise))) }
        end
        local armorPen = Call(GetArmorPenetration)
        local penLabel = Char.G("STAT_ARMOR_PENETRATION", "Armor penetration")
        Add(penLabel, armorPen, armorPen and Tip(penLabel .. " " .. Pct(armorPen), Explain("ARMOR_PENETRATION_TOOLTIP", armorPen)))
        local spellPower
        for school = 2, 7 do
            local v = Call(GetSpellBonusDamage, school)
            if v then spellPower = spellPower and math.min(spellPower, v) or v end
        end
        if spellPower and spellPower > 0 then rows[#rows + 1] = { label = Char.G("STAT_SPELLPOWER", "Spell power"), value = Num(spellPower) } end
        local healing = Call(GetSpellBonusHealing)
        if healing and healing > 0 then
            rows[#rows + 1] = { label = Char.G("STAT_SPELLHEALING", "Healing"), value = Num(healing) }
        end
        local pen = Call(GetSpellPenetration)
        if pen and pen > 0 then
            rows[#rows + 1] = { label = Char.G("STAT_SPELL_PENETRATION", "Spell penetration"), value = Num(pen) }
        end
    else
        local meleeCrit, spellCrit = Call(GetPetCritChance)
        local critLabel = Char.G("STAT_CRITICAL_STRIKE", "Critical strike")
        Add(critLabel, meleeCrit, meleeCrit and Tip(critLabel .. " " .. Pct(meleeCrit),
            Explain("STAT_CRIT_MELEE", meleeCrit), spellCrit and Explain("STAT_CRIT_SPELL", spellCrit) or nil,
            " ", Explain(ClassString("STAT_%s_PET_CRIT_BONUS", "STAT_CRIT_BONUS"))))
    end
end

local function Defense(rows, unit)
    if unit == "player" then
        local base, mod = UnitDefenseSkill(unit)
        if not Secret(base, mod) and base then
            local label = Char.G("DEFENSE", "Defense")
            local max = UnitLevel(unit) * 5
            local extra = math.max(base + mod - max, 0) * 0.04 -- Blizzard: 0.04 % per point above the cap
            rows[#rows + 1] = { label = label, value = ("%d/%d"):format(base + mod, max), color = BuffColor(mod, mod),
                tip = Tip(label .. " " .. (base + mod), Explain("DEFAULT_STATDEFENSE_TOOLTIP", extra, extra)) }
        end
        local function Add(label, value, line)
            if value and value > 0 then rows[#rows + 1] = { label = label, value = Pct(value), tip = Tip(label .. " " .. Pct(value), line) } end
        end
        local dodge = Call(GetDodgeChance)
        Add(Char.G("STAT_DODGE", "Dodge"), dodge, dodge and Explain("CR_DODGE_BASE_STAT_TOOLTIP", dodge))
        if C_PaperDollInfo.OffhandHasShield and C_PaperDollInfo.OffhandHasShield() then
            local block = Call(GetBlockChance)
            Add(Char.G("STAT_BLOCK", "Block"), block, block and Explain("STAT_BLOCK_VALUE_FLAT_TOOLTIP", block, Call(GetShieldBlock) or 0))
        end
        local parry = Call(GetParryChance)
        Add(Char.G("STAT_PARRY", "Parry"), parry, parry and Explain("CR_PARRY_BASE_STAT_TOOLTIP", parry))
    elseif unit == "pet" then
        local dodge = Call(GetPetDodgeChance)
        if dodge and dodge > 0 then rows[#rows + 1] = { label = Char.G("STAT_DODGE", "Dodge"), value = Pct(dodge) } end
    end
    local base, effective = UnitArmor(unit)
    local label = Char.G("STAT_ARMOR", "Armor")
    if Secret(base, effective) then
        rows[#rows + 1] = { label = label, value = Num(effective) }
    elseif effective then
        local effectiveness = C_PaperDollInfo.GetArmorEffectiveness and Call(C_PaperDollInfo.GetArmorEffectiveness, effective, UnitEffectiveLevel(unit))
        local reduction, line = effectiveness and effectiveness * 100, nil
        if reduction then
            if unit == "pet" then
                line = Explain("STAT_ARMOR_PET_TOOLTIP", reduction, Call(ComputePetBonus, "PET_BONUS_ARMOR", 100) or 0)
            else
                line = Explain("STAT_ARMOR_TOOLTIP", reduction)
            end
        end
        local target = C_PaperDollInfo.GetArmorEffectivenessAgainstTarget and Call(C_PaperDollInfo.GetArmorEffectivenessAgainstTarget, effective)
        rows[#rows + 1] = { label = label, value = Num(effective), color = effective > base and GREEN or nil,
            tip = Tip(label .. " " .. Num(effective), line,
                target and " " or nil, target and Explain("STAT_ARMOR_TARGET_TOOLTIP", target * 100) or nil,
                " ", Explain("ARMOR_MAX_EFFECTIVENESS_TOOLTIP")) }
    end
end

-- Group look (#102): header colour, icon and a soft tint behind the group (Doll.lua FillStats)
Char.STAT_GROUPS = {
    general = { text = { 0.71, 0.70, 0.67 }, tint = { 0.6, 0.59, 0.56 }, icon = "Heart" },
    attributes = { text = { 0.9, 0.76, 0.36 }, icon = "Star" },
    weapons = { text = { 0.94, 0.54, 0.36 }, icon = "EmoteTHREATEN" },
    modifiers = { text = { 0.94, 0.54, 0.36 }, icon = "Bolt" },
    spell = { text = { 0.71, 0.55, 0.91 }, icon = "Bolt" },
    defense = { text = { 0.44, 0.66, 0.91 }, icon = "RoleTank" },
}
-- pure casters: their modifiers are mostly spell stats
local CASTERS = { MAGE = true, PRIEST = true, WARLOCK = true }

-- Rows that need maths (attack power, hit, crit, defense, dodge ...) can't be read while the game locks
-- the stats. They keep the last readable value, so the window neither empties nor jumps in a fight.
-- Forgotten when the gear or the pet changes: then the old numbers would be wrong.
local last = { player = {}, pet = {} } -- unit -> group key -> rows
ns:On("PLAYER_EQUIPMENT_CHANGED", "Stats.lua: gear", function() wipe(last.player) end)
ns:On("UNIT_PET", "Stats.lua: pet", function(_, owner) if owner == "player" then wipe(last.pet) end end)

local function WithLast(rows, unit, key, Fill)
    local new = {}
    Fill(new, unit)
    if not Secret(select(2, UnitStat(unit, 1))) then
        last[unit][key] = new
    elseif last[unit][key] then
        local live = {}
        for _, row in ipairs(new) do live[row.label] = row end
        local merged = {}
        for _, row in ipairs(last[unit][key]) do
            merged[#merged + 1] = live[row.label] or row
            live[row.label] = nil
        end
        for _, row in ipairs(new) do
            if live[row.label] then merged[#merged + 1] = row end
        end
        new = merged
    end
    for _, row in ipairs(new) do rows[#rows + 1] = row end
end

function Char.StatRows(unit)
    local rows = {}
    local function Header(text, group) rows[#rows + 1] = { header = text, group = group } end
    if unit == "pet" then
        Header(Char.G("STAT_CATEGORY_GENERAL", "General"), "general")
        WithLast(rows, unit, "general", General)
        Header(Char.G("STAT_CATEGORY_COMBAT", "Combat"), "weapons")
        WithLast(rows, unit, "defense", Defense) -- armor (and dodge) first, like Blizzard
        WithLast(rows, unit, "weapons", Weapons)
        WithLast(rows, unit, "modifiers", Modifiers)
        return rows
    end
    Header(Char.G("STAT_CATEGORY_GENERAL", "General"), "general")
    WithLast(rows, unit, "general", General)
    Header(Char.G("STAT_CATEGORY_PRIMARY_ATTRIBUTES", "Attributes"), "attributes")
    WithLast(rows, unit, "primary", Primary)
    Header(Char.G("STAT_CATEGORY_WEAPONS", "Weapons"), "weapons")
    WithLast(rows, unit, "weapons", Weapons)
    local before = #rows
    Header(Char.G("STAT_CATEGORY_MODIFIERS", "Modifiers"), CASTERS[select(2, UnitClass(unit))] and "spell" or "modifiers")
    WithLast(rows, unit, "modifiers", Modifiers)
    if #rows == before + 1 then rows[#rows] = nil end -- drop empty group
    Header(Char.G("STAT_CATEGORY_DEFENSE", "Defense"), "defense")
    WithLast(rows, unit, "defense", Defense)
    return rows
end

-- Resistances via Enum.Damageclass: { enum name, fallback name, color };
-- DAMAGE_SCHOOL<n> = enum value + 1 (3 Fire ... 7 Arcane)
local RESISTANCES = {
    { "Arcane", "Arcane", { 0.79, 0.72, 1 } }, { "Fire", "Fire", { 0.88, 0.34, 0.18 } },
    { "Frost", "Frost", { 0.37, 0.66, 0.91 } }, { "Nature", "Nature", { 0.37, 0.75, 0.29 } },
    { "Shadow", "Shadow", { 0.6, 0.35, 0.78 } },
}

function Char.Resistances(unit)
    local list = {}
    for _, def in ipairs(RESISTANCES) do
        local class = Enum.Damageclass and Enum.Damageclass[def[1]]
        local value
        if class then
            local _, effective = UnitResistance(unit, class)
            value = effective
        end
        local name = (class and _G["DAMAGE_SCHOOL" .. (class + 1)]) or L[def[2]]
        local plain = value ~= nil and not issecretvalue(value)
        -- Blizzard's line: expected resistance against a caster of your level (ExpectedSpellResistance)
        local level = UnitLevel(unit)
        local tip = plain and class and level and level > 0
            and Explain("RESISTANCE_TOOLTIP_SUBTEXT", _G["RESISTANCE_TYPE" .. class] or name, level, math.floor(0.75 * value / (level * 5) * 100))
        list[#list + 1] = { name = name, value = plain and tostring(value) or "–", color = def[3], tip = tip or nil }
    end
    return list
end
