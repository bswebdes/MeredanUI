-- Stat gains (#63, like RatingBuster): what a primary stat on an item brings you, right behind its
-- line ("+10 Agility [+0.5% Crit, +20 AP]" in the accent colour; green/red in the compare list), and
-- in the character window what each stat gives now. Equal values share one entry ("Crit, Dodge").
-- All numbers come from Forever's own formulas (GetCritChanceFromStat, GetAttackPowerForStat ...),
-- the ones Blizzard's character pane uses (Blizzard_UIPanels_Game/Camelot/PaperDollFrameStats.lua).
-- Item lines show the gain on top of what you have now: the formulas are not linear everywhere.
-- Spirit is left out: its regeneration has a fixed part, a per-point number would be wrong.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end
local L = ns.L

-- constants of Blizzard's Camelot paper doll (locals there)
local ARMOR_PER_AGILITY, BLOCK_VALUE_PER_STRENGTH, MANA_PER_INTELLECT = 2, 20, 15
local STAMINA_BREAK, INTELLECT_BREAK = 20, 20
local BLOCKERS = { WARRIOR = true, PALADIN = true, SHAMAN = true }
local NO_MANA = { WARRIOR = true, ROGUE = true }

local function Plain(v) return v ~= nil and not issecretvalue(v) end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if ok and Plain(v) and type(v) == "number" then return v end
end

local function Effective(stat)
    local _, effective = UnitStat("player", stat)
    if Plain(effective) then return effective end
end

-- what the formula gives for base + amount minus what it gives for base
local function Delta(fn, stat, base, amount)
    local a, b = Call(fn, stat, base + amount), Call(fn, stat, base)
    if a and b then return a - b end
    return 0
end

local function Pct(v)
    local text = v >= 1 and ("%.1f"):format(v) or ("%.2f"):format(v)
    return (text:gsub("0+$", ""):gsub("%.$", ""))
end

-- like the Camelot character pane: no max health modifier on top
local function HealthPerStamina() return Call(UnitHPPerStamina, "player") or 10 end

-- parts like "+0.5% Crit" for `amount` points of a stat on top of `base`; total = the whole stat
-- (character window: the breaks below 20 points count like in Blizzard's tooltip)
-- (negative amount: what losing those points costs, shown with "−")
local function Parts(stat, amount, base, total)
    local _, class = UnitClass("player")
    local list = {} -- { value = "+0.26%", labels = { "Crit", "Dodge" } }: equal values share one entry
    local sign = "+"
    if amount < 0 then sign, base, amount = "−", base + amount, -amount end
    local function Put(value, label)
        for _, e in ipairs(list) do
            if e.value == value then
                e.labels[#e.labels + 1] = label
                return
            end
        end
        list[#list + 1] = { value = value, labels = { label } }
    end
    local function Add(value, fmt, label)
        if value and value > 0.0001 then Put(sign .. fmt:gsub("^%+", ""):format(value), label) end
    end
    local function AddPct(value, label)
        if value and value >= 0.005 then Put(sign .. Pct(value) .. "%", label) end
    end
    if stat == 1 then -- Strength
        Add(Delta(GetAttackPowerForStat, 1, base, amount), "+%d", L["AP"])
        if BLOCKERS[class] then
            Add(math.floor((base + amount) / BLOCK_VALUE_PER_STRENGTH) - math.floor(base / BLOCK_VALUE_PER_STRENGTH), "+%d", L["Block"])
        end
    elseif stat == 2 then -- Agility
        AddPct(Delta(GetCritChanceFromStat, 2, base, amount) * 100, L["Crit"])
        local ap = Delta(GetAttackPowerForStat, 2, base, amount)
        local rap = Delta(GetRangedAttackPowerForStat, 2, base, amount)
        -- one "AP" for everyone: whichever attack power the stat raises more (warriors and hunters
        -- get ranged attack power from agility)
        Add(math.max(ap, rap), "+%d", L["AP"])
        Add(amount * ARMOR_PER_AGILITY, "+%d", L["Armor"])
        local dodge, current = Call(GetDodgeChanceFromAttribute), Effective(2)
        if dodge and current and current > 0 then
            AddPct(total and dodge * 100 or dodge * 100 / current * amount, L["Dodge"])
        end
    elseif stat == 3 then -- Stamina
        local points = total and (math.min(STAMINA_BREAK, amount) / HealthPerStamina() + math.max(0, amount - STAMINA_BREAK)) or amount
        Add(points * HealthPerStamina(), "+%d", L["Health"])
    elseif stat == 4 then -- Intellect
        if not NO_MANA[class] then
            local mana = total and (math.min(INTELLECT_BREAK, amount) + math.max(0, amount - INTELLECT_BREAK) * MANA_PER_INTELLECT)
                or amount * MANA_PER_INTELLECT
            Add(mana, "+%d", L["Mana"])
        end
        AddPct(Delta(GetSpellCritChanceFromStat, 4, base, amount) * 100, L["Spell crit"])
    end
    local parts = {} -- "+0.26% Crit, Dodge"
    for _, e in ipairs(list) do parts[#parts + 1] = e.value .. " " .. table.concat(e.labels, ", ") end
    return parts
end

-- Character window: what the whole stat gives right now ("+12.3% Crit, +240 AP ..."), or nil
function ns.StatGainsNow(stat)
    local effective = Effective(stat)
    if not effective or effective <= 0 then return nil end
    local parts = Parts(stat, effective, 0, true)
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

-- Item tooltips -------------------------------------------------------------------------------------

local names -- lowercase stat name -> index (SPELL_STAT1_NAME ... "Strength", "Stärke" ...)
local function StatIndex(name)
    if not names then
        names = {}
        for i = 1, 5 do
            local n = _G["SPELL_STAT" .. i .. "_NAME"]
            if n then names[n:lower()] = i end
        end
    end
    return names[name:lower()]
end

-- visible item tooltips only: other tooltips are often hidden scanners that read their own lines
local SHOWN = { GameTooltip = true, ItemRefTooltip = true, ShoppingTooltip1 = true, ShoppingTooltip2 = true }

local function Process(tooltip)
    if not (ns.db and ns.db.tooltipStatGains ~= false) then return end
    if not tooltip or tooltip:IsForbidden() then return end
    local name = tooltip:GetName()
    if not (name and SHOWN[name]) then return end
    for i = 2, tooltip:NumLines() do
        local line = _G[name .. "TextLeft" .. i]
        local text = line and line:GetText()
        -- a base stat line ("+10 Agility"); "[" = already done on this refresh
        if Plain(text) and text and not text:find("[", 1, true) then
            -- colour codes out first: the compare list colours only the number ("|cff00ff00+4|r Stamina")
            local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            -- also "-2 Agility" in Blizzard's "If you replace this item" list of the compare tooltip
            local signChar, num, statName = plain:match("^([%+%-])(%d+) (.+)$")
            local stat = statName and StatIndex(statName)
            local base = stat and Effective(stat)
            if stat and base then
                local amount = tonumber(num) * (signChar == "-" and -1 or 1)
                local parts = Parts(stat, amount, math.max(base, -amount), false)
                if #parts > 0 then
                    -- compare list: the bracket takes Blizzard's green/red of the number, else accent
                    local color = text:match("^(|c%x%x%x%x%x%x%x%x)") or (ns.UI and ns.UI.ACCENT_HEX) or "|cff8ecbb4"
                    line:SetText(text .. " " .. color .. "[" .. table.concat(parts, ", ") .. "]|r")
                end
            end
        end
    end
end

ns.AddTooltipPostCall(Enum.TooltipDataType.Item, Process)
-- The compare tooltip's "If you replace this item" lines come after the item (and after the post
-- call above). In Forever the client builds the compare tooltips itself (C_TooltipComparison.
-- CompareItem from GameTooltip_ShowCompareItem), so go over them again right after that call and
-- once more on the next frame in case the client fills them late. "[" keeps a line from being done
-- twice.
local function Shopping(owner)
    local tips = owner and owner.shoppingTooltips or { ShoppingTooltip1, ShoppingTooltip2 }
    for _, tooltip in ipairs(tips) do
        if tooltip and tooltip:IsShown() then
            Process(tooltip)
            tooltip:Show() -- longer lines: let the tooltip size itself again
        end
    end
end
if GameTooltip_ShowCompareItem then
    ns.Hook("Hook StatGains.lua:174", "GameTooltip_ShowCompareItem", function(self)
        local owner = self or GameTooltip
        Shopping(owner)
        ns.After("Timer StatGains.lua:177", 0, function() Shopping(owner) end)
    end)
end
