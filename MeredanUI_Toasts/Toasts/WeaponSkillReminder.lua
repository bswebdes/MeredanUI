-- Weapon skill reminder (Forever): equipping a weapon whose skill lags far behind the maximum
-- (or isn't learned at all) shows one toast. A low weapon skill means more misses, glancing
-- blows and parries, and it is easy to overlook after switching weapon type.
--
--   [icon] Swords 45/100
--          Too low for your level, you miss more often.
--
-- Once per weapon skill and session (again after /reload or on the next equip of another type).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local GAP = 25 -- skill points below the maximum before reminding
local SLOTS = { [16] = true, [17] = true, [18] = true } -- main hand, off hand, ranged

-- weapon item subclass -> skill line
local SKILL_OF_SUBCLASS = {
    [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54, [5] = 160, [6] = 229, [7] = 43, [8] = 55,
    [10] = 136, [13] = 473, [15] = 173, [16] = 176, [18] = 226, [19] = 228,
}

-- fallback skill lines: Forever lists fist weapons under Unarmed (no own "Fist Weapons" line)
local FALLBACK_SKILL = { [473] = 162 }

local reminded = {} -- skillID -> true (this session)

local function Enabled() return ns.db.weaponSkillReminder ~= false and ns.IS_FOREVER end

local function SkillLine(skillID)
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local info = C_SkillInfo.GetSkillLineInfo(i)
        if info and not info.isHeader and info.skillID == skillID then return info end
    end
end

local function CheckSlot(slot)
    local itemID = GetInventoryItemID("player", slot)
    if not itemID then return end
    local _, _, _, _, icon, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
    local skillID = classID == Enum.ItemClass.Weapon and SKILL_OF_SUBCLASS[subclassID]
    if not skillID or reminded[skillID] then return end
    local info = SkillLine(skillID) or (FALLBACK_SKILL[skillID] and SkillLine(FALLBACK_SKILL[skillID]))
    local title, text
    if not info then
        title = C_Item.GetItemSubClassInfo(classID, subclassID) or ""
        text = L["You haven't learned this weapon. A weapon master can teach it."]
    elseif info.maxRank > 0 and info.rank <= info.maxRank - GAP then
        title = ("%s %d/%d"):format(info.name, info.rank, info.maxRank)
        text = L["Too low for your level, you miss more often."]
    else
        return
    end
    reminded[skillID] = true
    if ns.AddToast then ns.AddToast({ title = title, text = text, icon = icon, color = ns.UI.ACCENT }) end
end

local function CheckAll()
    if not Enabled() or InCombatLockdown() or not (C_SkillInfo and C_SkillInfo.GetNumSkillLines) then return end
    for slot in pairs(SLOTS) do CheckSlot(slot) end
end

ns:On("PLAYER_LOGIN", "WeaponSkillReminder.lua:59", function()
    if not ns.IS_FOREVER then return end
    ns.After("Timer WeaponSkillReminder.lua:61", 6, CheckAll) -- after login, once toasts are ready
    ns:On("PLAYER_EQUIPMENT_CHANGED", "WeaponSkillReminder.lua:62", function(_, slot)
        if SLOTS[slot] then ns.After("Timer WeaponSkillReminder.lua:63", 0.5, CheckAll) end
    end)
    ns:On("PLAYER_REGEN_ENABLED", "WeaponSkillReminder.lua:65", CheckAll) -- weapon swapped in combat
end)
