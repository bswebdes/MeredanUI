-- Test mode: shows unit frames without a target, with animated bars and class resource and
-- sample auras in place. Out of combat only; entering combat ends it.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

-- oUF queues tag updates for 0.1 s and calls fs:UpdateTag() without checking: a string untagged in
-- between (preview start) has no UpdateTag any more. A no-op keeps the queued call harmless; Tag()
-- puts the real one back.
local function NoUpdate() end
local function Untag(frame, fs)
    frame:Untag(fs)
    fs.UpdateTag = NoUpdate
end
local L = ns.L

local ELEMENTS = { "Health", "Power", "ClassPower", "Stagger", "RaidTargetIndicator", "Castbar", "CombatIndicator",
    "SummonIndicator" }
local CAST_TIME = 2.5 -- seconds per test cast
local TEST_MAX_HEALTH = { player = 180000, target = 2400000 } -- for the health text

-- Sample auras per frame, one group per aura row: { icon, time left, stacks, dispel type, foreign }
-- Enough to fill the rows. above = above the frame, oneRow = single row (debuffs),
-- foreign = debuff from another player (gray).
local SAMPLE_AURAS = {
    player = {
        { size = "aura", oneRow = true, icons = {
            { 136139, "12", nil, "Curse" }, { 136007, "8", 3, "Poison" }, { 136071, "5", nil, "Magic" },
            { 136113, "21", nil, "Disease" }, { 132302, "14", 2, "Bleed" }, { 136091, "3" },
            { 136022, "9", nil, "Magic" }, { 136020, "17", nil, "Curse" }, { 136025, "2m" },
            { 136033, "30", nil, "Magic" },
        } },
        -- like the real row: one row from the left, shortest first; the longest ones don't fit
        { size = "buff", above = true, oneRow = true, right = true, icons = {
            { 132294, "4" }, { 458733, "5" }, { 136114, "7" }, { 132307, "12" }, { 136103, "15" },
            { 458737, "19" }, { 136088, "22" }, { 134712, "25" }, { 132306, "33" }, { 136012, "38" },
            { 136101, "45" }, { 132285, "1m" },
        } },
    },
    targettarget = {
        { size = "aura", oneRow = true, icons = {
            { 136139, "18", 6 }, { 136007, "9", 3, "Poison" }, { 136071, "4", nil, "Magic" },
        } },
    },
    focus = {
        { size = "aura", oneRow = true, icons = {
            { 132302, "14" }, { 136139, "22", nil, nil, true }, { 136007, "9", 3, nil, true },
        } },
        { size = "aura", oneRow = true, right = true, helpful = true, icons = {
            { 136075, "20", nil, "Magic" },
        } },
    },
    boss1 = {
        { size = "aura", oneRow = true, icons = {
            { 132302, "18" }, { 132297, "12", 2 }, { 236270, "6" }, { 136091, "14", nil, nil, true },
        } },
        -- right: purgeable buff (band) and important ones (shield, enrage)
        { size = "aura", oneRow = true, right = true, helpful = true, icons = {
            { 135940, "8" }, { 132117, "9" }, { 136075, "20", nil, "Magic" },
        } },
    },
    target = {
        { size = "aura", oneRow = true, icons = {
            { 132302, "18" }, { 132297, "12", 2 }, { 236270, "6" }, { 132298, "3" },
            { 136139, "22", nil, nil, true }, { 136007, "9", 3, nil, true }, { 136091, "14", nil, nil, true },
            { 136022, "5", nil, nil, true }, { 136025, "11", nil, nil, true },
        } },
        { size = "buff", above = true, icons = {
            { 132117, "9", nil, "Enrage" }, { 136075, "20", nil, "Magic" },
        } },
    },
}

local active = false
local ticker
local previews = {}

