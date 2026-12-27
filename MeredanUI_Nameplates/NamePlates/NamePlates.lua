-- Nameplates (oUF): layout like Blizzard's default plates, flat MUI look.
--
--   [D][D][D]                      [B][B]       <- own debuffs left, purgeable buffs right
--                                                  (settings: everyone's debuffs, all buffs)
--   +-----------------------------------+
--   | Name                         87 % | [CC]  <- health bar in priority color
--   +-----------------------------------+
--   +--+--------------------------------+
--   |i | Spell name      |          1.2 |       <- castbar with icon, text inside the bar;
--   +--+--------------------------------+          tick = where your interrupt is ready again
--   12.5 %                                      <- M+ forces of the mob (M+ only)
--
-- Target: 15 % larger, white arrows left and right, soft accent glow behind the bar. Other plates
-- are dimmed (unless casting).
-- Mouseover: thin gold frame around the bar.
--
-- Health colors (highest priority first):
--   Threat (in combat): red = wrong aggro (DPS has it / tank lost it), orange = transitioning,
--   teal = another tank has it, sage (DPS) = someone else has it.
--   In dungeons/raids by enemy type: boss dark blue, lieutenant purple, caster magenta,
--   melee cyan, trivial gray. Otherwise the usual reaction colors (hostile red, neutral yellow ...).
--
-- Midnight protects many values (secrets): whether your interrupt is ready or a spell is important
-- or interruptible is never read, Blizzard converts it straight into colors
-- (C_CurveUtil.EvaluateColorValueFromBoolean). Friendly plates: name only.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Nameplates") -- module MeredanUI_Nameplates
local oUF = ns.oUF
local L = ns.L

local WIDTH, HEALTH, CAST = 170, 20, 16
local AURA, CC_AURA = 22, 28
local GAP = 2
local PLATE_W, PLATE_H = WIDTH + 24, HEALTH + CAST + 14 -- health bar + castbar + padding
local NAME_WIDTH = WIDTH - 40 -- remainder is kept for "100%"
local DIM_ALPHA = 0.5      -- plates that are not your target (while you have one)
local TARGET_SCALE = 1.15  -- target plate slightly larger

local C = {
    -- Threat
    warning = { 0.8, 0, 0 }, transition = { 1, 0.63, 0 }, offtank = { 0.06, 0.67, 0.78 },
    onTank = { 0.557, 0.796, 0.706 }, -- DPS: mob in combat but not on you (tank/pet has it) - mUI sage
    -- Enemy type (dungeons/raids)
    boss = { 0, 0.23, 1 }, miniboss = { 0.43, 0, 0.92 }, caster = { 0.74, 0, 0.67 },
    melee = { 0, 0.93, 0.99 }, trivial = { 0.49, 0.48, 0.51 },
    -- Otherwise
    hostile = { 0.85, 0.1, 0.1 }, neutral = { 1, 0.93, 0.29 }, friendly = { 0.2, 0.8, 0.2 },
    tapped = { 0.43, 0.43, 0.43 },
    -- Castbar
    cast = { 0.99, 0.8, 0 }, channel = { 0, 0.45, 0.78 }, important = { 1, 0.39, 0 },
    uninterruptible = { 0.51, 0.51, 0.51 }, kickReady = { 0.1, 0.85, 0.1 }, interrupted = { 0.85, 0.15, 0.15 },
    targetsYou = { 1, 1, 1 },
}

-- Interrupt spells per class; the first one the character knows is used
local INTERRUPTS = {
    DEATHKNIGHT = { 47528 }, DEMONHUNTER = { 183752 }, DRUID = { 106839, 78675 }, EVOKER = { 351338 },
    HUNTER = { 147362, 187707 }, MAGE = { 2139 }, MONK = { 116705 }, PALADIN = { 96231 },
    PRIEST = { 15487 }, ROGUE = { 1766 }, SHAMAN = { 57994 }, WARLOCK = { 19647, 132409 },
    WARRIOR = { 6552 },
}
local kickSpell

local function UpdateKickSpell()
    kickSpell = nil
    local _, class = UnitClass("player")
    for _, id in ipairs(INTERRUPTS[class] or {}) do
        if C_SpellBook.IsSpellKnownOrInSpellBook(id)
            or C_SpellBook.IsSpellKnown(id, Enum.SpellBookSpellBank.Pet) then -- warlock: pet interrupt
            kickSpell = id
            return
        end
    end
end
ns:On("PLAYER_LOGIN", "NamePlates.lua:76", UpdateKickSpell)
ns:On("SPELLS_CHANGED", "NamePlates.lua:77", UpdateKickSpell)

-- Names above heads (world names) in our font - WoW reads this when the world loads
UNIT_NAME_FONT = ns.DEFAULT_FONT

local inInstance = false -- dungeon or raid: enemy type colors
ns:On("PLAYER_ENTERING_WORLD", "NamePlates.lua:83", function()
    local _, instanceType = IsInInstance()
    inInstance = instanceType == "party" or instanceType == "raid"
end)

-- Helpers ------------------------------------------------------------------------------------

-- oUF stores the nameplate unit in __unit (unit stays empty)
local function UnitOf(frame)
    return frame and (frame.__unit or frame.unit)
end

local function Readable(...)
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return false end
    end
    return true
end

local function Bool(value) -- nil -> false, without touching secret values
    if issecretvalue(value) then return value end
    return value and true or false
end

-- Color from a (possibly secret) boolean: Blizzard evaluates, we never read it.
-- Returns r, g, b (no table: runs every 0.1 s per casting plate).
local function Pick(bool, ifTrue, r, g, b)
    local E = C_CurveUtil.EvaluateColorValueFromBoolean
    return E(bool, ifTrue[1], r), E(bool, ifTrue[2], g), E(bool, ifTrue[3], b)
end

-- Spec role is cached (threat colors ask per plate and threat event); reset on spec change
local specTank
local function IsTank()
    if ns.LayoutFlag and ns.LayoutFlag("tank") then return true end -- layout "Tank" (secret-safe)
    if specTank == nil then
        local spec = C_SpecializationInfo.GetSpecialization()
        local role = spec and select(5, C_SpecializationInfo.GetSpecializationInfo(spec))
        specTank = role == "TANK"
    end
    return specTank
end
for _, event in ipairs({ "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_ENTERING_WORLD" }) do
    ns:On(event, "NamePlates.lua:126", function() specTank = nil end)
end

-- Other tanks in the group, rebuilt on roster/role changes instead of per threat check
local otherTanks = {}
local function UpdateOtherTanks()
    wipe(otherTanks)
    local raid = IsInRaid()
    for i = 1, GetNumGroupMembers() do
        local member = (raid and "raid" or "party") .. i
        if UnitExists(member) and not UnitIsUnit(member, "player") then
            local role = UnitGroupRolesAssigned(member)
            if Readable(role) and role == "TANK" then otherTanks[#otherTanks + 1] = member end
        end
    end
end
for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD" }) do
    ns:On(event, "NamePlates.lua:143", UpdateOtherTanks)
end

-- Enemy type: boss, lieutenant, caster (has mana), melee, trivial
local function EnemyType(unit)
    local classification = UnitClassification(unit)
    if not Readable(classification) then return end
    if classification == "minus" or classification == "trivial" then return "trivial" end
    local level, playerLevel = UnitLevel(unit), UnitLevel("player")
    if classification == "worldboss" or (Readable(level) and (level == -1 or level >= playerLevel + 2)) then
        return "boss"
    end
    local lieutenant = UnitIsLieutenant and UnitIsLieutenant(unit)
    if Readable(lieutenant) and lieutenant then return "miniboss" end
    local mana = UnitPowerMax(unit, Enum.PowerType.Mana)
    if Readable(mana) and mana > 0 then return "caster" end
    return "melee"
end

-- Threat -> color, or nil (nothing special)
local function ThreatColor(unit)
    local inCombat = UnitAffectingCombat(unit)
    if not (Readable(inCombat) and inCombat) then return end
    local status = UnitThreatSituation("player", unit)
    if not Readable(status) then return end
    if IsTank() then
        if status == 1 or status == 2 then return C.transition end
        if status == nil or status == 0 then
            -- Does another tank have aggro? Then teal, else red (lost)
            for _, member in ipairs(otherTanks) do
                local other = UnitThreatSituation(member, unit)
                if Readable(other) and other == 3 then return C.offtank end
            end
            return C.warning
        end
    else
        -- DPS: red only if you have aggro; if someone else holds it (tank, your pet): sage
        -- instead of the normal color
        if status == 3 then return C.warning end
        if status == 1 or status == 2 then return C.transition end
        return C.onTank
    end
end

local function HealthColor(unit)
    if not UnitCanAttack("player", unit) then
        return UnitIsFriend("player", unit) and C.friendly or C.neutral
    end
    local tapDenied = UnitIsTapDenied(unit)
    if Readable(tapDenied) and tapDenied and not UnitPlayerControlled(unit) then return C.tapped end
    local threat = ThreatColor(unit)
    if threat then return threat end
    if inInstance and not UnitIsPlayer(unit) then
        local kind = EnemyType(unit)
        if kind then return C[kind] end
    end
    local reaction = UnitReaction(unit, "player")
    if Readable(reaction) and reaction == 4 then return C.neutral end
    return C.hostile
end

-- oUF override: we determine the health color entirely ourselves
local function UpdateHealthColor(self, event, unit)
    local own = UnitOf(self)
    if not own or (unit and unit ~= own) then return end
    local color = HealthColor(own)
    self.Health:SetStatusBarColor(color[1], color[2], color[3])
    ns.ColorBarBackground(self.Health)
end
UpdateHealthColor = ns.PerfProbe("Plates: health color", UpdateHealthColor)

-- Castbar color: uninterruptible (gray) > your interrupt is ready (green) > normal (yellow,
-- channel blue). Important spells additionally get a pulsing orange border, so every piece of
-- information stays visible.
-- Interrupt cooldown: asked once per frame, shared by all casting plates
-- IsZero() may be secret: never tested here, only handed to Pick (has = whether there is one)
local kickAt, kickHas, kickReady
local function KickReady()
    local now = GetTime()
    if kickAt ~= now then
        kickAt = now
        local duration = kickSpell and C_Spell.GetSpellCooldownDuration(kickSpell, true)
        kickHas = duration and true or false
        if kickHas then kickReady = duration:IsZero() else kickReady = false end
    end
    return kickHas, kickReady
end

-- full = cast start/change: also the "important spell" glow (fixed per cast); the 0.1 s
-- refresh only updates the colors and the "targets you" glow
local function UpdateCastColor(castbar, full)
    local base = castbar.muiChannel and C.channel or C.cast
    local r, g, b = base[1], base[2], base[3]
    local has, ready = KickReady()
    if has then r, g, b = Pick(ready, C.kickReady, r, g, b) end
    r, g, b = Pick(Bool(castbar.muiNotInterruptible), C.uninterruptible, r, g, b)
    castbar:SetStatusBarColor(r, g, b)
    if full and castbar.importantGlow then
        -- spellID may be secret: never test it directly, only pass it to Blizzard
        local id, important = castbar.muiSpellID, false
        if issecretvalue(id) or id then important = Bool(C_Spell.IsSpellImportant(id)) end
        castbar.importantGlow:SetAlphaFromBoolean(important, 1, 0)
    end
    local unit = UnitOf(castbar.__owner)
    if castbar.targetGlow and unit and PlayerIsSpellTarget then
        local ok, targetsMe = pcall(PlayerIsSpellTarget, unit)
        castbar.targetGlow:SetAlphaFromBoolean(Bool(ok and targetsMe), 1, 0)
    end
end
UpdateCastColor = ns.PerfProbe("Plates: cast color", UpdateCastColor)

-- Interrupt tick: white line on the castbar where your interrupt becomes ready again.
-- Cooldown and cast time may be secret, so an invisible helper bar (max = cast time,
-- value = remaining cooldown) computes the position and the line hangs at its end.
-- If the interrupt is already ready, the castbar is green and the tick hidden.
local function UpdateKickTick(castbar)
    local tick = castbar.kickTick
    local unit = UnitOf(castbar.__owner)
    if not (tick and kickSpell and unit) or castbar.muiChannel then
        if tick then tick:Hide() end
        return
    end
    local cooldown = C_Spell.GetSpellCooldownDuration(kickSpell, true)
    local cast = UnitCastingDuration(unit)
    if not (cooldown and cast) then
        tick:Hide()
        return
    end
    tick:SetMinMaxValues(0, cast:GetTotalDuration())
    tick:SetValue(cooldown:GetRemainingDuration())
    tick:SetAlphaFromBoolean(cooldown:IsZero(), 0, 1)
    tick:Show()
end

-- Visibility: target/casters full, others dimmed while you have a target
-- Questie hangs its quest icon at the left of Blizzard's plate frame (wider than our bar), far off
-- the bar. Questie anchors it only when creating it ("LEFT" point), so re-anchoring that point is
-- safe. Fixed spot close to the (unscaled) bar, drawn above the plate so the larger target plate
-- doesn't cover it.
local function PlaceQuestieIcon(frame)
    local plate = frame:GetParent()
    if not plate then return end
    for _, child in ipairs({ plate:GetChildren() }) do
        if child ~= frame and child.Icon and child.lastIcon ~= nil and not child:GetName() then
            child:SetPoint("LEFT", plate, "CENTER", -(WIDTH / 2 + 3 + child:GetWidth()), 0)
            child:SetFrameStrata(frame:GetFrameStrata())
            child:SetFrameLevel(frame:GetFrameLevel() + 20)
        end
    end
end

local function UpdateAlpha(frame)
    local unit = UnitOf(frame)
    if not unit then return end
    local hasTarget = UnitExists("target")
    local isTarget = UnitIsUnit(unit, "target")
    local casting = frame.Castbar and frame.Castbar:IsShown()
    local alpha = 1
    if hasTarget and not (Readable(isTarget) and isTarget) and not casting and not frame.hovered then
        alpha = DIM_ALPHA
    end
    -- game objects get a plate with soft targeting (Loot/Sparkle.lua): nothing of ours to show
    local isObject = UnitIsGameObject(unit)
    if Readable(isObject) and isObject then alpha = 0 end
    -- corpses only get a plate as soft-interact target (sparkle): no health bar on them
    local dead = UnitIsDead(unit)
    if Readable(dead) and dead then alpha = 0 end
    if frame.muiAlpha ~= alpha then
        frame.muiAlpha = alpha
        frame:SetAlpha(alpha)
    end
    local target = Readable(isTarget) and isTarget or false
    frame.targetBorder:SetShown(target)
    frame.targetGlow:SetShown(target and not frame.isFriendly) -- friendly plates are name only: no glow on text
    -- Scale around the center (oUF frame fills the plate, content is anchored centrally)
    local scale = target and TARGET_SCALE or 1
    if frame.muiScale ~= scale then
        frame.muiScale = scale
        frame:SetScale(scale)
    end
    frame.hoverGlow:SetShown((frame.hovered and not target) or false) -- the target has its own highlight
end

local plates = {}

-- Plate setup ---------------------------------------------------------------------------------

-- Building one plate cost ~40 ms (recorder, 07.12.): its building blocks named for the stutter
-- recorder, to find the expensive one. Only used while building.
local P = ns.PerfProbe
local B = {
    CreateBar = P("Plate build: bar", function(...) return ns.CreateBar(...) end),
    AddDeepShell = P("Plate build: deep shell", function(...) return ns.AddDeepShell(...) end),
    Icon = P("Plate build: icon", function(...) return ns.UI.Icon(...) end),
    AddBorder = P("Plate build: border", function(...) return ns.AddBorder(...) end),
    CreateText = P("Plate build: text", function(...) return ns.CreateText(...) end),
    Tag = P("Plate build: tag", function(frame, ...) return frame:Tag(...) end),
    CreateAuras = P("Plate build: auras", function(frame, ...) return frame:CreateAuras(...) end),
    AuraGroup = P("Plate build: aura group", function(...) return ns.AuraGroup(...) end),
    ExecuteLine = P("Plate build: execute line", function(...) return ns.AddExecuteLine(...) end),
    SnapBars = P("Plate build: snap bars", function(...) return ns.SnapBarsOnUnitChange(...) end),
    HookOnUpdate = P("Plate build: castbar update", function(...) return ns.HookOnUpdate(...) end),
}

local function CreateAuraRow(self, filterOptions, size, anchor, growthX, x, y, count)
    local auras = B.CreateAuras(self, {
        initialAnchor = anchor,
        growthX = growthX,
        growthY = "UP",
        layoutLimit = count * (size + 2),
    })
    auras:SetPoint(anchor, self.Health, anchor:find("LEFT") and "TOPLEFT" or "TOPRIGHT", x, y)
    auras:SetSize(count * (size + 2), size)
    auras.size = size
    auras.elementSpacing = 2
    auras.showCount = true
    auras.showDuration = true
    auras.durationFormatter = ns.DurationFormatter
    auras.PostCreateButton = ns.StyleAuraButton
    local keys = {}
    for i, group in ipairs(filterOptions) do keys[i] = B.AuraGroup(auras, "plates", group[1], group[2]) end
    return auras, keys
end

-- Settings "Only your debuffs" (npOwnDebuffs) and "All buffs" (npAllBuffs), #255, without reload.
-- With one of them the rows wrap after 4 debuffs and 3 buffs: together exactly the plate's width,
-- so a long debuff row can't run into the buffs.
local OWN_ROW, BUFF_ROW = 5, 4          -- icons per line, default look
local OWN_ROW_ALL, BUFF_ROW_ALL = 4, 3  -- ... with everyone's debuffs or all buffs
local OTHERS_MAX, BUFFS_MAX, IMPORTANT_MAX = 3, 3, 2
local IMPORTANT, OTHER_BUFFS = "HELPFUL|IMPORTANT", "HELPFUL|!RAID_PLAYER_DISPELLABLE"
local auraPlates = {} -- every built plate's rows: { debuffs, buffs, buffKey, othersKey }
local function ApplyAuraOptions(rows)
    local others, allBuffs = ns.db.npOwnDebuffs == false, ns.db.npAllBuffs == true
    -- the extra group (and its icons) exists only once somebody wants it
    if others and not rows.othersKey then
        rows.othersKey = B.AuraGroup(rows.debuffs, "plates", "HARMFUL|!PLAYER|INCLUDE_NAME_PLATE_ONLY",
            { maxFrameCount = OTHERS_MAX, desaturate = true })
    end
    if rows.othersKey then rows.debuffs:SetAuraGroupEnabled(rows.othersKey, others) end
    rows.buffs:SetAuraGroupFilterString(rows.buffKey, allBuffs and OTHER_BUFFS or IMPORTANT)
    rows.buffs:SetAuraGroupMaxFrameCount(rows.buffKey, allBuffs and BUFFS_MAX or IMPORTANT_MAX)
    local more = others or allBuffs
    rows.debuffs:SetFlowLayoutMaximumLineSize((more and OWN_ROW_ALL or OWN_ROW) * (AURA + 2))
    rows.buffs:SetFlowLayoutMaximumLineSize((more and BUFF_ROW_ALL or BUFF_ROW) * (AURA + 2))
end
function ns.ApplyPlateAuras()
    ns.AfterCombat(function()
        for _, rows in ipairs(auraPlates) do ApplyAuraOptions(rows) end
    end)
end

local function Style(self, unit)
    B.SnapBars(self)
    plates[self] = true
    local px = ns.PixelSize()
    self:SetSize(WIDTH, HEALTH)

    -- Health
    local health = B.CreateBar(self, ns.Snap(HEALTH))
    health:SetSize(ns.Snap(WIDTH), ns.Snap(HEALTH))
    health:SetPoint("CENTER")
    -- light look: shaded bar (B3) and a very thin shell (black, material edge, black); the shell's
    -- filled shadow goes on the plate below the bar
    health:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    health.muiShaded = true
    local _, healthShell = B.AddDeepShell(health, 0, { shadow = 4, shadowParent = self })
    self.HealthShadow = healthShell.shadow
    health.UpdateColor = UpdateHealthColor
    health.colorThreat = true -- only so oUF registers the threat events; we do the coloring
    self.Health = health

    -- Target: two slim white arrows left and right, pointing at the bar
    local targetBorder = CreateFrame("Frame", nil, health)
    targetBorder:SetAllPoints()
    for _, side in ipairs({ { "RIGHT", "LEFT", -1, -math.pi / 2 }, { "LEFT", "RIGHT", 1, math.pi / 2 } }) do
        local arrow = B.Icon(targetBorder, "ChevronDown", HEALTH + 8, { 1, 1, 1 })
        arrow:SetPoint(side[1], health, side[2], side[3], 0)
        arrow:SetRotation(side[4])
    end
    targetBorder:Hide()
    self.targetBorder = targetBorder
    -- plus a soft accent glow behind the bar, fading out on all sides (like Plater's target highlight).
    -- On the plate itself, so it sits under the bar (the bar is a child frame).
    local glow = self:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(ns.MEDIA .. "Glow")
    glow:SetPoint("TOPLEFT", health, "TOPLEFT", -30, 14)
    glow:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 30, -14)
    glow:SetVertexColor(ns.UI.ACCENT[1], ns.UI.ACCENT[2], ns.UI.ACCENT[3], 0.7)
    glow:SetBlendMode("ADD") -- brightens the ground: reads as light, not as a coloured patch
    glow:Hide()
    self.targetGlow = glow

    -- Mouseover: a thin gold frame around the bar (a quieter cousin of the target highlight); the
    -- bar keeps its colour - a white overlay washed bright greens out to near white
    local hoverGlow = CreateFrame("Frame", nil, health)
    hoverGlow:SetAllPoints()
    hoverGlow:SetFrameLevel(health:GetFrameLevel() + 6)
    for _, edge in ipairs(B.AddBorder(hoverGlow, false, 2)) do
        edge:SetVertexColor(ns.UI.ACCENT[1], ns.UI.ACCENT[2], ns.UI.ACCENT[3], 0.95)
    end
    hoverGlow:Hide()
    self.hoverGlow = hoverGlow

    local name = B.CreateText(health, 12, "LEFT", "OUTLINE")
    name:SetPoint("LEFT", 4, 0)
    name:SetWidth(NAME_WIDTH)
    -- Shorten long names ("Lightfeather Petalwing" -> "L. Petalwing").
    -- Names are secret in instances - then WoW just truncates with "..."
    self.nameWidth = NAME_WIDTH -- shorter while the quest icon is in front
    self.ShortenName = function(frame, text) return ns.ShortenName(text, name, frame.nameWidth) end
    B.Tag(self, name, "[mui:name]")
    self.NameText = name
    -- Pet owner: small line below the name ("Kalithera's pet"), friendly plates only
    local sub = B.CreateText(self, 10, "CENTER", "OUTLINE")
    sub:SetTextColor(0.8, 0.8, 0.8)
    sub:Hide()
    self.SubText = sub

    local percent = B.CreateText(health, 10, "RIGHT", "OUTLINE")
    percent:SetPoint("RIGHT", -4, 0)
    B.Tag(self, percent, "[perhp]%")
    self.PercentText = percent
    -- level in the difficulty colour before the percent (enemies only, set in UpdateNamePrefix)
    local level = B.CreateText(health, 10, "RIGHT", "OUTLINE")
    level:SetPoint("RIGHT", health, "RIGHT", -ns.Snap(34), 0)
    level:Hide()
    self.LevelText = level

    -- Castbar directly below the health bar, same width; icon left inside the border, text in the bar
    local cast = ns.Snap(CAST)
    local castFrame = CreateFrame("Frame", nil, self)
    castFrame:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -GAP - 6 * px) -- clear of both thin shells
    castFrame:SetPoint("TOPRIGHT", health, "BOTTOMRIGHT", 0, -GAP - 6 * px)
    castFrame:SetHeight(cast)
    local castbar = B.CreateBar(self, cast)
    castbar:SetPoint("TOPLEFT", castFrame, "TOPLEFT", cast + px, 0)
    castbar:SetPoint("BOTTOMRIGHT", castFrame, "BOTTOMRIGHT")
    castbar.PostUpdateColor = nil
    castbar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    castbar.muiShaded = true
    castFrame:SetParent(castbar) -- border and icon only visible while casting
    castFrame:SetFrameLevel(castbar:GetFrameLevel() + 2)
    B.AddDeepShell(castFrame, 0, { shadow = 4, shadowParent = castbar })
    local icon = castFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT")
    icon:SetSize(cast, cast)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    castbar.Icon = icon
    local divider = castFrame:CreateTexture(nil, "OVERLAY")
    divider:SetColorTexture(0, 0, 0, 1)
    divider:SetPoint("TOPLEFT", icon, "TOPRIGHT")
    divider:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT")
    divider:SetWidth(px)
    castbar.Text = B.CreateText(castFrame, 11, "LEFT", "OUTLINE")
    castbar.Text:SetPoint("LEFT", castbar, "LEFT", 4, 0)
    castbar.Text:SetPoint("RIGHT", castbar, "RIGHT", -32, 0)
    castbar.Time = B.CreateText(castFrame, 10, "RIGHT", "OUTLINE")
    castbar.Time:SetPoint("RIGHT", castbar, "RIGHT", -4, 0)
    castbar.timeToHold = 0.4
    -- Important spell: pulsing orange border (visibility set by UpdateCastColor)
    local importantGlow = CreateFrame("Frame", nil, castbar)
    importantGlow:SetPoint("TOPLEFT", castFrame, -2 * px, 2 * px)
    importantGlow:SetPoint("BOTTOMRIGHT", castFrame, 2 * px, -2 * px)
    importantGlow:SetFrameLevel(castbar:GetFrameLevel() + 5)
    local pulseHolder = CreateFrame("Frame", nil, importantGlow)
    pulseHolder:SetAllPoints()
    for _, edge in ipairs(B.AddBorder(pulseHolder, false, 2)) do edge:SetVertexColor(unpack(C.important)) end
    local pulse = pulseHolder:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.3)
    fade:SetDuration(0.4)
    pulse:Play()
    importantGlow:SetAlpha(0)
    castbar.importantGlow = importantGlow
    local targetGlow = CreateFrame("Frame", nil, castbar)
    targetGlow:SetPoint("TOPLEFT", castFrame, -px, px)
    targetGlow:SetPoint("BOTTOMRIGHT", castFrame, px, -px)
    targetGlow:SetFrameLevel(castbar:GetFrameLevel() + 4)
    for _, edge in ipairs(B.AddBorder(targetGlow, false, 2)) do edge:SetVertexColor(unpack(C.targetsYou)) end
    targetGlow:SetAlpha(0)
    castbar.targetGlow = targetGlow
    local kickTick = CreateFrame("StatusBar", nil, castbar)
    kickTick:SetAllPoints(castbar)
    kickTick:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    kickTick:GetStatusBarTexture():SetAlpha(0)
    kickTick:SetFrameLevel(castbar:GetFrameLevel() + 3)
    local line = kickTick:CreateTexture(nil, "OVERLAY")
    line:SetColorTexture(1, 1, 1, 1)
    line:SetWidth(2 * px)
    line:SetPoint("TOP", kickTick:GetStatusBarTexture(), "TOPRIGHT", 0, 2 * px)
    line:SetPoint("BOTTOM", kickTick:GetStatusBarTexture(), "BOTTOMRIGHT", 0, -2 * px)
    kickTick:Hide()
    castbar.kickTick = kickTick
    -- oUF keeps spell ID, interruptibility and channeling internal - we capture them from the
    -- callbacks (values may be secret and are only passed on to Blizzard)
    castbar.PostCastStart = function(bar, unit, spellID, notInterruptible)
        local channel = UnitChannelInfo(unit)
        bar.muiChannel = issecretvalue(channel) or channel ~= nil
        bar.muiSpellID = spellID
        bar.muiNotInterruptible = notInterruptible
        UpdateCastColor(bar, true)
        UpdateKickTick(bar)
        UpdateAlpha(self)
    end
    castbar.PostCastInterruptible = function(bar, _, _, notInterruptible)
        bar.muiNotInterruptible = notInterruptible
        UpdateCastColor(bar, true)
    end
    castbar.PostCastStop = function() UpdateAlpha(self) end
    castbar.PostCastFail = function(bar)
        bar:SetStatusBarColor(unpack(C.interrupted))
        UpdateAlpha(self)
    end
    -- The interrupt can come off cooldown mid-cast: refresh the color regularly
    local elapsedSince = 0
    B.HookOnUpdate(castbar, "OnUpdate NamePlates.lua:561", function(bar, elapsed)
        elapsedSince = elapsedSince + elapsed
        if elapsedSince > 0.1 then
            elapsedSince = 0
            UpdateCastColor(bar)
        end
    end)
    self.Castbar = castbar
    self.CastFrame = castFrame

    -- Auras: own debuffs top left, purgeable/soothable buffs top right,
    -- crowd control to the right of the plate
    local debuffs = CreateAuraRow(self, { { "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY", { maxFrameCount = 5 } } },
        AURA, "BOTTOMLEFT", "RIGHT", 0, GAP + 2 * px, OWN_ROW)
    local buffs, buffKeys = CreateAuraRow(self, {
        { "HELPFUL|RAID_PLAYER_DISPELLABLE", { maxFrameCount = 3, dispelBand = "helpful" } },
        { IMPORTANT, { maxFrameCount = IMPORTANT_MAX } },
    }, AURA, "BOTTOMRIGHT", "LEFT", 0, GAP + 2 * px, BUFF_ROW)
    self.AuraRows = { debuffs, buffs }
    local rows = { debuffs = debuffs, buffs = buffs, buffKey = buffKeys[2] }
    auraPlates[#auraPlates + 1] = rows
    ApplyAuraOptions(rows)
    local cc = B.CreateAuras(self, { initialAnchor = "LEFT", growthX = "RIGHT", growthY = "UP", layoutLimit = 2 * (CC_AURA + 2) })
    cc:SetPoint("LEFT", health, "RIGHT", GAP + 2 * px, 0)
    cc:SetSize(2 * (CC_AURA + 2), CC_AURA)
    cc.size = CC_AURA
    cc.elementSpacing = 2
    cc.showDuration = true
    cc.durationFormatter = ns.DurationFormatter
    cc.PostCreateButton = ns.StyleAuraButton
    cc:AddGroup("HARMFUL|CROWD_CONTROL", { maxFrameCount = 2 })
    self.AuraRows[3] = cc

    -- Raid marker on the left, M+ forces bottom left
    local raidIcon = health:CreateTexture(nil, "OVERLAY", nil, 7)
    raidIcon:SetSize(22, 22)
    raidIcon:Hide() -- otherwise the whole marker sheet shows until the first update
    raidIcon:SetPoint("RIGHT", health, "LEFT", -HEALTH - 10, 0)
    self.RaidTargetIndicator = raidIcon

    local forces = B.CreateText(self, 10, "LEFT", "OUTLINE")
    forces:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -GAP - cast - 4)
    forces:SetTextColor(1, 0.85, 0)
    self.ForcesText = forces

    -- Quest mobs: yellow "!" with progress inside the bar right before the name (the name shifts
    -- right and gets shorter accordingly, see UpdateNamePrefix)
    local quest = CreateFrame("Frame", nil, health)
    quest:SetSize(14, 14)
    local questIcon = B.Icon(quest, "Quest", 14, ns.STYLE.questColor)
    questIcon:SetPoint("LEFT")
    local questText = B.CreateText(quest, 11, "LEFT", "OUTLINE")
    questText:SetPoint("LEFT", questIcon, "RIGHT", 1, 0)
    questText:SetTextColor(unpack(ns.STYLE.questColor))
    quest.Text = questText
    quest:Hide()
    self.QuestMarker = quest

    -- Rare/elite: Blizzard's own icons in front (elite only outside instances - almost everything is elite there)
    local classIcon = health:CreateTexture(nil, "OVERLAY", nil, 6)
    classIcon:SetSize(16, 16)
    classIcon:Hide()
    self.ClassificationIcon = classIcon

    -- Execute line (Core/Style.lua)
    B.ExecuteLine(health)

    -- named for the stutter recorder: oUF's first update of all elements when a plate appears
    -- (also on target changes)
    self.UpdateAllElements = ns.PerfProbe("Plates: oUF update all", self.UpdateAllElements)
