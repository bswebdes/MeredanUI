-- Damage numbers with a spell icon (#105, prototype, "/mui fct" turns it on and off).
-- Blizzard's own floating damage numbers can't take an icon (the game draws them, no API), so this
-- turns them off and draws look-alike numbers above the hit enemy, with the spell in front.
-- Which spell: the game doesn't say. UNIT_COMBAT gives target, school and the (secret) amount only,
-- so the spell is matched from the player's own casts:
--   1. a DoT of ours on that enemy, same school, whose next tick is due now (+-TICK_WINDOW)
--   2. a cast of ours at that enemy a moment ago (direct damage, also projectiles)
--   3. physical without a cast: auto attack, no icon
--   anything else, or two DoTs due at once: a neutral icon (we don't guess)
-- The amount stays secret: it's only shown, never computed with. In a group every player's damage
-- arrives here too, so there Blizzard's numbers come back.
local _, ns = ...

local TICK_WINDOW = 0.45 -- measured: ticks land within +-0.2 s of the expected time
local CAST_WINDOW = 0.15 -- melee abilities: measured, the hit lands in the same moment as the cast
local TRAVEL_WINDOW = 1.6 -- spells and shots in flight
local RISE, LIFE = 60, 1.2
local NEUTRAL_ICON = 134400 -- question mark
local PHYSICAL = 1

-- DoTs: first rank's spell ID (the name finds every rank), tick interval, duration, school
-- (1 physical, 4 fire, 8 nature, 32 shadow, 64 arcane), and whether casting it also hits right away.
-- A DoT without a hit of its own never claims the hit after its cast (measured: Rend took the melee
-- swing that followed it). Classic values; channels tick like DoTs.
local DOTS = {
    { 172, 3, 18, 32 },           -- Corruption
    { 980, 2, 24, 32 },           -- Curse of Agony
    { 18265, 3, 30, 32 },         -- Siphon Life
    { 348, 3, 15, 4, true },      -- Immolate (hit + periodic part)
    { 689, 1, 5, 32 },            -- Drain Life (channel)
    { 1120, 3, 15, 32 },          -- Drain Soul (channel)
    { 589, 3, 18, 32 },           -- Shadow Word: Pain
    { 15407, 1, 3, 32 },          -- Mind Flay (channel)
    { 2944, 3, 24, 32 },          -- Devouring Plague
    { 1978, 3, 15, 8 },           -- Serpent Sting
    { 8921, 3, 12, 64, true },    -- Moonfire (hit + periodic part)
    { 5570, 2, 12, 8 },           -- Insect Swarm
    { 1822, 3, 9, 1, true },      -- Rake (hit + bleed)
    { 1079, 2, 12, 1 },           -- Rip
    { 1943, 2, 16, 1 },           -- Rupture
    { 703, 3, 18, 1 },            -- Garrote
    { 772, 3, 21, 1 },            -- Rend
    { 8050, 3, 12, 4, true },     -- Flame Shock (hit + periodic part)
}

local dotByName = {}   -- spell name -> { interval, duration, school }
local dots = {}        -- guid -> { [name] = { spellID, next, ends, interval, school } }
local lastCast = {}    -- guid -> { spellID, time }
local pool, active = {}, {}
local driver = CreateFrame("Frame")

local function Enabled() return ns.db and ns.db.fctIcons == true end
local function Active() return Enabled() and not IsInGroup() end

local function Readable(v) return not (issecretvalue and issecretvalue(v)) end

-- Blizzard's damage numbers off while ours run (temporary, the player's own setting stays)
local function SyncBlizzardNumbers()
    if InCombatLockdown() then return ns.AfterCombat(SyncBlizzardNumbers) end
    ns.LookCVar("floatingCombatTextCombatDamage_v2", Active() and "0" or nil)
end

-- Display -----------------------------------------------------------------------------------------

local SCHOOL_COLOR = {
    [1] = { 1, 1, 1 }, [2] = { 1, 0.9, 0.5 }, [4] = { 1, 0.5, 0.15 }, [8] = { 0.4, 1, 0.4 },
    [16] = { 0.5, 0.9, 1 }, [32] = { 0.75, 0.55, 1 }, [64] = { 1, 0.55, 1 },
}

local function Acquire()
    local f = table.remove(pool)
    if f then return f end
    f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(1, 1)
    f:SetFrameStrata("MEDIUM")
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetPoint("LEFT", f.icon, "RIGHT", 3, 0)
    return f
end

local function Show(unit, amount, school, crit, iconID)
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit(unit)
    if not plate then return end
    local f = Acquire()
    local size = crit and 30 or 22
    f.text:SetFont(ns.FontFor and ns.FontFor("bold") or ns.STYLE.font, size, "OUTLINE")
    local c = SCHOOL_COLOR[school] or SCHOOL_COLOR[1]
    f.text:SetTextColor(c[1], c[2], c[3])
    pcall(f.text.SetText, f.text, amount) -- secret: shown, never read
    f.icon:SetSize(size, size)
    f.icon:SetShown(iconID ~= nil)
    if iconID then f.icon:SetTexture(iconID) end
    f.icon:ClearAllPoints()
    f.icon:SetPoint("CENTER", f, "CENTER", iconID and -size / 2 or 0, 0)
    if not iconID then
        f.text:ClearAllPoints()
        f.text:SetPoint("CENTER", f, "CENTER")
    else
        f.text:ClearAllPoints()
        f.text:SetPoint("LEFT", f.icon, "RIGHT", 3, 0)
    end
    f.plate, f.age = plate, 0
    f.x = math.random(-25, 25) -- several numbers at once don't stack on one spot
    f:ClearAllPoints()
    f:SetPoint("BOTTOM", plate, "TOP", f.x, 10)
    f:SetAlpha(1)
    f:Show()
    active[#active + 1] = f
    driver:Show()
end

driver:Hide()
driver:SetScript("OnUpdate", function(self, elapsed)
    for i = #active, 1, -1 do
        local f = active[i]
        f.age = f.age + elapsed
        local p = f.age / LIFE
        if p >= 1 or not f.plate:IsVisible() then
            f:Hide()
            table.remove(active, i)
            pool[#pool + 1] = f
        else
            f:SetPoint("BOTTOM", f.plate, "TOP", f.x, 10 + RISE * p)
            f:SetAlpha(p < 0.7 and 1 or (1 - (p - 0.7) / 0.3))
        end
    end
    if #active == 0 then self:Hide() end
end)

-- Matching ----------------------------------------------------------------------------------------

local function SpellIcon(spellID) return spellID and C_Spell.GetSpellTexture(spellID) end

-- Developer log (only with DevLog loaded): one line per hit, to tune the windows from real fights.
-- DevLogDB.current.fct, newest last, at most 3000 lines.
local function Note(...)
    if not (DevLogDB and DevLogDB.current) then return end
    local list = DevLogDB.current.fct
    if not list then
        list = {}
        DevLogDB.current.fct = list
    end
    local parts = { ("%.3f"):format(GetTime()) }
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    list[#list + 1] = table.concat(parts, " ")
    if #list > 3000 then table.remove(list, 1) end
end

local function Match(guid, school, now)
    -- 1. DoTs of ours on this enemy, same school, tick due now
    local due, dueCount = nil, 0
    local list = dots[guid]
    if list then
        for name, d in pairs(list) do
            if now > d.ends + 1 then
                list[name] = nil
            elseif d.school == school and math.abs(now - d.next) <= TICK_WINDOW then
                due, dueCount = d, dueCount + 1
            end
        end
    end
    -- 2. a cast at this enemy a moment ago (a DoT's first hit counts here too, e.g. Immolate)
    local cast = lastCast[guid]
    local fresh = cast and (now - cast.time) <= ((school == PHYSICAL) and CAST_WINDOW or TRAVEL_WINDOW)
    local short = guid:match("%-(%x+)$") or guid
    if dueCount == 1 and not fresh then
        Note("DOT", short, school, due.spellID, ("off=%.3f"):format(now - due.next))
        due.next = now + due.interval -- follow the real rhythm
        return SpellIcon(due.spellID)
    end
    if dueCount > 1 or (dueCount == 1 and fresh) then
        Note("AMBIG", short, school, "dots=" .. dueCount, "cast=" .. tostring(fresh and cast.spellID))
        -- no re-aligning here: if the hit was the cast, the DoT's real tick still comes (measured)
        return NEUTRAL_ICON -- two candidates: no guessing
    end
    if fresh then
        Note("CAST", short, school, cast.spellID, ("after=%.3f"):format(now - cast.time))
        lastCast[guid] = nil
        return SpellIcon(cast.spellID)
    end
    -- nearest DoT of ours on this enemy, to see how far off a missed tick was
    local nearest
    for _, d in pairs(list or {}) do
        local off = now - d.next
        if not nearest or math.abs(off) < math.abs(nearest) then nearest = off end
    end
    if school == PHYSICAL then
        Note("AUTO", short, school, nearest and ("dotoff=%.3f"):format(nearest) or "")
        return nil -- auto attack
    end
    Note("UNKNOWN", short, school, nearest and ("dotoff=%.3f"):format(nearest) or "")
    return NEUTRAL_ICON
end

local function OnCombat(_, unit, action, flag, amount, school)
    if not Active() or not Readable(unit) or type(unit) ~= "string" then return end
    if not unit:find("^nameplate") then return end -- the target also arrives as its nameplate
    if not Readable(action) or action ~= "WOUND" then return end
    local guid = UnitGUID(unit)
    if not guid or not Readable(guid) or not Readable(school) then return end
    local crit = Readable(flag) and flag == "CRITICAL"
    Show(unit, amount, school, crit, Match(guid, school, GetTime()))
end

local function OnCast(_, unit, _, spellID)
    if not Active() or not Readable(spellID) then return end
    local guid = UnitGUID(unit == "pet" and "pettarget" or "target")
    if not guid or not Readable(guid) then return end
    local now = GetTime()
    local name = C_Spell.GetSpellName(spellID)
    local dot = name and dotByName[name]
    Note("SPELL", guid:match("%-(%x+)$") or guid, spellID, name)
    -- a pure DoT has no hit of its own: the hit after it belongs to something else
    if not dot or dot[4] then lastCast[guid] = { spellID = spellID, time = now } end
    if dot then
        dots[guid] = dots[guid] or {}
        dots[guid][name] = { spellID = spellID, next = now + dot[1], ends = now + dot[2],
            interval = dot[1], school = dot[3] }
    end
end

local function Toggle()
    ns.db.fctIcons = not ns.db.fctIcons
    SyncBlizzardNumbers()
    ns.Print(ns.db.fctIcons and "Damage numbers with spell icons: on (solo only)" or "Damage numbers with spell icons: off")
end

ns:On("PLAYER_LOGIN", function()
    for _, d in ipairs(DOTS) do
        local name = C_Spell.GetSpellName(d[1])
        if name then dotByName[name] = { d[2], d[3], d[4], d[5] } end
    end
    ns:On("UNIT_COMBAT", OnCombat)
    ns:On("UNIT_SPELLCAST_SUCCEEDED", function(event, unit, ...)
        if unit == "player" or unit == "pet" then OnCast(event, unit, ...) end
    end)
    ns:On("GROUP_ROSTER_UPDATE", SyncBlizzardNumbers)
    ns:On("NAME_PLATE_UNIT_REMOVED", function(_, unit)
        local guid = UnitGUID(unit)
        if guid and Readable(guid) and UnitIsDead(unit) then dots[guid], lastCast[guid] = nil, nil end
    end)
    SyncBlizzardNumbers()
    -- prototype: hidden from /mui help
    ns.AddCommand("fct", nil, Toggle)
end)