-- Same arrangement as real aura rows: start inside, grow outward, buffs up, debuffs down.
local function CreatePreviewAuras(unit, frame)
    local S = frame.Sizes
    local list = {}
    -- "only your debuffs" (Settings > Buffs & debuffs): others' debuffs stay out of the preview too
    local ownKey = (unit:match("^boss") and "Boss") or (unit:match("^arena") and "BG") or ({ target = "Target", targettarget = "ToT", focus = "Focus" })[unit]
    local ownOnly = ownKey and ns.db["auraOwn" .. ownKey] == true

    for _, group in ipairs(SAMPLE_AURAS[unit]) do
        -- right = from the other side (enemy buffs on focus/boss rows),
        -- helpful = second aura row, no debuff band
        local far, outward = S.far, -S.dir
        if group.right then far, outward = S.near, S.dir end
        local size = S[group.size]
        local step = size + S.auraSpacing
        local width = group.above and S.buffWidth or S.debuffWidth
        local inset = group.above and S.buffInset or S.debuffInset
        local perLine = math.max(math.floor((width + S.auraSpacing + 0.01) / step), 1)
        local vertical = group.above and "BOTTOM" or "TOP"
        local edge = group.above and "TOP" or "BOTTOM"
        local y0 = group.above and S.aurasAbove or -S.aurasBelow
        local up = group.above and 1 or -1
        local icons = {}
        for _, data in ipairs(group.icons) do
            if not (ownOnly and data[5] and not group.above and not group.helpful) then icons[#icons + 1] = data end
        end
        -- as many as the settings show (auras per row: buffs / debuffs, side frames: buffs on the right)
        local limit = (group.right and (S.sideBuffs or (group.above and S.buffCount)))
            or (group.above and S.buffCount)
            or S.sideDebuffs or S.debuffCount or S.auraCount
        for i, data in ipairs(icons) do
            if group.oneRow and i > perLine then break end
            if limit and i > limit then break end
            local column, line = (i - 1) % perLine, math.floor((i - 1) / perLine)
            local button = CreateFrame("Button", nil, frame)
            button:EnableMouse(false)
            button:SetSize(size, size)
            button:SetPoint(vertical .. far, frame, edge .. far, (inset + column * step) * outward, y0 + line * step * up)
            button.Icon = button:CreateTexture(nil, "BORDER")
            button.Icon:SetAllPoints()
            button.Icon:SetTexture(data[1])
            button.Time = button:CreateFontString(nil, "OVERLAY")
            button.Count = button:CreateFontString(nil, "OVERLAY")
            -- Band like real auras: debuffs (except foreign) and auras with a dispel type
            local dispelBand = (data[4] or (not group.above and not group.helpful and not data[5])) and "preview" or nil
            ns.StyleAuraButton(frame.AuraRows[group.helpful and 2 or 1], button, { desaturate = data[5], dispelBand = dispelBand })
            button.Time:SetText(data[2])
            button.Count:SetText(data[3] and tostring(data[3]) or "")

            -- Color the band by dispel type, as Blizzard does for real auras
            local dispel = data[4] and frame.colors.dispel[data[4]]
            if dispel then
                for _, edge in ipairs(button.FrameBorder) do edge:SetVertexColor(dispel:GetRGB()) end
            end
            list[#list + 1] = button
        end
    end
    return list
end

-- Aura counts changed live (settings): the sample auras get rebuilt at the new size
function ns.RefreshTestAuras()
    local shown = {}
    for unit, list in pairs(previews) do
        if list[1] and list[1]:IsShown() then shown[unit] = true end
        for _, button in ipairs(list) do button:Hide() end
        previews[unit] = nil
    end
    if not active then return end
    for unit in pairs(shown) do
        local frame = (ns.frames and ns.frames[unit]) or (ns.smallFrames and ns.smallFrames[unit])
            or (ns.sideFrames and ns.sideFrames[unit])
        if frame and frame.Sizes then
            previews[unit] = CreatePreviewAuras(unit, frame)
            for _, button in ipairs(previews[unit]) do button:Show() end
        end
    end
end

local startedSmall -- small/side frames of the running test (Start), restored by Stop

-- Preview options from the settings window (Core/Preview.lua): boss frames, cast bars, arena column
local function Option(key, default)
    local options = ns.Preview and ns.Preview.Options and ns.Preview.Options()
    local value = options and options[key]
    if value == nil then return default end
    return value
end

-- Small frames (pet, target of target) and side frames (focus, bosses): name, health, power;
-- side frames also get a castbar and raid marker (boss 1-5 show markers 1-5).
local SMALL_ELEMENTS = { "Health", "Power", "Castbar", "RaidTargetIndicator" }

local function SmallName(unit)
    if unit == "pet" then return L["Test Pet"] end
    local boss = unit:match("^boss(%d)$")
    if boss then return L["Boss %d"]:format(boss) end
    return UnitName("player")
end

local function StartSmall(unit, frame)
    for _, element in ipairs(SMALL_ELEMENTS) do
        if frame[element] then frame:DisableElement(element) end
    end
    if SAMPLE_AURAS[unit] then
        for _, auras in ipairs(frame.AuraRows) do auras:Hide() end
        previews[unit] = previews[unit] or CreatePreviewAuras(unit, frame)
        for _, button in ipairs(previews[unit]) do button:Show() end
    end
    Untag(frame, frame.NameText)
    Untag(frame, frame.HealthText)
    UnregisterUnitWatch(frame)
    frame:Show()

    frame.NameText:SetText(SmallName(unit))
    frame.Health:SetMinMaxValues(0, 1)
    frame.Health:Show()
    local boss = unit:match("^boss(%d)$")
    frame.Health:SetStatusBarColor((boss and frame.colors.reaction[2] or frame.colors.health):GetRGB())
    ns.ColorBarBackground(frame.Health)
    if frame.Power then
        frame.Power:SetMinMaxValues(0, 1)
        frame.Power:Show()
        frame.Power:SetStatusBarColor(frame.colors.power[boss and "ENERGY" or "FOCUS"]:GetRGB())
        ns.ColorBarBackground(frame.Power)
    end
    if frame.Castbar then
        frame.Castbar:SetMinMaxValues(0, 1)
        frame.Castbar.Text:SetText(L["Test Spell"])
        frame.Castbar.Icon:SetTexture(135807)
    end
    if frame.RaidTargetIndicator then
        frame.RaidTargetIndicator:SetSpriteSheetCell(tonumber(boss) or 8, 4, 4)
        frame.RaidTargetIndicator:Show()
    end
end

local function StopSmall(unit, frame)
    for _, button in ipairs(previews[unit] or {}) do button:Hide() end
    for _, auras in ipairs(frame.AuraRows or {}) do auras:Show() end
    frame:Tag(frame.NameText, frame.NameText.tagString)
    frame:Tag(frame.HealthText, frame.HealthText.tagString)
    RegisterUnitWatch(frame)
    for _, element in ipairs(SMALL_ELEMENTS) do
        if frame[element] then frame:EnableElement(element) end
    end
    frame:UpdateAllElements("MeredanTestEnd")
end

local function AnimateSmall(unit, frame, t)
    local phase = unit == "pet" and 4 or (tonumber(unit:match("%d$")) or 1)
    local health = 0.6 + 0.4 * math.sin(t * 0.9 + phase)
    frame.Health:SetValue(health)
    frame.HealthText:SetFormattedText("%d%%", health * 100)
    if frame.Power then frame.Power:SetValue(0.5 + 0.5 * math.sin(t * 1.6 + phase)) end
    -- Test casts alternate with pauses, every second one uninterruptible (gray)
    local castbar = frame.Castbar
    if castbar then
        local cycle = (t + phase) % (2 * CAST_TIME)
        castbar:SetShown(cycle < CAST_TIME and Option("castbars", true))
        local progress = cycle / CAST_TIME
        castbar:SetValue(progress)
        castbar.Time:SetFormattedText("%.1f", math.max(1 - progress, 0) * CAST_TIME)
        if castbar.Shield then castbar.Shield:SetAlpha(math.floor((t + phase) / (2 * CAST_TIME)) % 2) end
    end
end

-- Pet, target of target, focus and bosses (or the arena/flag carrier column: both share one column,
-- previewing both would stack them on top of each other)
local function SmallFrames()
    local list = {}
    for unit, frame in pairs(ns.smallFrames or {}) do list[unit] = frame end
    local arena = Option("arena", false)
    for unit, frame in pairs(ns.sideFrames or {}) do
        local isArena, isBoss = unit:match("^arena%d$"), unit:match("^boss%d$")
        if isArena then
            if arena then list[unit] = frame end
        elseif isBoss then
            if not arena and Option("boss", true) then list[unit] = frame end
        else
            list[unit] = frame
        end
    end
    return list
end

local function Animate()
    local t = GetTime()
    for unit, frame in pairs(startedSmall or {}) do AnimateSmall(unit, frame, t) end
    for unit, frame in pairs(ns.frames) do
        local phase = unit == "target" and 2 or 0
        local health = 0.55 + 0.45 * math.sin(t * 0.7 + phase)
        local power = 0.5 + 0.5 * math.sin(t * 1.3 + phase)
        frame.Health:SetValue(health)
        frame.Power:SetValue(power)
        local max = TEST_MAX_HEALTH[unit]
        frame.HealthText:SetText(ns.FormatHealthText(AbbreviateNumbers(math.floor(health * max)), AbbreviateNumbers(max),
            math.floor(health * 100)) or "")
        frame.PowerText:SetText(ns.FormatPowerText(AbbreviateNumbers(math.floor(power * 100)), math.floor(power * 100)))

        if frame.SummonIndicator and frame.SummonIndicator:IsShown() then
            ns.UpdateSummonIcon(frame.SummonIndicator, math.floor(t / 1.5) % 3 + 1)
        end

        if unit == "target" then -- cycle raid markers 1-8 every 1.5s
            -- 4x4 icon sheet, like Blizzard's SetRaidTargetIconTexture
            frame.RaidTargetIndicator:SetSpriteSheetCell(math.floor(t / 1.5) % 8 + 1, 4, 4)
        end

        -- Test casts alternate with pauses (otherwise health under the overlay is never visible);
        -- on the target every second one is uninterruptible (gray)
        local castbar = frame.Castbar
        local cycle = (t + phase) % (2 * CAST_TIME)
        castbar:SetShown(cycle < CAST_TIME and Option("castbars", true))
        local progress = cycle / CAST_TIME
        castbar:SetValue(progress)
        castbar.Time:SetFormattedText("%.1f", math.max(1 - progress, 0) * CAST_TIME)
        if castbar.Shield then
            castbar.Shield:SetAlpha(math.floor((t + phase) / (2 * CAST_TIME)) % 2)
        end
        if castbar.SafeZone then -- latency of ~150ms on a 1.5s cast
            castbar.SafeZone:ClearAllPoints()
            castbar.SafeZone:SetPoint("TOPRIGHT")
            castbar.SafeZone:SetPoint("BOTTOMRIGHT")
            castbar.SafeZone:SetWidth(castbar:GetWidth() * 0.1)
        end
        -- Forever (no empowered casts): every second test cast is a channel with tick marks
        if unit == "player" and ns.IS_FOREVER then
            local channel = math.floor((t + phase) / (2 * CAST_TIME)) % 2 == 1
            if channel then castbar:SetValue(1 - progress) end
            local ticks = channel and ns.db.castbar ~= "simple" and 5 or nil
            if castbar.testTicks ~= ticks or castbar.testTickWidth ~= castbar:GetWidth() then
                castbar.testTicks, castbar.testTickWidth = ticks, castbar:GetWidth()
                ns.SetChannelTicks(castbar, ticks)
                castbar.Text:SetText(channel and L["Channelled Spell"] or L["Test Spell"])
            end
        end
        if castbar.testPips then
            local empowered = math.floor((t + phase) / (2 * CAST_TIME)) % 2 == 1
            for _, pip in ipairs(castbar.testPips) do pip:SetShown(empowered) end
            castbar.Text:SetText(empowered and L["Empowered Spell"] or L["Test Spell"])
        end

        local stagger = unit == "player" and frame.Stagger
        if stagger and stagger:IsShown() then
            local percent = (math.sin(t * 0.8) + 1) / 2 * 0.8 -- 0-80%
            stagger:SetValue(percent)
            stagger:SetStatusBarColor(unpack(ns.StaggerColor(percent)))
            ns.ColorBarBackground(stagger)
            stagger.Text:SetText(AbbreviateNumbers(math.floor(percent * TEST_MAX_HEALTH.player)))
        end

        local centerPower = unit == "player" and frame.CenterPower
        if centerPower and centerPower:IsShown() then
            local value = (math.sin(t * 0.6) + 1) / 2
            centerPower:SetValue(value)
            centerPower.Text:SetText(math.floor(value * 100))
        end

        local classPower = unit == "player" and frame.ClassPower
        if classPower and classPower.strip:IsShown() then
            local cur = math.floor(t * 1.5) % (classPower.testMax + 1)
            for i = 1, classPower.testMax do
                classPower[i]:SetValue(i <= cur and 1 or 0)
            end
        end
    end
end

local function SetBarColor(bar, color)
    bar:SetStatusBarColor(color:GetRGB())
    ns.ColorBarBackground(bar)
end

local function Start(quiet)
    if InCombatLockdown() then
        ns.Print(L["Test mode is not available in combat."])
        return
    end
    active = true

    for unit, frame in pairs(ns.frames) do
        for _, element in ipairs(ELEMENTS) do
            if frame[element] then frame:DisableElement(element) end
        end
        -- oUF's castbar Disable gives the player's casts back to Blizzard's bars: mute them again
        -- (same as oUF's own Enable), so a real cast during the preview shows no Blizzard bar
        if unit == "player" and frame.Castbar then
            for _, bar in ipairs({ PlayerCastingBarFrame or false, PetCastingBarFrame or false }) do
                if bar then
                    bar:UnregisterAllEvents()
                    bar:Hide()
                end
            end
        end
        Untag(frame, frame.HealthText)
        Untag(frame, frame.PowerText)
        for _, auras in ipairs(frame.AuraRows) do auras:Hide() end

        for _, bar in ipairs({ frame.Health, frame.Power, frame.Castbar }) do
            bar:SetMinMaxValues(0, 1)
            bar:Show()
        end
        frame.Castbar.Text:SetText(L["Test Spell"])
        -- Player: every second test cast is an empowered cast with stage pips
        if unit == "player" and not ns.IS_FOREVER then
            local castbar = frame.Castbar
            if not castbar.testPips then
                castbar.testPips = {}
                for stage, fraction in ipairs({ 0.3, 0.55, 0.8 }) do
                    local pip = ns.CreateCastbarPip(castbar)
                    pip:SetPoint("TOP", castbar, "TOPLEFT", castbar:GetWidth() * fraction, 0)
                    pip:SetPoint("BOTTOM", castbar, "BOTTOMLEFT", castbar:GetWidth() * fraction, 0)
                    castbar.testPips[stage] = pip
                end
            end
        end
        frame.Castbar.Icon:SetTexture(135807)

        if unit == "target" then
            Untag(frame, frame.NameText)
            UnregisterUnitWatch(frame)
            frame:Show()
            -- deliberately long to show name shortening
            frame.NameText:SetText(ns.ShortenName(L["Ancient Shadowblade Guardian of the Deep"], frame.NameText))
            if frame.LevelText then
                Untag(frame, frame.LevelText)
                frame.LevelText:SetText(" |cffff804063|r")
                frame.UpdateEliteDragon(nil, "elite")
            end
            frame.RaidTargetIndicator:Show()
            SetBarColor(frame.Health, frame.colors.reaction[2])
            SetBarColor(frame.Power, frame.colors.power.MANA)
        else
            -- "Class color" theme: own class color, otherwise the theme green
            local _, class = UnitClass("player")
            SetBarColor(frame.Health, ns.STYLE.classHealth and frame.colors.class[class] or frame.colors.health)
        end

        -- Brewmaster: stagger instead of class bar
        local brewmaster = unit == "player" and frame.Stagger
            and C_SpecializationInfo.GetSpecialization() == (SPEC_MONK_BREWMASTER or 1)
        if frame.Stagger then
            frame.Stagger:SetShown(brewmaster)
            frame.Stagger:SetMinMaxValues(0, 1)
        end

        -- Balance/Shadow/Elemental: main resource centered instead of class bar
        local centerPower = unit == "player" and frame.CenterPower and ns.UsesCenterPower("player")
        if frame.CenterPower then
            frame.CenterPower:Update() -- take the real resource color
            frame.CenterPower.testing = true
            frame.CenterPower:SetShown(centerPower)
            frame.CenterPower:SetMinMaxValues(0, 1)
        end

        local classPower = unit == "player" and not brewmaster and not centerPower and frame.ClassPower
        if frame.ClassPower and (brewmaster or centerPower) then frame.ClassPower.strip:Hide() end
        if classPower then
            local max = UnitPowerMax("player", Enum.PowerType.ComboPoints)
            classPower.testMax = (ns.Readable(max) and max > 0) and max or 5
            classPower.strip:Show()
            ns.LayoutClassPower(classPower, classPower.testMax)
            for i = 1, #classPower do
                local bar = classPower[i]
                bar:SetMinMaxValues(0, 1)
                bar:SetShown(i <= classPower.testMax)
                if i <= classPower.testMax then
                    bar:SetStatusBarColor(ns.ComboPointColor(i, classPower.testMax))
                    ns.ColorBarBackground(bar)
                end
            end
        end

        -- status icons that are rare in practice: combat, and summon cycling through its states
        if frame.CombatIndicator then frame.CombatIndicator:Show() end
        if frame.SummonIndicator then
            ns.UpdateSummonIcon(frame.SummonIndicator, 1)
            frame.SummonIndicator:Show()
        end

        previews[unit] = previews[unit] or CreatePreviewAuras(unit, frame)
        for _, button in ipairs(previews[unit]) do button:Show() end
    end
    -- remember exactly what started: Stop must restore these even when the options change in between
    startedSmall = SmallFrames()
    for unit, frame in pairs(startedSmall) do StartSmall(unit, frame) end
    if ns.GroupTestStart then ns.GroupTestStart() end
    if ns.ThreatTestStart then ns.ThreatTestStart() end
    if ns.SwingTestStart then ns.SwingTestStart() end
    if ns.LootRollTestStart then ns.LootRollTestStart() end

    ticker = ns.NewTicker("Timer Test.lua:469", 0.03, Animate)
    if not quiet then ns.Print(L["Test mode on. %s again to end it."], "/mui t") end
end

local function Stop(quiet)
    active = false
    if ticker then
        ticker:Cancel()
        ticker = nil
    end

    for unit, frame in pairs(ns.frames) do
        for _, button in ipairs(previews[unit] or {}) do button:Hide() end
        for _, auras in ipairs(frame.AuraRows) do auras:Show() end
        frame:Tag(frame.HealthText, frame.HealthText.tagString)
        frame:Tag(frame.PowerText, frame.PowerText.tagString)

        if unit == "target" then
            frame:Tag(frame.NameText, frame.NameText.tagString)
            if frame.LevelText then
                frame:Tag(frame.LevelText, frame.LevelText.tagString)
                frame.UpdateEliteDragon()
            end
            RegisterUnitWatch(frame)
        end

        for _, pip in ipairs(frame.Castbar.testPips or {}) do pip:Hide() end
        if frame.Castbar.channelTicks then
            ns.SetChannelTicks(frame.Castbar, nil)
            frame.Castbar.testTicks, frame.Castbar.testTickWidth = nil, nil
        end
        for _, element in ipairs(ELEMENTS) do
            if frame[element] then frame:EnableElement(element) end
        end
        frame:UpdateAllElements("MeredanTestEnd")
        if frame.CenterPower then
            frame.CenterPower.testing = nil
            frame.CenterPower:Update()
        end
    end
    for unit, frame in pairs(startedSmall or {}) do StopSmall(unit, frame) end
    startedSmall = nil
    if ns.GroupTestStop then ns.GroupTestStop() end
    if ns.ThreatTestStop then ns.ThreatTestStop() end
    if ns.SwingTestStop then ns.SwingTestStop() end
    if ns.LootRollTestStop then ns.LootRollTestStop() end
    if not quiet then ns.Print(L["Test mode off."]) end
end

-- /mui t opens the global preview (Core/Preview.lua), not just unit frames
local function Toggle()
    if ns.Preview then return ns.Preview.Toggle() end
    if active then Stop() else Start() end
end

ns.AddCommand("t", L["Preview on/off"], Toggle)
ns.AddCommand("test", nil, Toggle)
ns.TestMode = { Start = Start, Stop = Stop, IsActive = function() return active end }

-- Entering combat ends test mode. PLAYER_REGEN_DISABLED fires before lockdown, so protected
-- calls (RegisterUnitWatch) are still allowed here.
ns:On("PLAYER_REGEN_DISABLED", "Test.lua:530", function()
    if active then Stop() end
end)