end

-- Progress of the first open quest objective from Blizzard's unit tooltip data
-- ("3/8 Kobolds slain" -> "3/8", "Area liberated: 45 %" -> "45%"). Secret -> nothing.
local QUEST_LINE = Enum.TooltipDataLineType.QuestObjective

-- Tooltip scans are cached: quest progress per GUID until the next quest update, NPC titles per
-- NPC ID, pet owners per GUID. GUIDs may be secret (instances): then no cache, scan as before.
local progressCache, titleCache, ownerCache, cacheCount = {}, {}, {}, 0
local NONE = false -- cached "nothing found"
local function CacheKey(unit, npcOnly)
    local guid = UnitGUID(unit)
    if not guid or not Readable(guid) then return end
    if npcOnly then
        local kind, _, _, _, _, npcID = strsplit("-", guid)
        if kind ~= "Creature" and kind ~= "Vehicle" then return end
        return npcID
    end
    return guid
end
local function CacheStore(cache, key, value)
    cacheCount = cacheCount + 1
    if cacheCount > 600 then -- cap: busy cities would grow it forever
        wipe(progressCache); wipe(titleCache); wipe(ownerCache)
        cacheCount = 0
    end
    if value == nil then cache[key] = NONE else cache[key] = value end
end
local function Cached(cache, key, scan, unit)
    if not key then return scan(unit) end
    local value = cache[key]
    if value == nil then
        value = scan(unit)
        CacheStore(cache, key, value)
        return value
    end
    if value == NONE then return nil end
    return value
end
ns:On("PLAYER_ENTERING_WORLD", "NamePlates.lua:670", function()
    wipe(progressCache); wipe(titleCache); wipe(ownerCache)
    cacheCount = 0
end)

local function ScanQuestProgress(unit)
    local data = C_TooltipInfo.GetUnit(unit)
    if not Readable(data) or not data or not Readable(data.lines) or not data.lines then return end
    for _, line in ipairs(data.lines) do
        if Readable(line) and Readable(line.type, line.completed, line.leftText) and line.type == QUEST_LINE
            and not line.completed and line.leftText then
            local have, need = line.leftText:match("(%d+)%s*/%s*(%d+)")
            if have then return have .. "/" .. need end
            local percent = line.leftText:match("(%d+)%s*%%")
            if percent then return percent .. "%" end
            return ""
        end
    end
end
local function QuestProgress(unit) return Cached(progressCache, CacheKey(unit), ScanQuestProgress, unit) end

-- Rare/elite icon like Blizzard's plates (NamePlateClassificationFrameMixin)
local function ClassificationAtlas(unit)
    if ns.db.plateClassification == false then return end
    local classification = UnitClassification(unit)
    if not Readable(classification) then return end
    -- classic dragons: silver = rare and rare elite, gold = elite (same as target frame and tooltip)
    if classification == "rare" or classification == "rareelite" then return "nameplates-icon-elite-silver" end
    if (classification == "elite" or classification == "worldboss") and not inInstance then
        return "nameplates-icon-elite-gold"
    end
end

-- Is the mob part of an active quest? Asks Blizzard directly (C_QuestLog), no tooltip guessing.
-- Not in M+ (quests don't count there).
local function IsQuestUnit(unit)
    if C_PartyInfo.IsChallengeModeActive and C_PartyInfo.IsChallengeModeActive() then return false end
    local related = C_QuestLog.UnitIsRelatedToActiveQuest(unit)
    return Readable(related) and related or false
end

-- Row inside the bar before the name: [rare/elite][! 3/8] Name. The name shifts right and gets
-- shorter accordingly. Runs after ApplyFriendly (which resets the name).
-- Level text like the target frame: grey/green/sage(same)/orange/red, "??" for skull levels
local function LevelString(unit)
    local level = UnitLevel(unit)
    if not Readable(level) or not level then return end
    if level <= 0 then return "|cffff2020??|r" end
    local color = GetCreatureDifficultyColor and GetCreatureDifficultyColor(level)
    if not color then return tostring(level) end
    if QuestDifficultyColors and color == QuestDifficultyColors.difficult then return "|cff8ecbb4" .. level .. "|r" end
    return ("|cff%02x%02x%02x%d|r"):format(color.r * 255, color.g * 255, color.b * 255, level)
end

local function UpdateNamePrefix(frame)
    local unit = UnitOf(frame)
    local enemy = unit and not frame.isFriendly
    local levelText = enemy and LevelString(unit)
    frame.LevelText:SetText(levelText or "")
    frame.LevelText:SetShown(levelText ~= nil)
    local levelWidth = levelText and (frame.LevelText:GetUnboundedStringWidth() + 4) or 0
    local atlas = enemy and ClassificationAtlas(unit)
    local quest = enemy and IsQuestUnit(unit)
    local icon, marker, name = frame.ClassificationIcon, frame.QuestMarker, frame.NameText

    local x = 2
    icon:ClearAllPoints()
    if atlas then
        icon:SetAtlas(atlas)
        icon:SetPoint("LEFT", frame.Health, "LEFT", x, 0)
        x = x + 16 + 2
    end
    icon:SetShown(atlas and true or false)
    marker:ClearAllPoints()
    if quest then
        local progress = QuestProgress(unit) or ""
        marker.Text:SetText(progress)
        local markerWidth = 14 + (progress ~= "" and marker.Text:GetStringWidth() + 1 or 0)
        marker:SetWidth(markerWidth)
        marker:SetPoint("LEFT", frame.Health, "LEFT", x, 0)
        x = x + markerWidth + 3
    end
    marker:SetShown(quest)

    local offset = x > 2 and x or 4
    -- Friendly name plates (NPCs, players, pets): no truncation/"..."
    local width = frame.isFriendly and 400 or NAME_WIDTH - (offset - 4) - levelWidth
    if frame.nameWidth ~= width then
        frame.nameWidth = width
        name:SetWidth(width)
        frame:UpdateTags() -- re-shorten the name for the new width
    end
    if frame.isFriendly then return end
    name:ClearAllPoints()
    name:SetPoint("LEFT", frame.Health, "LEFT", offset, 0)
end
UpdateNamePrefix = ns.PerfProbe("Plates: name prefix", UpdateNamePrefix)

-- M+ forces (computed by Blizzard; active keystones and enemies only)
local function UpdateForces(frame)
    local unit = UnitOf(frame)
    local show = unit and C_PartyInfo.IsChallengeModeActive and C_PartyInfo.IsChallengeModeActive()
        and UnitCanAttack("player", unit) and not UnitIsPlayer(unit)
    local percent
    if show then percent = select(2, C_ScenarioInfo.GetUnitCriteriaProgressValues(unit)) end
    if show and percent then
        frame.ForcesText:SetFormattedText("%.2f%%", percent)
        frame.ForcesText:Show()
    else
        frame.ForcesText:Hide()
    end
end

local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()

-- With oUF, Blizzard's own plate frame stays invisibly on top of ours and swallows clicks.
-- It keeps its position (the game stacks plates by it) but is made invisible and
-- click-through, including all children.
local function NoMouse(frame)
    if frame.EnableMouse then pcall(frame.EnableMouse, frame, false) end
    for i = 1, select("#", frame:GetChildren()) do NoMouse((select(i, frame:GetChildren()))) end
end
-- Blizzard reuses its plate frames: the whole tree once per frame, afterwards only the top one
-- (no fields on Blizzard's frames: weak set)
local parked = setmetatable({}, { __mode = "k" })

local function ParkBlizzardFrame(frame)
    local nameplate = frame:GetParent()
    local blizz = nameplate and nameplate.UnitFrame
    if not blizz then return end
    blizz:SetAlpha(0)
    if parked[blizz] then
        if blizz:IsMouseEnabled() then pcall(blizz.EnableMouse, blizz, false) end
    else
        NoMouse(blizz)
        parked[blizz] = true
    end
    -- Blizzard's "soft target" icon (sword/hand) gets attached to the plate by oUF - right on the name
    if blizz.SoftTargetFrame and blizz.SoftTargetFrame:GetParent() ~= hiddenParent then
        blizz.SoftTargetFrame:SetParent(hiddenParent)
    end
end

-- Hit area like Blizzard's: health bar plus some margin, anchored to the plate
local function SetHitBox(frame)
    local nameplate = frame:GetParent()
    if not (nameplate and nameplate.SetAllHitTestPoints) then return end
    if nameplate.CanChangeHitTestPoints and not nameplate:CanChangeHitTestPoints() then return end
    if not frame.HitBox then
        frame.HitBox = CreateFrame("Frame", nil, nameplate)
        frame.HitBox:SetPoint("CENTER", nameplate, "CENTER")
        frame.HitBox:SetSize(WIDTH + 20, HEALTH + 10)
    end
    nameplate:ClearAllHitTestPoints()
    nameplate:SetAllHitTestPoints(frame.HitBox)
end

-- Stacking: Blizzard pushes plates apart by this area - health bar plus castbar, otherwise the
-- castbar overlaps the plate below. Like Plater (Midnight): the area is centered on our plate frame
-- and re-registered on every show. /mui stack shows it in green.
local STACK_H = HEALTH + GAP + CAST + 10
local showStackBoxes = false
local function SetStackBox(frame)
    local nameplate = frame:GetParent()
    if not (nameplate and nameplate.SetStackingBoundsFrame) then return end
    if not frame.StackBox then
        frame.StackBox = CreateFrame("Frame", nil, frame)
        frame.StackBox.debug = frame.StackBox:CreateTexture(nil, "BACKGROUND")
        frame.StackBox.debug:SetAllPoints()
    end
    local box = frame.StackBox
    box:ClearAllPoints()
    -- Health bar is centered, castbar below: center the area on both
    box:SetPoint("CENTER", frame, "CENTER", 0, -(GAP + CAST) / 2)
    box:SetSize(WIDTH + 10, STACK_H)
    -- Blizzard only counts an area with a drawn texture: keep the texture on, invisible otherwise
    -- (same as Plater; without it nothing stacks)
    box.debug:SetColorTexture(0.1, 0.8, 0.1, showStackBoxes and 0.35 or 0)
    nameplate:SetStackingBoundsFrame(box)
end

ns.AddCommand("stack", L["Show the nameplate stacking area"], function()
    showStackBoxes = not showStackBoxes
    for frame in pairs(plates) do
        if frame.StackBox then frame.StackBox.debug:SetColorTexture(0.1, 0.8, 0.1, showStackBoxes and 0.35 or 0) end
    end
    local value = C_CVar.GetCVar("nameplateStackingTypes")
    local on = C_CVar.GetCVarBitfield and C_CVar.GetCVarBitfield("nameplateStackingTypes", Enum.NamePlateStackType.Enemy)
    ns.Print("Stacking: %s (CVar %s)", tostring(on), tostring(value))
end, true)

-- Blizzard marks minor mobs as "simplified" and shrinks their plate internally, so they stack
-- far too tightly. Our plates always have the same size -> turn it off.
local function NotSimplified(unit)
    if unit and C_NamePlateManager.SetNamePlateSimplified then
        pcall(C_NamePlateManager.SetNamePlateSimplified, unit, false)
    end
end
if NamePlateUnitFrameMixin and NamePlateUnitFrameMixin.UpdateIsSimplified then
    ns.Hook("Hook NamePlates.lua:870", NamePlateUnitFrameMixin, "UpdateIsSimplified", function(blizzFrame)
        local nameplate = blizzFrame.GetNamePlateFrame and blizzFrame:GetNamePlateFrame()
        if nameplate and nameplate.unitFrame and nameplate.unitFrame.isNamePlate then NotSimplified(blizzFrame.unit) end
    end)
end

-- Blizzard's (hidden) plate frame resets the hit area to its own bar on every update - set ours
-- again right after (same tick, allowed in combat too)
if NamePlateUnitFrameMixin and NamePlateUnitFrameMixin.UpdateHitTestArea then
    ns.Hook("Hook NamePlates.lua:879", NamePlateUnitFrameMixin, "UpdateHitTestArea", function(blizzFrame)
        local nameplate = blizzFrame.GetNamePlateFrame and blizzFrame:GetNamePlateFrame()
        local frame = nameplate and nameplate.unitFrame
        if frame and frame.isNamePlate and frame:IsShown() then SetHitBox(frame) end
    end)
end

-- Pet owner from the tooltip line ("Pet of Kalithera Novaris" / "X's Pet") - first name only.
-- Texts may be secret in instances; then no line.
local OWNER_PATTERNS
local function OwnerPatterns()
    if OWNER_PATTERNS then return OWNER_PATTERNS end
    OWNER_PATTERNS = {}
    for _, key in ipairs({ "UNITNAME_TITLE_PET", "UNITNAME_TITLE_MINION", "UNITNAME_TITLE_GUARDIAN",
        "UNITNAME_TITLE_COMPANION", "UNITNAME_TITLE_CHARM", "UNITNAME_TITLE_CREATION" }) do
        local format = _G[key]
        if type(format) == "string" and format:find("%%s") then
            local escaped = format:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
            local pattern = "^" .. escaped:gsub("%%s", "(.+)") .. "$"
            OWNER_PATTERNS[#OWNER_PATTERNS + 1] = pattern
        end
    end
    return OWNER_PATTERNS
end

local function ScanPetOwner(unit)
    if not (C_TooltipInfo and C_TooltipInfo.GetUnit) then return end
    local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
    local lines = ok and data and data.lines
    if not lines then return end
    for i = 2, math.min(#lines, 3) do
        local text = lines[i] and lines[i].leftText
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            for _, pattern in ipairs(OwnerPatterns()) do
                local owner = text:match(pattern)
                if owner then return (owner:match("^(%S+)")) end
            end
        end
    end
end

local FRIENDLY_NAME_SIZE = { small = 12, medium = 14, large = 16 } -- "Name size" setting

-- NPC title from the tooltip line below the name ("Mining Trainer"); level lines don't count
local function ScanNpcTitle(unit)
    if not (C_TooltipInfo and C_TooltipInfo.GetUnit) then return end
    local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
    local line = ok and data and data.lines and data.lines[2]
    local text = line and line.leftText
    if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) or text == "" then return end
    if text:find("%d") then return end -- "Level 30", "Level 12 Humanoid"
    return text
end
local function PetOwner(unit) return Cached(ownerCache, CacheKey(unit), ScanPetOwner, unit) end
local function NpcTitle(unit) return Cached(titleCache, CacheKey(unit, true), ScanNpcTitle, unit) end

-- German genitive ("Kalitheras" / "Mox'") on deDE, otherwise "Kalithera's pet"
local function PetTitle(owner)
    if ns.LOCALE == "deDE" then
        local ends = owner:lower():match("[sßxz]$") or owner:lower():match("tz$")
        return (ends and (owner .. "'") or (owner .. "s")) .. " " .. L["Companion"]
    end
    return L["%s's pet"]:format(owner)
end

-- Friendly plates: name only (class or reaction color, 14 px), no bars; pets get a short owner
-- line below
local function ApplyFriendly(frame, unit)
    local friendly = not UnitCanAttack("player", unit)
    frame.isFriendly = friendly
    frame.Health:SetAlpha(friendly and 0 or 1)
    frame.HealthShadow:SetAlpha(friendly and 0 or 1) -- lies on the plate, not on the bar
    frame.Castbar:SetAlpha(friendly and 0 or 1)
    for _, row in ipairs(frame.AuraRows) do row:SetShown(not friendly) end
    frame.NameText:ClearAllPoints()
    frame.NameText:SetParent(friendly and frame or frame.Health)
    -- raid marker: lives on the health bar, which is invisible on friendly plates -> above the name
    local raid = frame.RaidTargetIndicator
    raid:SetParent(friendly and frame or frame.Health)
    raid:SetDrawLayer("OVERLAY", 7)
    raid:ClearAllPoints()
    if friendly then
        raid:SetSize(20, 20)
        raid:SetPoint("BOTTOM", frame.NameText, "TOP", 0, 2)
    else
        raid:SetSize(22, 22)
        raid:SetPoint("RIGHT", frame.Health, "LEFT", -HEALTH - 10, 0)
    end
    local controlled = friendly and UnitPlayerControlled(unit)
    if issecretvalue and issecretvalue(controlled) then controlled = false end -- may be secret in instances
    local isPlayer = UnitIsPlayer(unit)
    if issecretvalue and issecretvalue(isPlayer) then isPlayer = false end
    local owner = controlled and not isPlayer and PetOwner(unit) or nil
    -- Second line: owner for pets, otherwise the NPC title ("Mining Trainer")
    if ns.db.npPetOwner == false then owner = nil end
    local subline = owner and PetTitle(owner)
        or (friendly and not isPlayer and not controlled and ns.db.npNpcTitle ~= false and NpcTitle(unit)) or nil
    -- SetFont re-measures the text: only when the size really changes
    local nameSize = friendly and (FRIENDLY_NAME_SIZE[ns.db.npNameSize or "medium"] or 14) or 12
    if frame.muiNameSize ~= nameSize then
        frame.muiNameSize = nameSize
        ns.SetFont(frame.NameText, nameSize, "OUTLINE")
    end
    frame.SubText:SetShown(subline ~= nil)
    if subline then
        frame.SubText:ClearAllPoints()
        frame.SubText:SetPoint("TOP", frame.NameText, "BOTTOM", 0, -1)
        frame.SubText:SetText(subline)
    end
    if friendly then
        frame.NameText:SetPoint("CENTER", frame, "CENTER", 0, subline and 6 or 0)
        frame.NameText:SetJustifyH("CENTER")
        -- Players: class color; NPCs/pets: friendly sage, neutral yellow, hostile (not attackable,
        -- e.g. Horde on a PvE realm) red
        local _, class = UnitClass(unit)
        local color = isPlayer and Readable(class) and class and RAID_CLASS_COLORS[class]
        -- players of the other faction you can't attack (not flagged): plain yellow, so they stand out
        local faction, own = UnitFactionGroup(unit), UnitFactionGroup("player")
        if isPlayer and Readable(faction) and Readable(own) and faction and own and faction ~= own then
            frame.NameText:SetTextColor(C.neutral[1], C.neutral[2], C.neutral[3])
        elseif color then
            frame.NameText:SetTextColor(color.r, color.g, color.b)
        elseif not isPlayer then
            local reaction = UnitReaction(unit, "player")
            if not Readable(reaction) then reaction = nil end
            local c = (reaction and reaction >= 5 and ns.UI.ACCENT) or (reaction == 4 and C.neutral)
                or (reaction and reaction <= 3 and C.hostile) or ns.UI.ACCENT
            frame.NameText:SetTextColor(c[1], c[2], c[3])
        else
            frame.NameText:SetTextColor(1, 1, 1)
        end
        frame.PercentText:Hide()
    else
        frame.NameText:SetPoint("LEFT", frame.Health, "LEFT", 4, 0)
        frame.NameText:SetJustifyH("LEFT")
        frame.NameText:SetTextColor(1, 1, 1)
        frame.PercentText:Show()
    end
end
ApplyFriendly = ns.PerfProbe("Plates: friendly", ApplyFriendly)

-- Widgets of plugins (MeredanUI_API.AddNameplateWidget): one empty frame per widget and plate, made
-- the first time the plate shows with the widget known; the plugin fills it. Plates are reused, so
-- each holder is built once and only updated after that.
local function PlaceWidget(holder, frame, position)
    local health = frame.Health
    holder:ClearAllPoints()
    if position == "LEFT" then
        holder:SetPoint("RIGHT", health, "LEFT", -GAP - 2, 0)
    elseif position == "RIGHT" then -- beside the crowd control icon
        holder:SetPoint("LEFT", health, "RIGHT", GAP + CC_AURA + 4, 0)
    else -- below the cast bar
        holder:SetPoint("TOP", health, "BOTTOM", 0, -GAP - CAST - 4)
    end
end

local function UpdateWidgets(frame, unit)
    local list = ns.pluginNameplateWidgets
    if not (list and #list > 0 and unit) then return end
    frame.muiWidgets = frame.muiWidgets or {}
    for _, widget in ipairs(list) do
        local holder = frame.muiWidgets[widget.key]
        if not holder then
            holder = CreateFrame("Frame", nil, frame)
            holder:SetSize(1, 1)
            holder:SetFrameLevel(frame:GetFrameLevel() + 10)
            PlaceWidget(holder, frame, widget.position)
            frame.muiWidgets[widget.key] = holder
            if widget.create then widget.create(holder) end
        end
        holder:Show()
        local info = frame.muiWidgetInfo or {}
        frame.muiWidgetInfo = info
        info.friendly = frame.isFriendly and true or false
        info.forces = frame.ForcesText and frame.ForcesText:IsShown() or false
        info.health = frame.Health
        widget.update(holder, unit, info)
    end
end

local function HideWidgets(frame)
    for _, holder in pairs(frame.muiWidgets or {}) do holder:Hide() end
end

function ns.UpdateNameplateWidgets()
    for frame in pairs(plates) do
        local unit = UnitOf(frame)
        if unit and frame:IsShown() then UpdateWidgets(frame, unit) end
    end
end

-- named for the stutter recorder: building a new plate (only when Blizzard needs one more)
oUF:RegisterStyle("MeredanPlate", ns.PerfProbe("Plate add: build", Style))

oUF:Factory(function(self)
    -- off, or another nameplate addon does the job (Core/OtherAddons.lua)
    if not ns.ModuleOn("nameplates") then return end
    self:SetActiveStyle("MeredanPlate")
    local driver = self:SpawnNamePlates("MeredanUIPlate")
    -- name its events for the stutter recorder (Core/PerfLibs.lua): plates appearing run through here
    driver:SetScript("OnEvent", ns.ProbedOnEvent("oUF nameplates", driver:GetScript("OnEvent")))
    driver:SetSize(PLATE_W, PLATE_H) -- plate size (the hit area is limited to it)
    if ns.Questie then ns.Questie.RestoreNameplateSettings() end
    -- Blizzard resets the plate size to its own on every options/window change (also on login),
    -- after which plates stack too tightly. Re-apply our size right away.
    if NamePlateDriverFrame and NamePlateDriverFrame.UpdateNamePlateSize then
        ns.Hook("Hook NamePlates.lua:1085", NamePlateDriverFrame, "UpdateNamePlateSize", function()
            ns.AfterCombat(function() C_NamePlate.SetNamePlateSize(PLATE_W, PLATE_H) end)
        end)
    end
    -- each step named for the stutter recorder: a plate appearing cost 30-130 ms in cities
    local P = ns.PerfProbe
    local park, hit, stack = P("Plate add: park Blizzard", ParkBlizzardFrame), P("Plate add: hit box", SetHitBox), P("Plate add: stack box", SetStackBox)
    local simple, friendly = P("Plate add: not simplified", NotSimplified), P("Plate add: friendly look", ApplyFriendly)
    local forces, prefix, alpha = P("Plate add: forces", UpdateForces), P("Plate add: name prefix", UpdateNamePrefix), P("Plate add: alpha", UpdateAlpha)
    local questie = C_AddOns.IsAddOnLoaded("Questie")
    driver:SetAddedCallback(function(frame, _, unit)
        park(frame)
        hit(frame)
        stack(frame)
        simple(unit)
        friendly(frame, unit)
        forces(frame)
        prefix(frame)
        alpha(frame)
        UpdateWidgets(frame, unit)
        -- Questie adds its icon on the same event (only with Questie: no timer per plate otherwise)
        if questie then ns.After("Timer NamePlates.lua:1106", 0, function() PlaceQuestieIcon(frame) end) end
    end)
    driver:SetTargetCallback(function() end)
    driver:SetRemovedCallback(function(frame) HideWidgets(frame) end)
    -- oUF enlarges the hit area with huge negative insets, which makes plates unclickable.
    -- 0 = exactly our HitBox area.
    local function ResetInsets()
        ns.AfterCombat(function()
            C_NamePlateManager.SetNamePlateHitTestInsets(Enum.NamePlateType.Enemy, 0, 0, 0, 0)
            C_NamePlateManager.SetNamePlateHitTestInsets(Enum.NamePlateType.Friendly, 0, 0, 0, 0)
        end)
    end
    ResetInsets()
    ns.After("Timer NamePlates.lua:1119", 0, ResetInsets) -- after oUF's own PLAYER_LOGIN
    -- Stack enemy plates instead of overlapping (Blizzard option, set once; your later choice wins)
    if not ns.db.nameplatesStackSet and C_CVar.GetCVar("nameplateStackingTypes") then
        ns.AfterCombat(function()
            local ok = pcall(C_CVar.SetCVarBitfield, "nameplateStackingTypes", Enum.NamePlateStackType.Enemy, true)
            if ok then ns.db.nameplatesStackSet = true end
        end)
    end
    -- mUI's plate CVars, temporary (ns.LookCVar), every login: same size for all plates (otherwise
    -- Blizzard enlarges the target and stacks by the normal size, so it overlapped the others; mUI
    -- dims the others instead), always show plates, and mUI names instead of Blizzard's world names
    ns.AfterCombat(function()
        for _, cvar in ipairs({ "nameplateSelectedScale", "nameplateMinScale", "nameplateMaxScale" }) do
            ns.LookCVar(cvar, "1")
        end
        ns.LookCVar("nameplateShowAll", "1")
        ns.SetMuiNames(ns.db.npMuiNames ~= false)
    end)
end)

-- "mUI names instead of Blizzard names": on = Blizzard world names off, friendly NPCs and pets on
-- mUI plates; off = the player's own settings again. Temporary CVars, works without reload.
-- Enemy player and NPC names stay Blizzard's: plates only show up close (and players of the other
-- faction you can't attack may get none), so without the world name distant units would have no name
-- at all. Blizzard has no switch for neutral NPCs alone, so it is all NPCs. The world name hides by
-- itself while a plate shows.
local WORLD_NAME_CVARS = { "UnitNameFriendlyPlayerName",
    "UnitNamePlayerGuild", "UnitNameFriendlyGuardianName", "UnitNameFriendlyMinionName", "UnitNameFriendlyTotemName",
    "UnitNameEnemyPetName", "UnitNameEnemyGuardianName", "UnitNameEnemyMinionName", "UnitNameEnemyTotemName",
    "UnitNameFriendlySpecialNPCName", "UnitNameInteractiveNPC", "UnitNameFriendlyPetName" }
local MUI_PLATE_CVARS = { "nameplateShowFriendlyNpcs", "nameplateShowFriendlyPlayerPets", "nameplateShowFriendlyPlayers" }
-- In instances friendly plates are forbidden (Blizzard draws them, addons can't touch them): pets
-- and NPCs would get Blizzard's full bars there, so they stay off; players keep name-only plates.
local INSTANCE_OFF = { nameplateShowFriendlyNpcs = true, nameplateShowFriendlyPlayerPets = true }
function ns.SetMuiNames(useMui)
    ns.db.npMuiNames = useMui and true or false
    ns.AfterCombat(function()
        local inInstance = IsInInstance()
        -- temporary values; off = drop them, the player's own settings apply again
        for _, cvar in ipairs(WORLD_NAME_CVARS) do ns.LookCVar(cvar, useMui and "0" or nil) end
        -- on: older mUI versions saved it as off for good
        ns.LookCVar("UnitNameEnemyPlayerName", useMui and "1" or nil)
        ns.LookCVar("UnitNameHostleNPC", useMui and "1" or nil)
        ns.LookCVar("UnitNameNPC", useMui and "1" or nil)
        for _, cvar in ipairs(MUI_PLATE_CVARS) do
            local value = useMui and ((inInstance and INSTANCE_OFF[cvar]) and "0" or "1") or nil
            ns.LookCVar(cvar, value)
        end
        -- Blizzard's own friendly player plates (instances): name only, in class colour - like ours
        -- outside. Blizzard's options for exactly that, set temporarily like the rest.
        -- totems, guardians and minions of friendly players: no Blizzard bars in instances (outside
        -- the player's own settings stay)
        for _, cvar in ipairs({ "nameplateShowFriendlyPlayerTotems", "nameplateShowFriendlyPlayerGuardians",
            "nameplateShowFriendlyPlayerMinions" }) do
            ns.LookCVar(cvar, (useMui and inInstance) and "0" or nil)
        end
        ns.LookCVar("nameplateShowOnlyNameForFriendlyPlayerUnits", useMui and "1" or nil)
        ns.LookCVar("nameplateUseClassColorForFriendlyPlayerUnitNames", useMui and "1" or nil)
    end)
end
ns:On("PLAYER_ENTERING_WORLD", "NamePlates.lua:1179", function()
    if ns.db and ns.db.npMuiNames ~= false and ns.ModuleOn("nameplates") then ns.SetMuiNames(true) end
end)

-- Settings changed (name size, title, owner): rebuild all visible plates
function ns.RefreshNamePlates()
    for frame in pairs(plates) do
        local unit = UnitOf(frame)
        if unit and frame:IsShown() then
            ApplyFriendly(frame, unit)
            UpdateNamePrefix(frame)
        end
    end
end

ns:On("PLAYER_TARGET_CHANGED", "NamePlates.lua:1194", function()
    for frame in pairs(plates) do UpdateAlpha(frame) end
end)
-- Quest progress changed: update all plates once, batched (events arrive in bursts)
local questPending = false
local function QueueQuestUpdate()
    if questPending then return end
    questPending = true
    ns.After("Timer NamePlates.lua:1202", 0.2, function()
        questPending = false
        wipe(progressCache) -- progress changed: scan again
        for frame in pairs(plates) do if UnitOf(frame) then UpdateNamePrefix(frame) end end
    end)
end
ns:On("QUEST_LOG_UPDATE", "NamePlates.lua:1208", QueueQuestUpdate)
ns:On("UNIT_CLASSIFICATION_CHANGED", "NamePlates.lua:1209", QueueQuestUpdate)
-- level up of a mob (rare, but e.g. scaling): refresh its level text
ns:On("UNIT_LEVEL", "NamePlates.lua:1211", function(_, unit)
    if type(unit) ~= "string" or not unit:find("^nameplate") then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if plate and plate.unitFrame and plates[plate.unitFrame] then UpdateNamePrefix(plate.unitFrame) end
end)
ns:On("QUEST_LOG_CRITERIA_UPDATE", "NamePlates.lua:1216", QueueQuestUpdate)
ns:On("UNIT_QUEST_LOG_CHANGED", "NamePlates.lua:1217", function(_, unit) if unit == "player" then QueueQuestUpdate() end end)
ns:On("SCENARIO_CRITERIA_UPDATE", "NamePlates.lua:1218", function()
    for frame in pairs(plates) do if UnitOf(frame) then UpdateForces(frame) end end
end)
local function RecolorAll()
    for frame in pairs(plates) do
        if UnitOf(frame) and not frame.isFriendly then UpdateHealthColor(frame) end
    end
end
ns:On("PLAYER_REGEN_DISABLED", "NamePlates.lua:1226", RecolorAll)
ns:On("PLAYER_REGEN_ENABLED", "NamePlates.lua:1227", RecolorAll)
-- Threat changes come per mob: recolor only that plate. Other tokens (target, boss1 ...) or
-- events without unit: one batched pass over all plates (threat events are unreliable in
-- Forever, so nothing is dropped).
local recolorPending = false
ns:On("UNIT_THREAT_LIST_UPDATE", "NamePlates.lua:1232", function(_, unit)
    if unit and not issecretvalue(unit) then
        -- tokens like "target" or "boss1" never equal a plate's "nameplateN": ask the client for the plate
        -- some tokens are refused by the call (target-of-target and alike): then the batched pass below
        local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
        if not ok then plate = nil end
        local frame = plate and plate.unitFrame
        if frame and plates[frame] then
            if not frame.isFriendly then UpdateHealthColor(frame) end
            return
        end
    end
    if recolorPending then return end
    recolorPending = true
    ns.After("Timer NamePlates.lua:1246", 0.2, function()
        recolorPending = false
        RecolorAll()
    end)
end)

-- Mouse over a plate: there is no "mouse left" event, so poll briefly
local hoverTicker
local function UpdateHover()
    local any = false
    for frame in pairs(plates) do
        local unit = UnitOf(frame)
        local over = false
        if unit and frame:IsShown() then
            local same = UnitIsUnit(unit, "mouseover")
            over = Readable(same) and same or false
        end
        if frame.hovered ~= over then
            frame.hovered = over
            UpdateAlpha(frame)
        end
        any = any or over
    end
    if not any and hoverTicker then
        hoverTicker:Cancel()
        hoverTicker = nil
    end
end
ns:On("UPDATE_MOUSEOVER_UNIT", "NamePlates.lua:1274", function()
    UpdateHover()
    if not hoverTicker then hoverTicker = ns.NewTicker("Timer NamePlates.lua:1276", 0.1, UpdateHover) end
end)
