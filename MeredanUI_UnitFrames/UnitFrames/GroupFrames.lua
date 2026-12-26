-- Grid-style group and raid frames (oUF headers, one column per 5-man group, player included);
-- Blizzard's party/raid frames are hidden. Group (up to 15 players) sits left of the player frame,
-- raids from 16 players bottom left above the chat; the healer layout has its own placement.
-- Health/auras are secret in combat on Midnight - values only go through oUF into StatusBar:SetValue.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local oUF = ns.oUF
local UpdateAggro, UpdateMissingBuff, missingFrames -- defined below (aggro, missing buffs)

-- Fixed sizes (healer layout has its own in ns.HEALER). kind = "group", "raid" or "raid40".
local SIZES = { group = { 130, 62 }, raid = { 96, 44 }, raid40 = { 72, 32 } }
local function Size(kind)
    local size = SIZES[kind] or SIZES.raid
    return ns.Snap(size[1]), ns.Snap(size[2])
end
local GAP = 4               -- between frames and columns
local DEBUFF_SIZE, DEBUFF_MAX = 16, 3
local BOSS_SIZE, BOSS_MAX = 30, 2 -- boss/role debuffs, large and centered above the name;
-- max 2 - Blizzard's container adapts its width, so anchored at the center 1 or 2 stay centered
local ICON_SIZE = 12        -- role, defensives, leader
local STATUS_ICON = 14      -- status icons below the name
local HEALER_BOSS_SIZE = 24 -- healer layout: smaller, the frame is busier
local HOT_SIZE, HOT_SIZE_RAID = 16, 12 -- healer: own HoTs bottom right, marker top right
-- Healer spots per class (Forever IDs, all ranks): "hots" = fixed spots bottom right, right to left;
-- "marker" = one spot top right for the spell you keep on one person; "ownDebuff" = your own debuff
-- shown grey under a spot ("marker" or a hot index): Weakened Soul under the shield, Forbearance
-- under Blessing of Protection. Harmful auras on friends can't be matched by spell ID, so that slot
-- takes any debuff you cast on them. A missing aura leaves its spot empty (nothing slides).
-- IDs = the aura on the target (SpellEffect, Forever 1.60.1): some spells apply a different spell.
local RENEW = { 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315 }
local REJUVENATION = { 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 }
local HEALER_SPELLS = {
    PRIEST = {
        marker = { 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901 },      -- Power Word: Shield
        ownDebuff = "marker", ownDebuffIcon = 6788,                                     -- Weakened Soul
        hots = {
            RENEW,
            { 401859, 401877, 1240848, 1240849 },               -- Prayer of Mending: aura on the target per rank
            { 1277462, 1277634, 1277638, 1277639, 1277640,      -- Contingency Plan (racial): ward,
              1277463, 1277464, 1277465, 1277466, 1277467,      -- then the shield
              1277456, 1277457, 1277458, 1277459, 1277460 },    -- and the HoT once it triggers
        },
    },
    DRUID = {
        marker = { 2893 },                                                              -- Abolish Poison
        hots = {
            REJUVENATION,
            { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 },                   -- Regrowth
            { 408120, 1238214, 1238215 },                                               -- Wild Growth
        },
    },
    SHAMAN = {
        hots = { { 408521, 1239242, 1239243 } },                                        -- Riptide
    },
    PALADIN = {
        marker = { 1310911, 1310909, 1311593, 1311597 },     -- Light's Vigil (cast ID for the icon, then the auras)
        ownDebuff = 2, ownDebuffIcon = 25771,                                           -- Forbearance
        hots = {
            { 1044 },                                                                   -- Blessing of Freedom
            { 1022, 5599, 10278 },                                                      -- Blessing of Protection
            { 6940, 20729 },                                                            -- Blessing of Sacrifice
        },
    },
}
ns.GroupHealerSpells = HEALER_SPELLS -- settings page and preview (Config/GroupSettings.lua)
-- Tank cooldowns (the aura on the tank; all ranks). Last Stand: the talent applies 12976 in Classic,
-- the cast ID is listed too.
local TANK_SPELLS = {
    { key = "shieldWall", ids = { 871 } },
    { key = "lastStand", ids = { 12975, 12976 } },
    { key = "barkskin", ids = { 22812 } },
    { key = "frenziedRegeneration", ids = { 22842, 22895, 22896 } },
    { key = "divineProtection", ids = { 498, 5573 } },
    { key = "divineShield", ids = { 642, 1020 } },
}
ns.GroupTankSpells = TANK_SPELLS
function ns.GroupTankSpellSet(set)
    local off = set and set.tankSpells or {}
    local ids = {}
    for _, spell in ipairs(TANK_SPELLS) do
        if off[spell.key] ~= false then
            for _, id in ipairs(spell.ids) do ids[id] = true end
        end
    end
    return ids
end
local DISPEL_TYPES = { Magic = true, Curse = true, Disease = true, Poison = true }
local LEADER_SIZE = 13      -- crown top left, same size as role icons (white: gold is hard to see this small)
local POWER_HEIGHT = 4      -- healer mana bar (bottom of the frame)
local BOSS_BAR_RESERVE = 260 -- kept free right of the raid for the boss timers left of the player frame
-- The thin shell reaches outside each frame, so the gap has to clear two shells
local function FrameGap() return ns.Snap(GAP) + 2 * ns.ThinShellReach() end
local RAID_CHAT_GAP = 90   -- raid <-> top of the chat (room for edit box and tabs)
local testing = false       -- running demo ("group"/"raid"/"raid40", below): mana even without healers
local hidden = CreateFrame("Frame")
hidden:Hide()

local function Enabled() return ns.db.groupFrames ~= false end

-- oUF keeps a header button's unit in __unit; .unit may stay empty (see UnitFrames.lua)
local function UnitOf(frame)
    return frame and (frame.__unit or frame.unit or frame:GetAttribute("unit"))
end

-- Role icons: each role can be switched on/off (default tank + healer); 3D or flat by iconStyle
local ROLE_ICONS = { TANK = "RoleTank", HEALER = "RoleHeal", DAMAGER = "RoleDamage" }
local ROLE_SETTING = { TANK = "roleIconTank", HEALER = "roleIconHealer", DAMAGER = "roleIconDamager" }

-- Show the role icon on the texture (or hide it): false when the role has none or it is switched off.
local function SetRoleIcon(element, role)
    local key = ROLE_SETTING[role or ""]
    local on = key and ns.db[key]
    if role == "DAMAGER" then on = on == true else on = on ~= false end
    if not (key and on) then
        element:Hide()
        return
    end
    local is3D = ns.Icons3D()
    ns.SetIcon(element, ROLE_ICONS[role] .. (is3D and "3D" or ""))
    if is3D then element:SetVertexColor(1, 1, 1) else element:SetVertexColor(unpack(ns.UI.TEXT)) end
    element:Show()
end
-- Mana for every mana user (a tank wants to see whether healer and casters can still cast).
-- Power type can be secret in instances: then the class decides.
local MANA_CLASSES = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true, MAGE = true,
    WARLOCK = true, HUNTER = true }
local function ShowsMana(self)
    local unit = UnitOf(self)
    if not unit then return false end
    local powerType = UnitPowerType(unit)
    if ns.Readable(powerType) then return powerType == Enum.PowerType.Mana end
    local class = UnitClassBase and UnitClassBase(unit)
    return ns.Readable(class) and MANA_CLASSES[class] or false
end

-- Mana bar (setting per group size): healers, all mana users or off
local function PowerVisibility(power)
    -- Style() runs before oUF sets __owner: the bar's parent is the same frame
    local frame = power.__owner or power:GetParent()
    local mode = frame.muiManaMode or "healers"
    if mode == "off" then return power:Hide() end
    if testing then return power:SetShown(mode == "all" or frame.muiDemoRole == "HEALER") end
    if mode == "healers" then
        local role = UnitGroupRolesAssigned(UnitOf(frame))
        return power:SetShown(ns.Readable(role) and role == "HEALER" and ShowsMana(frame) or false)
    end
    power:SetShown(ShowsMana(frame))
end

local UpdateTank -- below (tank detection)
local function UpdateRole(self)
    local role = UnitGroupRolesAssigned(UnitOf(self))
    if self.Power then PowerVisibility(self.Power) end
    if UpdateTank then UpdateTank(self) end
    SetRoleIcon(self.GroupRoleIndicator, ns.Readable(role) and role or nil)
end

-- Offline and AFK icons (secret values -> show nothing); from Health.PostUpdate and flag events
local function UpdateFlags(self)
    local unit = UnitOf(self)
    if not unit or not self.OfflineIcon then return end
    local connected, afk = UnitIsConnected(unit), UnitIsAFK(unit)
    local offline = ns.Readable(connected) and connected == false
    local away = not offline and ns.Readable(afk) and afk == true
    self.OfflineIcon:SetShown(offline)
    self.AfkIcon:SetShown(away)
end

-- Healer: missing health ("-123") replaces the name in the same spot. Health can be secret, so
-- never compare it - step curves set the text alpha instead: at 100% the name shows, below it the
-- number. Dead/offline: always the name.
local nameAlphaCurve, deficitAlphaCurve
if C_CurveUtil and C_CurveUtil.CreateCurve then
    nameAlphaCurve = C_CurveUtil.CreateCurve()
    nameAlphaCurve:SetType(Enum.LuaCurveType.Step)
    nameAlphaCurve:AddPoint(0, 0)
    nameAlphaCurve:AddPoint(1, 1)
    deficitAlphaCurve = C_CurveUtil.CreateCurve()
    deficitAlphaCurve:SetType(Enum.LuaCurveType.Step)
    deficitAlphaCurve:AddPoint(0, 1)
    deficitAlphaCurve:AddPoint(1, 0)
end

-- Name colour (class or white) and the health text (shown when hurt; with "replaces the name"
-- the name fades out meanwhile). Health may be secret: alphas come from the step curves.
local function NameColour(self, unit)
    if self.muiNameClass and unit then
        local class = UnitClassBase and UnitClassBase(unit)
        local color = ns.Readable(class) and class and RAID_CLASS_COLORS[class]
        if color then return color.r, color.g, color.b end
    end
    return 1, 1, 1
end
local function UpdateNameOrDeficit(self, unit)
    local deficit = self.muiDeficit
    if not deficit or self.muiDemo or not nameAlphaCurve then return end
    unit = unit or UnitOf(self)
    if not unit then return end
    local r, g, b = NameColour(self, unit)
    local dead, online = UnitIsDeadOrGhost(unit), UnitIsConnected(unit)
    if (ns.Readable(dead) and dead) or (ns.Readable(online) and not online) then
        self.muiName:SetTextColor(r, g, b, 1)
        deficit:SetTextColor(1, 1, 1, 0)
        deficit.minus:SetTextColor(1, 1, 1, 0)
        return
    end
    local deficitAlpha = UnitHealthPercent(unit, true, deficitAlphaCurve)
    if self.muiReplaces then
        self.muiName:SetTextColor(r, g, b, UnitHealthPercent(unit, true, nameAlphaCurve))
    else
        self.muiName:SetTextColor(r, g, b, 1)
    end
    deficit:SetTextColor(1, 1, 1, deficitAlpha)
    deficit.minus:SetTextColor(1, 1, 1, deficitAlpha)
end

local function UpdateStatusIcons(health, unit)
    ns.UpdateDeathIcons(health, unit)
    UpdateFlags(health.__owner, nil, unit)
    UpdateNameOrDeficit(health.__owner, unit)
end

-- oUF sets Blizzard's texture for leader and ready check every time: switch back to ours
local function UpdateLeaderIcon(icon, isLeader)
    if isLeader then ns.SetStatusIcon(icon, "Leader") end
end

local READY_ICONS = { ready = "Check", notready = "Close", waiting = "ReadyPending" }
-- On READY_CHECK_FINISHED Forever returns no status for anyone, so oUF calls us with nil. Keep the
-- last status until fade-out; anyone still waiting counts as "not ready" (like Blizzard).
local function UpdateReadyIcon(icon, status)
    if status then
        icon.muiLast = status
    elseif icon:IsShown() and icon.muiLast then
        status = icon.muiLast == "waiting" and "notready" or icon.muiLast
    end
    ns.SetStatusIcon(icon, READY_ICONS[status] or "ReadyPending",
        ns.STYLE.readyColors[status] or ns.STYLE.readyColors.waiting)
end

-- Tank detection ("Tank is": role only, or auto = role, main tank, or a tank stance/form) ---------
-- Stances are auras; they may be secret in combat: the last state stays until the fight ends.
local TANK_STANCES = { 71, 5487, 9634, 25780 } -- Defensive Stance, Bear Form, Dire Bear Form, Righteous Fury
local stanceNames
local function IsTank(self)
    local unit = UnitOf(self)
    if not unit then return false end
    local role = UnitGroupRolesAssigned(unit)
    if ns.Readable(role) and role == "TANK" then return true end
    if self.muiTankIs == "role" then return false end
    local main = GetPartyAssignment and GetPartyAssignment("MAINTANK", unit)
    if ns.Readable(main) and main then return true end
    if InCombatLockdown() then return self.muiIsTank or false end
    if not stanceNames then
        stanceNames = {}
        for _, id in ipairs(TANK_STANCES) do
            local name = C_Spell.GetSpellName(id)
            if name then stanceNames[#stanceNames + 1] = name end
        end
    end
    for _, name in ipairs(stanceNames) do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, "HELPFUL")
        if ok and not (issecretvalue and issecretvalue(aura)) and aura then return true end
    end
    return false
end
-- Tank cooldowns show only on tanks (container shown/hidden: allowed in combat)
function UpdateTank(self)
    if self.muiDemo then return end
    self.muiIsTank = IsTank(self)
    if self.muiTankCDs then self.muiTankCDs:SetShown(self.muiIsTank and self.muiTankShow or false) end
end

-- Aggro on group frames (oUF ThreatIndicator, custom display) -----------------------------------
local aggroLog = {}
local AGGRO_COLOR, WARN_COLOR = { 0.85, 0.12, 0.12 }, { 1, 0.6, 0.1 }
function UpdateAggro(self, _, unit)
    if self.muiDemo then return end
    local own = UnitOf(self)
    if unit and unit ~= own then return end
    local element = self.ThreatIndicator
    local status = own and UnitThreatSituation(own)
    -- Debug: log status changes to DevLog
    if DevLog and own then
        local shown = issecretvalue and issecretvalue(status) and "secret" or tostring(status)
        if aggroLog[own] ~= shown then
            aggroLog[own] = shown
            DevLog("Aggro", own, UnitName(own), shown, UnitGroupRolesAssigned(own))
        end
    end
    if status == nil or (issecretvalue and issecretvalue(status)) then return element:Hide() end
    local mode = self.muiAggroMode or "notTanks"
    if mode == "off" or (mode == "notTanks" and self.muiIsTank) then return element:Hide() end
    local color
    if status >= 2 then color = AGGRO_COLOR elseif status == 1 and self.muiAggroWarn ~= false then color = WARN_COLOR end
    if not color then return element:Hide() end
    local edges = self.muiAggroThick == false and element.thin or element.edges
    for _, list in ipairs({ element.thin, element.edges }) do
        for _, edge in ipairs(list) do
            if list == edges then edge:SetVertexColor(color[1], color[2], color[3], 1); edge:Show() else edge:Hide() end
        end
    end
    element:Show()
end

-- Own polling instead of relying on the oUF event: on Forever UNIT_THREAT_SITUATION_UPDATE never
-- reached the group frames. Every 0.3 s in combat, then once more to clean up. Read-only.
do
    local wasInCombat = false
    ns.NewTicker("Timer GroupFrames.lua:310", 0.3, function()
        local combat = UnitAffectingCombat("player")
        if issecretvalue and issecretvalue(combat) then combat = false end
        local inCombat = combat or InCombatLockdown()
        if not inCombat and not wasInCombat then return end
        wasInCombat = inCombat and true or false
        for frame in pairs(missingFrames or {}) do
            if UnitOf(frame) and frame.ThreatIndicator and frame:IsVisible() then UpdateAggro(frame) end
        end
    end)
end

-- Missing class buffs --------------------------------------------------------------------------
-- One list per class: if the member has ANY of them (all ranks, group version), nothing is missing.
-- Only if you know the spell. Auras may be secret in combat: keep the last state, recheck out of combat.
local CLASS_BUFFS = {
    MAGE = { 1459, 23028 },                          -- Arcane Intellect, Arcane Brilliance
    PRIEST = { 1243, 21562 },                        -- Power Word: Fortitude, Prayer of Fortitude
    DRUID = { 1126, 21849 },                         -- Mark of the Wild, Gift of the Wild
    PALADIN = { 19740, 19742, 20217, 1038, 19977, 20911, -- any blessing (incl. greater)
        25782, 25894, 25898, 25895, 25890, 25899 },
}
missingFrames = {}
local buffNames, buffIcon

local function PrepareBuffs()
    local _, class = UnitClass("player")
    local list = CLASS_BUFFS[class]
    buffNames, buffIcon = nil, nil
    if not (list and C_SpellBook.IsSpellKnownOrInSpellBook(list[1])) then return end
    buffNames = {}
    for _, id in ipairs(list) do
        local name = C_Spell.GetSpellName(id)
        if name then buffNames[#buffNames + 1] = name end
    end
    buffIcon = C_Spell.GetSpellTexture(list[1])
end

function UpdateMissingBuff(self, _, unit)
    if self.muiDemo then return end
    local own = UnitOf(self)
    if unit and unit ~= own then return end
    local icon = self.MissingBuff
    if self.muiMissingOff then return icon:Hide() end
    if InCombatLockdown() then return end -- auras may be secret: keep the last state
    if not (buffNames and own and UnitExists(own)) or UnitIsDeadOrGhost(own) or not UnitIsConnected(own) then
        return icon:Hide()
    end
    for _, name in ipairs(buffNames) do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, own, name, "HELPFUL")
        if not ok or (issecretvalue and issecretvalue(aura)) then return end
        if aura then return icon:Hide() end
    end
    icon:SetTexture(buffIcon)
    icon:Show()
end

local function RefreshMissingBuffs()
    PrepareBuffs()
    for frame in pairs(missingFrames) do UpdateMissingBuff(frame) end
end
ns:On("PLAYER_LOGIN", "GroupFrames.lua:371", RefreshMissingBuffs)
ns:On("SPELLS_CHANGED", "GroupFrames.lua:372", RefreshMissingBuffs)
ns:On("GROUP_ROSTER_UPDATE", "GroupFrames.lua:373", RefreshMissingBuffs)
ns:On("PLAYER_REGEN_ENABLED", "GroupFrames.lua:374", RefreshMissingBuffs)

-- Group frame layout (settings per group size, ns.db.groupLayout) ------------------------------
-- 9 spots; C belongs to the name. Parts take a spot (missing buff, debuffs, HoTs, marker); overlays
-- (crown, role) sit below the parts and take none. Frames are built once (Style); Layout() anchors
-- the parts from the settings and runs again on every change and when the group size changes.
local SPOT_GEO = { -- anchor point, growth (1 right, -1 left, 0 centred), row
    TL = { "TOPLEFT", 1, "top" }, T = { "TOP", 0, "top" }, TR = { "TOPRIGHT", -1, "top" },
    L = { "LEFT", 1, "mid" }, R = { "RIGHT", -1, "mid" },
    BL = { "BOTTOMLEFT", 1, "bottom" }, B = { "BOTTOM", 0, "bottom" }, BR = { "BOTTOMRIGHT", -1, "bottom" },
}
local ROWS = { top = { "TL", "T", "TR" }, mid = { "L", "C", "R" }, bottom = { "BL", "B", "BR" } }
local PART_ORDER = { "missing", "debuffs", "hots", "marker", "tankcd" }
local PART_NAMES = { missing = "Missing buff", debuffs = "Debuffs", hots = "HoTs", marker = "Marker", tankcd = "Tank cooldowns" }
local SPOT_NAMES = { TL = "Top left", T = "Top", TR = "Top right", L = "Left", R = "Right",
    BL = "Bottom left", B = "Bottom", BR = "Bottom right" }
local layoutFrames = {} -- every group frame, for a relayout

-- Settings key of a frame: party up to 5 / up to 20 on the group header, raid, raid40
local function SizeKey(frame)
    local header = frame:GetParent()
    local kind = header and header.muiKind or "group"
    if kind == "raid40" then return "40" end
    if kind == "raid" then return "25" end
    local count = header and header.muiTestCount or GetNumGroupMembers()
    return count > 5 and "10" or "5"
end

-- Read view of a group size's settings: stored value, else the default (ns.GroupSetting)
local function LayoutSettings(key)
    return setmetatable({}, { __index = function(_, field) return ns.GroupSetting(key, field) end })
end

-- Width for each used spot of a row: parts get what they ask for as long as the row has room;
-- a free middle is shared by the corners (borrowed, not taken). demand: spot -> wanted width.
local function RowWidths(row, demand, inner, gap)
    local a, m, b = row[1], row[2], row[3]
    local dA, dM, dB = demand[a], demand[m], demand[b]
    local out = {}
    if dM then
        local mid = math.min(dM, inner / 3)
        out[m] = mid
        local side = (inner - mid) / 2 - gap
        if dA then out[a] = math.min(dA, side) end
        if dB then out[b] = math.min(dB, side) end
    elseif dA and dB then
        if dA + dB + gap <= inner then
            out[a], out[b] = dA, dB
        else
            local half = (inner - gap) / 2
            out[a] = math.min(dA, math.max(half, inner - gap - dB))
            out[b] = math.min(dB, inner - gap - out[a])
        end
    else
        if dA then out[a] = math.min(dA, inner) end
        if dB then out[b] = math.min(dB, inner) end
    end
    return out
end

-- Anchor one region at a spot; for centred spots the region's centre sits on the spot
local function PlaceAt(region, frame, spot, inset, bottomY, x)
    local geo = SPOT_GEO[spot]
    local point, row = geo[1], geo[3]
    local dx = (geo[2] == 1 and inset) or (geo[2] == -1 and -inset) or 0
    local dy = (row == "top" and -inset) or (row == "bottom" and bottomY) or 0
    region:ClearAllPoints()
    region:SetPoint(point, frame, point, dx + (x or 0), dy)
end

-- Look from the settings of this frame's group size: name, health text, HoTs, debuffs, boss debuff.
-- Aura buttons are locked while auras are secret: runs out of combat (RelayoutGroupFrames).
local HEALTH_TAGS = { missing = "[mui:deficit]", percent = "[mui:gpercent]", current = "[mui:gcurrent]", currentmax = "[mui:gcurmax]" }
local function Resize(container, key, size, slot)
    container.size = size
    local ok, count = pcall(slot and function() return 1 end or container.GetAuraGroupFrameCount, container, key)
    for i = 1, ok and count or 0 do
        local found, button
        if slot then found, button = pcall(container.GetAuraSlotFrame, container, key)
        else found, button = pcall(container.GetAuraGroupFrame, container, key, i) end
        if found and button then button:SetSize(size, size) end
    end
end
local function ApplyLook(self, set)
    local narrow = self.muiNarrow
    -- name: format, size, colour
    local format = set.nameFormat or "first"
    self.muiNameFormat = format
    self.muiName:SetShown(format ~= "off")
    ns.SetFont(self.muiName, ns.GroupTextSize and ns.GroupTextSize(set.nameSize) or 12, "OUTLINE")
    self.muiNameClass = set.nameColor == "class"
    -- health text: mode, size, one line (replaces the name when hurt) or two lines
    local deficit = self.muiDeficit
    if deficit then
        local mode = HEALTH_TAGS[set.healthText or "missing"] and (set.healthText or "missing") or "off"
        local size = ns.GroupTextSize and ns.GroupTextSize(set.healthSize) or 12
        ns.SetFont(deficit, size, "OUTLINE")
        ns.SetFont(deficit.minus, size, "OUTLINE")
        if self.muiHealthMode ~= mode then
            self.muiHealthMode = mode
            if not self.muiDemo then
                self:Untag(deficit)
                if mode ~= "off" then self:Tag(deficit, HEALTH_TAGS[mode]) end
                if deficit.UpdateTag then deficit:UpdateTag() end
            end
        end
        deficit:SetShown(mode ~= "off")
        deficit.minus:SetShown(mode == "missing")
        self.muiReplaces = set.healthReplaces ~= false or format == "off"
        local name = self.muiName
        name:ClearAllPoints()
        deficit:ClearAllPoints()
        local shift = mode == "missing" and ns.Snap(2) or 0
        if self.muiReplaces then
            name:SetPoint("CENTER", 0, 2)
            deficit:SetPoint("CENTER", name, "CENTER", shift, 0)
        else
            name:SetPoint("BOTTOM", self, "CENTER", 0, 1)
            deficit:SetPoint("TOP", self, "CENTER", shift, -1)
        end
        UpdateNameOrDeficit(self)
    end
    -- HoTs: size, on/off and colour per spell
    if self.muiHots then
        local size = ns.GroupIconSize and ns.GroupIconSize(set.hotSize, narrow) or HOT_SIZE
        self.muiHotSize = size
        local class = self.muiHotClass
        local colourMode = set.hotStyle == "colour"
        self.muiHotColourMode = colourMode
        self.muiHotOff = {}
        for _, e in ipairs(self.muiHotEntries) do
            if not ns.GroupHotOn(class, e.index, set) then self.muiHotOff[e.index] = true end
            if e.colour then
                local c = ns.GroupHotColour and ns.GroupHotColour(class, e.index, set) or { 1, 1, 1 }
                e.colour:SetColorTexture(c[1], c[2], c[3], 1)
                e.colour:SetShown(colourMode)
                e.rgb = c
            end
            Resize(self.muiHots, e.key, size, true)
        end
    end
    -- debuffs: what, which types, long ones, count, size
    local debuffs, key = self.muiDebuffs, self.muiDebuffKey
    if debuffs then
        local types = set.debuffTypes or {}
        local filter, filters = "HARMFUL|RAID", {}
        if set.debuffShow == "all" then
            filter = "HARMFUL"
            local exclude
            for t in pairs(DISPEL_TYPES) do
                if not types[t] then exclude = exclude or {}; exclude[t] = true end
            end
            filters.excludeDispelTypes = exclude
        else
            local include = {}
            for t in pairs(DISPEL_TYPES) do if types[t] then include[t] = true end end
            filters.includeDispelTypes = include
        end
        if set.bossShow ~= false then filters.isBossOrRoleAura = false end
        if set.debuffHideLong then filters.maxDuration = 300 end
        pcall(debuffs.SetAuraGroupFilterString, debuffs, key, filter)
        pcall(debuffs.SetAuraGroupCandidateFilters, debuffs, key, filters)
        -- outside the healer layout debuffs kept 16 px on raid frames too
        local size = ns.GroupIconSize and ns.GroupIconSize(set.debuffSize, narrow and ns.LayoutFlag("healerGroups")) or DEBUFF_SIZE
        self.muiDebuffSize = size
        Resize(debuffs, key, size)
        self.muiDebuffCount = math.max(1, math.min(tonumber(set.debuffCount) or DEBUFF_MAX, DEBUFF_MAX))
    end
    -- symbols: crown, missing buff, raid mark
    local crown = set.crown ~= false and 1 or 0
    if self.LeaderIndicator then self.LeaderIndicator:SetAlpha(crown) end
    if self.AssistantIndicator then self.AssistantIndicator:SetAlpha(crown) end
    self.muiMissingOff = set.missingBuff == false
    if self.MissingBuff then UpdateMissingBuff(self) end
    if self.RaidTargetIndicator then self.RaidTargetIndicator:SetAlpha(set.raidMarkShow == false and 0 or 1) end
    -- borders: target (on/off, width, colour), aggro (mode, width, warning), mouse over
    local target = self.TargetIndicator
    if target and target.thick then
        local c = set.targetColor or ns.UI.ACCENT
        local on = set.targetBorder ~= false
        for _, list in ipairs({ target.thin, target.thick }) do
            local use = on and (list == (set.targetThick == false and target.thin or target.thick))
            for _, edge in ipairs(list) do
                edge:SetVertexColor(c[1], c[2], c[3], 1)
                edge:SetShown(use)
            end
        end
    end
    self.muiAggroMode, self.muiAggroThick, self.muiAggroWarn = set.aggro or "notTanks", set.aggroThick ~= false, set.aggroWarn ~= false
    if self.muiHover then self.muiHover:SetAlpha(set.hoverLighter == false and 0 or 1) end
    -- mana bar
    self.muiManaMode = set.mana or "healers"
    if self.Power then PowerVisibility(self.Power) end
    -- tank cooldowns: on/off, who counts as tank, size, which spells
    self.muiTankShow, self.muiTankIs = set.tankShow ~= false, set.tankIs or "auto"
    if self.muiTankCDs then
        local size = ns.GroupIconSize and ns.GroupIconSize(set.tankSize, narrow) or ICON_SIZE
        self.muiTankSize = size
        Resize(self.muiTankCDs, self.muiTankKey, size)
        pcall(self.muiTankCDs.SetAuraGroupCandidateFilters, self.muiTankCDs, self.muiTankKey,
            { includeSpellIDs = ns.GroupTankSpellSet(set) })
        UpdateTank(self)
    end
    -- boss debuff: shown or not, centre or with the debuffs
    if self.muiBoss then
        local on = set.bossShow ~= false
        pcall(self.muiBoss.SetAuraGroupEnabled, self.muiBoss, self.muiBossKey, on)
        self.muiBossWith = on and set.bossPlace == "debuffs"
        Resize(self.muiBoss, self.muiBossKey, self.muiBossWith and self.muiDebuffSize or self.muiBossSize)
    end
end

local function Layout(self)
    if not self.muiParts then return end
    local P = self.muiParts
    local set = LayoutSettings(SizeKey(self))
    ApplyLook(self, set)
    local spots = set.spots or {}
    local px = ns.PixelSize()
    local inset, bottomY = P.inset, P.bottomY
    local inner = self.muiFrameWidth - 2 * inset
    local gap = 2 * px
    -- what each part wants (width) and where it sits
    local demand, partAt = {}, {}
    for _, part in ipairs(PART_ORDER) do
        local spot = spots[part]
        local info = P[part]
        local want = info and info.width()
        if spot and want and SPOT_GEO[spot] then
            partAt[part] = spot
            demand[spot] = want
        elseif info and info.hide then
            info.hide()
        end
    end
    local widths = {}
    for _, row in pairs(ROWS) do
        for spot, w in pairs(RowWidths(row, demand, inner, gap)) do widths[spot] = w end
    end
    for part, spot in pairs(partAt) do
        P[part].place(spot, widths[spot] or demand[spot], inset, bottomY)
    end
    -- overlays (below the parts) and the raid mark
    local overlays = set.overlays or {}
    local crownSpot = SPOT_GEO[overlays.crown or ""] and overlays.crown or "TL"
    for _, icon in ipairs({ self.LeaderIndicator, self.AssistantIndicator }) do
        if icon then PlaceAt(icon, self, crownSpot, ns.Snap(2), bottomY) end
    end
    if self.GroupRoleIndicator then
        local roleSpot = SPOT_GEO[overlays.role or ""] and overlays.role or "TR"
        PlaceAt(self.GroupRoleIndicator, self, roleSpot, 3, bottomY)
    end
    local mark = self.RaidTargetIndicator
    if mark then
        mark:ClearAllPoints()
        if set.raidMark == "centre" then mark:SetPoint("CENTER", self, "CENTER", 0, 0)
        else mark:SetPoint("CENTER", self, "TOP", 0, 0) end
    end
end

-- Out of combat only (aura buttons are locked while auras are secret); in combat it waits
local relayoutQueued
function ns.RelayoutGroupFrames()
    if InCombatLockdown() then
        if not relayoutQueued then
            relayoutQueued = true
            ns.AfterCombat(function() relayoutQueued = nil; ns.RelayoutGroupFrames() end)
        end
        return
    end
    for frame in pairs(layoutFrames) do
        local ok, err = pcall(Layout, frame)
        if not ok then geterrorhandler()(err) end
    end
end
-- party 5 <-> 10 changes the settings key
ns:On("GROUP_ROSTER_UPDATE", "GroupFrames.lua:Relayout", function() ns.RelayoutGroupFrames() end)

-- Move a part to a spot; a part already there takes the old spot (chat line once)
function ns.SetGroupPartSpot(key, part, spot)
    local set = ns.GroupLayoutSet(key)
    set.spots = set.spots or {}
    if not SPOT_GEO[spot] then return end
    local old = set.spots[part]
    if old == spot then return end
    for other, at in pairs(set.spots) do
        if other ~= part and at == spot then
            set.spots[other] = old
            ns.Print(ns.L["%s moved to %s."], ns.L[PART_NAMES[other] or other], ns.L[SPOT_NAMES[old] or "?"])
        end
    end
    set.spots[part] = spot
    ns.ApplyGroupSettings()
end
-- Crown and role (overlays) share spots: no swap
function ns.SetGroupOverlaySpot(key, overlay, spot)
    if not SPOT_GEO[spot] then return end
    local set = ns.GroupLayoutSet(key)
    set.overlays = set.overlays or {}
    set.overlays[overlay] = spot
    ns.ApplyGroupSettings()
end
-- Settings changed: every group frame and the running demo follow (out of combat)
function ns.ApplyGroupSettings()
    ns.RelayoutGroupFrames()
    if ns.RefreshGroupDemo then ns.RefreshGroupDemo() end
end
-- For the settings preview (Config/SettingsPreview.lua): same spots and widths as in play
ns.GroupSpots = { geo = SPOT_GEO, rows = ROWS, order = PART_ORDER, names = PART_NAMES, spotNames = SPOT_NAMES,
    RowWidths = function(...) return RowWidths(...) end }

local function Style(self, unit)
    ns.SnapBarsOnUnitChange(self)
    local px = ns.PixelSize()
    -- RegisterForClicks is blocked in combat - if a header creates a new button in combat (someone
    -- joins), defer it until after combat (left click only until then)
    if InCombatLockdown() then
        ns.AfterCombat(function() self:RegisterForClicks("AnyUp") end)
    else
        self:RegisterForClicks("AnyUp")
    end
    -- Header buttons carry their unit as an attribute (Blizzard's UnitFrame_OnEnter expects
    -- self.unit and errors otherwise) - so show the tooltip ourselves at the default anchor
    ns.SetScript(self, "OnEnter", "OnEnter GroupFrames.lua:697", function(frame)
        local target = UnitOf(frame)
        if not (target and UnitExists(target)) then return end
        GameTooltip_SetDefaultAnchor(GameTooltip, frame)
        GameTooltip:SetUnit(target)
    end)
    ns.SetScript(self, "OnLeave", "OnLeave GroupFrames.lua:703", function() GameTooltip:Hide() end)
    local bg = self:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.AddThinShell(self)

    -- Size of the own header (group or raid), see Spawn
    local header = self:GetParent()
    local width, height = header and header.muiWidth, header and header.muiHeight
    if not width then width, height = Size(header and header.muiKind or "group") end
    local health = ns.CreateBar(self, height)
    health:SetAllPoints()
    health.isHealth = true
    health.colorDisconnected = true
    health.colorClass = ns.STYLE.classHealth
    health.colorHealth = true
    self.Health = health
    ns.ShadeBar(health, false)

    -- Shield (light blue, from the bar end over health); heal prediction only in the healer layout
    local healPrediction = ns.LayoutFlag("healPrediction")
    ns.AddHealPrediction(health, false, not healPrediction, healPrediction)

    local power = ns.CreateBar(self, ns.Snap(POWER_HEIGHT))
    power:SetPoint("BOTTOMLEFT", px, px)
    power:SetPoint("BOTTOMRIGHT", -px, px)
    power:SetFrameLevel(health:GetFrameLevel() + 2)
    power.colorPower = true
    power.PostUpdate = PowerVisibility
    self.Power = power
    ns.ShadeBar(power, false)

    local overlay = CreateFrame("Frame", nil, self)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(health:GetFrameLevel() + 5)

    -- Target: bright 2 px inner border (accent); mouseover: slight highlight
    local target = CreateFrame("Frame", nil, overlay)
    target:SetAllPoints()
    target.thick = ns.AddBorder(target, true, 2)
    target.thin = ns.AddBorder(target, true, 1)
    target:Hide()
    self.TargetIndicator = target
    self.muiHover = ns.AddHoverHighlight(self, overlay, 0.08)

    -- Aggro: red border when a mob attacks this member, orange just before. Not on tanks.
    local aggro = CreateFrame("Frame", nil, overlay)
    aggro:SetAllPoints()
    aggro:SetFrameLevel(target:GetFrameLevel() + 1)
    aggro.edges = ns.AddBorder(aggro, true, 2)
    aggro.thin = ns.AddBorder(aggro, true, 1)
    aggro:Hide()
    aggro.Override = UpdateAggro
    self.ThreatIndicator = aggro

    -- Missing class buff (Arcane Intellect, Fortitude, ...): small icon top left next to the crown
    -- (own holder above the overlay: crown and role sit below the parts)
    local partsLayer = CreateFrame("Frame", nil, self)
    partsLayer:SetAllPoints()
    partsLayer:SetFrameLevel(overlay:GetFrameLevel() + 1)
    local missing = partsLayer:CreateTexture(nil, "OVERLAY")
    missing:SetSize(ICON_SIZE + 2, ICON_SIZE + 2)
    missing:SetPoint("TOPLEFT", LEADER_SIZE + 4, -3)
    missing:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    missing:Hide()
    self.MissingBuff = missing
    self:RegisterEvent("UNIT_AURA", UpdateMissingBuff)
    -- a tank stance or form changes the tank state (outside combat; in combat it stays)
    self:RegisterEvent("UNIT_AURA", function(frame, _, who)
        if who == UnitOf(frame) and not InCombatLockdown() then UpdateTank(frame) end
    end)
    missingFrames[self] = true

    local name = ns.CreateText(overlay, 12, "CENTER", "OUTLINE")
    self.muiName = name
    name:SetPoint("CENTER", 0, 2)
    name:SetWidth(width - ns.Snap(8))
    name:SetWordWrap(false)
    self:Tag(name, "[mui:gname]") -- name format per group size (ApplyLook)

    -- Status icons centered below the name (visible ones close ranks)
    local STYLE = ns.STYLE
    local statusAnchor = CreateFrame("Frame", nil, overlay)
    statusAnchor:SetSize(1, STATUS_ICON)
    statusAnchor:SetPoint("TOP", name, "BOTTOM", 0, -1)
    local row = ns.CreateStatusRow(statusAnchor, STATUS_ICON, 3)
    local function Status(icon, color) return row.Add(ns.CreateStatusIcon(overlay, icon, STATUS_ICON, color)) end
    self.DeadIcon = Status("Dead", STYLE.deadColor)
    self.GhostIcon = Status("Ghost", STYLE.ghostColor)
    self.OfflineIcon = Status("Offline", STYLE.offlineColor)
    self.AfkIcon = Status("Afk", STYLE.afkColor)
    self.ResurrectIndicator = Status("Resurrect", STYLE.resurrectColor)
    local summon = Status("Summon", STYLE.summonColors[1])
    summon.PostUpdate = ns.UpdateSummonIcon
    self.SummonIndicator = summon
    self.PhaseIndicator = Status("Phase", STYLE.phaseColor)
    local ready = Status("ReadyPending", STYLE.readyColors.waiting)
    ready.PostUpdate = UpdateReadyIcon
    ready.PostUpdateFadeOut = function(icon) icon.muiLast = nil end
    self.ReadyCheckIndicator = ready
    health.PostUpdate = UpdateStatusIcons
    self:RegisterEvent("UNIT_FLAGS", UpdateFlags)
    self:RegisterEvent("PLAYER_FLAGS_CHANGED", UpdateFlags)

    local role = overlay:CreateTexture(nil, "OVERLAY") ---@type table
    role:SetSize(ICON_SIZE, ICON_SIZE)
    role:SetPoint("TOPRIGHT", -3, -3)
    role:SetVertexColor(unpack(ns.UI.TEXT))
    role.Override = UpdateRole
    self.GroupRoleIndicator = role

    -- Leader (crown) or assistant (crown outline) top left - never both
    local leader = ns.CreateStatusIcon(overlay, "Leader", LEADER_SIZE, STYLE.leaderColor)
    leader:SetPoint("TOPLEFT", 2, -2)
    leader.PostUpdate = UpdateLeaderIcon
    self.LeaderIndicator = leader
    local assistant = ns.CreateStatusIcon(overlay, "Assistant", LEADER_SIZE, STYLE.assistantColor)
    assistant:SetPoint("TOPLEFT", 2, -2)
    self.AssistantIndicator = assistant

    local marker = overlay:CreateTexture(nil, "OVERLAY")
    marker:SetSize(16, 16)
    marker:SetPoint("CENTER", self, "TOP", 0, 0)
    self.RaidTargetIndicator = marker

    -- Debuffs (a part with a spot): what you can remove or all, by type, count, size and border from
    -- the settings of this group size (ApplyLook). Boss/role debuffs large in the centre or with
    -- the debuffs; private auras (drawn by Blizzard) bottom right or top.
    local set = LayoutSettings(SizeKey(self))
    local bottom = ns.Snap(POWER_HEIGHT) + 3
    local bossSize = math.min(BOSS_SIZE, ns.Snap(math.floor(height * 0.5)))
    if ns.LayoutFlag("healerGroups") then bossSize = math.min(HEALER_BOSS_SIZE, ns.Snap(math.floor(height * 0.4))) end
    self.muiBossSize = bossSize
    local bossWidth = BOSS_MAX * (bossSize + 2)
    local healer = ns.LayoutFlag("healerGroups")
    local narrow = width < 80 -- raid frames
    self.muiNarrow = narrow
    local sideMax = DEBUFF_MAX

    local debuffs = self:CreateAuras({ initialAnchor = "BOTTOMLEFT", growthX = "RIGHT", growthY = "UP" })
    debuffs:SetPoint("BOTTOMLEFT", 3, bottom) -- replaced by Layout()
    local debuffSize = ns.GroupIconSize and ns.GroupIconSize(set.debuffSize, narrow and healer) or DEBUFF_SIZE
    self.muiDebuffSize = debuffSize -- for the preview
    debuffs:SetSize(sideMax * (debuffSize + 2), debuffSize)
    debuffs.size = debuffSize
    debuffs.elementSpacing = 2 * px
    debuffs.showCount = true
    debuffs.disableMouse = true
    debuffs.PostCreateButton = ns.StyleAuraButton
    -- border thickness and colour apply to new buttons only (reload)
    local debuffKey = debuffs:AddGroup("HARMFUL|RAID", { maxFrameCount = sideMax,
        dispelBand = set.debuffColour ~= false and "harmful" or nil, edge = set.debuffThick and 2 or 1,
        candidateFilters = { isBossOrRoleAura = false, includeDispelTypes = DISPEL_TYPES } })
    debuffs:SetFrameLevel(overlay:GetFrameLevel() + 1) -- above crown and role
    self.muiDebuffs, self.muiDebuffKey = debuffs, debuffKey

    -- Boss/role debuffs, one level above the name (may cover it), border in dispel colour
    local boss = self:CreateAuras({ initialAnchor = "BOTTOMLEFT", growthX = "RIGHT", growthY = "UP" })
    boss:SetPoint("CENTER", self, "CENTER", 0, 0)
    boss:SetFrameLevel(overlay:GetFrameLevel() + 3)
    boss:SetSize(bossWidth, bossSize)
    boss.size = bossSize
    boss.elementSpacing = 2 * px
    boss.showCount = true
    boss.showDuration = true
    boss.durationFormatter = ns.DurationFormatter
    boss.disableMouse = true
    boss.PostCreateButton = ns.StyleAuraButton
    local bossKey = boss:AddGroup("HARMFUL", { maxFrameCount = BOSS_MAX, dispelBand = "harmful",
        candidateFilters = { isBossOrRoleAura = true } })
    self.muiBoss, self.muiBossKey = boss, bossKey

    -- Parts placed by Layout() (spots from the settings)
    local P = { inset = healer and px or 3, bottomY = healer and (px + ns.Snap(POWER_HEIGHT) + px) or bottom }
    self.muiParts, self.muiFrameWidth = P, width
    P.missing = {
        width = function() return not self.muiMissingOff and ICON_SIZE + 2 or nil end,
        place = function(spot, _, inset, bottomY) PlaceAt(missing, self, spot, inset, bottomY) end,
    }

    -- Tank cooldowns (a part): your chosen defensives on tanks (Shield Wall, Barkskin ...)
    local tankcd = self:CreateAuras({ initialAnchor = "TOPLEFT", growthX = "RIGHT", growthY = "DOWN" })
    tankcd:SetFrameLevel(overlay:GetFrameLevel() + 1)
    local tankSize = ns.GroupIconSize and ns.GroupIconSize(set.tankSize, narrow) or ICON_SIZE
    tankcd:SetSize(tankSize, tankSize)
    tankcd.size = tankSize
    tankcd.showDuration = true
    tankcd.durationFormatter = ns.DurationFormatter
    tankcd.disableMouse = true
    tankcd.PostCreateButton = ns.StyleAuraButton
    local tankKey = tankcd:AddGroup("HELPFUL", { maxFrameCount = 1, candidateFilters = { includeSpellIDs = ns.GroupTankSpellSet(set) } })
    tankcd:Hide()
    self.muiTankCDs, self.muiTankKey, self.muiTankSize = tankcd, tankKey, tankSize
    P.tankcd = {
        width = function() return self.muiTankShow and self.muiTankSize or nil end,
        place = function(spot, _, inset, bottomY)
            tankcd:SetSize(self.muiTankSize, self.muiTankSize)
            PlaceAt(tankcd, self, spot, inset, bottomY)
            self.muiTankSpot = { spot, inset, bottomY }
        end,
        hide = function() tankcd:Hide(); self.muiTankSpot = nil end,
    }
    P.debuffs = {
        width = function()
            local n = self.muiDebuffCount or sideMax
            if self.muiBossWith then n = n + 1 end
            return n * (self.muiDebuffSize + 2 * px) - 2 * px
        end,
        place = function(spot, w, inset, bottomY)
            local geo = SPOT_GEO[spot]
            local size = self.muiDebuffSize
            local dstep = size + 2 * px
            local fit = math.max(1, math.floor((w + 2 * px) / dstep))
            local lead = self.muiBossWith and 1 or 0 -- the boss debuff takes the first place
            local n = math.max(1, math.min(self.muiDebuffCount or sideMax, fit - lead))
            pcall(debuffs.SetAuraGroupMaxFrameCount, debuffs, debuffKey, n)
            local vert = geo[3] == "bottom" and "BOTTOM" or "TOP"
            local dir = geo[2] == -1 and -1 or 1
            if dir == -1 then
                debuffs:SetFlowLayoutAnchorPoint(vert .. "RIGHT")
                debuffs:SetFlowLayoutGrowthDirection(-1, 1)
            else
                debuffs:SetFlowLayoutAnchorPoint(vert .. "LEFT")
                debuffs:SetFlowLayoutGrowthDirection(1, 1)
            end
            debuffs:SetSize(n * dstep - 2 * px, size)
            local total = (n + lead) * dstep - 2 * px
            -- centred spots: the whole block (boss + debuffs) sits on the centre
            local shift = geo[2] == 0 and (-(total / 2) + (n * dstep - 2 * px) / 2 + lead * dstep) or lead * dstep * dir
            PlaceAt(debuffs, self, spot, inset, bottomY, shift)
            boss:ClearAllPoints()
            if self.muiBossWith then
                local bossShift = geo[2] == 0 and (-(total / 2) + size / 2) or 0
                PlaceAt(boss, self, spot, inset, bottomY, bossShift)
                boss:SetSize(size, size)
            else
                boss:SetPoint("CENTER", self, "CENTER", 0, 0)
                boss:SetSize(bossWidth, self.muiBossSize)
            end
            -- for the preview: the first icon's corner
            local dx = (geo[2] == 1 and inset) or (geo[2] == -1 and -inset) or -(total / 2) + size / 2
            local dy = (geo[3] == "top" and -inset) or (geo[3] == "bottom" and bottomY) or 0
            self.muiDebuffSpot = { geo[1], dx + (geo[2] == 0 and lead * dstep or lead * dstep * dir), dy }
        end,
    }

    -- Big and external defensives left of the role icon - Retail only: Forever does not know the
    -- BIG_DEFENSIVE/EXTERNAL_DEFENSIVE filters and returns arbitrary buffs (duplicated)
    local defensives
    if not ns.IS_FOREVER then
        defensives = self:CreateAuras({ initialAnchor = "TOPRIGHT", growthX = "LEFT", growthY = "DOWN" })
        defensives:SetPoint("TOPRIGHT", role, "TOPLEFT", -2, 0)
        defensives:SetSize(2 * (ICON_SIZE + 2), ICON_SIZE)
        defensives.size = ICON_SIZE
        defensives.elementSpacing = 2 * px
        defensives.disableMouse = true
        defensives.PostCreateButton = ns.StyleAuraButton
        defensives:AddGroup("HELPFUL|BIG_DEFENSIVE", { maxFrameCount = 1 })
        defensives:AddGroup("HELPFUL|EXTERNAL_DEFENSIVE", { maxFrameCount = 1 })
    end

    -- Private auras (drawn by Blizzard) bottom right; with HoTs of your class at the top
    local _, myClass = UnitClass("player")
    local spells = HEALER_SPELLS[myClass]
    local private = CreateFrame("Frame", nil, overlay)
    private:SetPoint("BOTTOMRIGHT", -3, bottom)
    private:SetSize(2 * (DEBUFF_SIZE + 2), DEBUFF_SIZE)
    private.size = DEBUFF_SIZE
    private.spacing = 2
    private.num = 2
    private.growthX = "LEFT"
    private.initialAnchor = "BOTTOMRIGHT"
    private.disableCooldownText = true
    if healer or spells then
        private:ClearAllPoints()
        private:SetPoint("TOP", 0, -3)
        private.initialAnchor, private.growthX = "TOPLEFT", "RIGHT"
    end
    self.PrivateAuras = private
    self.muiAuraFrames = { debuffs, boss, defensives, tankcd } -- for the preview (sample group); defensives is nil on Forever

    if spells then
        -- Your HoTs, marker and own debuff (see HEALER_SPELLS) as parts: icons or coloured squares,
        -- each spell on/off and in its colour (ApplyLook). Group members' helpful auras may be
        -- matched by spell ID, even in combat.
        local hots = self:CreateAuras({ initialAnchor = "BOTTOMLEFT", growthX = "RIGHT", growthY = "UP" })
        local hotBottom = px + ns.Snap(POWER_HEIGHT) + px -- 1 px above the mana bar
        local size = ns.GroupIconSize and ns.GroupIconSize(set.hotSize, narrow) or (narrow and HOT_SIZE_RAID or HOT_SIZE)
        self.muiHotSize = size
        hots:SetPoint("BOTTOMRIGHT", -px, hotBottom)
        hots:SetSize(size, size)
        hots:SetFrameLevel(overlay:GetFrameLevel() + 1)
        hots.size = size
        hots.showDuration = true
        hots.durationFormatter = ns.DurationFormatter
        hots.disableMouse = true
        hots.PostCreateButton = ns.StyleAuraButton
        -- Slots for live frames and the preview. Blizzard's flow layout only places aura groups,
        -- never slots: a slot button has no anchor and stays invisible until Layout() pins it.
        local entries = {}
        local function Add(filter, ids, kind, index, icon, under)
            local options = { desaturate = under or nil }
            if ids then
                local idSet = {}
                for _, id in ipairs(ids) do idSet[id] = true end
                options.candidateFilters = { includeSpellIDs = idSet }
            end
            local key = hots:AddSlot(filter, options)
            local e = { key = key, kind = kind, index = index, icon = icon, desat = under }
            -- Slot buttons deny tainted access while auras are secret (frame built mid-fight)
            pcall(function()
                local button = hots:GetAuraSlotFrame(key)
                button:SetFrameLevel(hots:GetFrameLevel() + (under and 1 or 2))
                if not under then -- colour mode: a square in the spell's colour over the icon
                    local colour = button:CreateTexture(nil, "ARTWORK", nil, 7)
                    colour:SetAllPoints(button.Icon or button)
                    colour:Hide()
                    e.colour = colour
                end
                e.button = button
            end)
            entries[#entries + 1] = e
        end
        local hotCount = 0
        for i, ids in ipairs(spells.hots) do
            if i > 3 then break end
            hotCount = i
            Add("HELPFUL|PLAYER", ids, "hot", i, ids[1])
            if spells.ownDebuff == i then Add("HARMFUL|PLAYER", nil, "hot", i, spells.ownDebuffIcon, true) end
        end
        if spells.marker then
            Add("HELPFUL|PLAYER", spells.marker, "marker", "marker", spells.marker[1])
            if spells.ownDebuff == "marker" then Add("HARMFUL|PLAYER", nil, "marker", "marker", spells.ownDebuffIcon, true) end
        end
        self.muiHots, self.muiHotEntries, self.muiHotCount, self.muiHotClass = hots, entries, hotCount, myClass
        local function Pin(e, point, x, y)
            e.spot = { point, self, point, x, y }
            pcall(function()
                local button = hots:GetAuraSlotFrame(e.key)
                button:ClearAllPoints()
                button:SetPoint(point, self, point, x, y)
            end)
        end
        local function Offsets(spot, inset, bottomY)
            local geo = SPOT_GEO[spot]
            local dx = (geo[2] == 1 and inset) or (geo[2] == -1 and -inset) or 0
            local dy = (geo[3] == "top" and -inset) or (geo[3] == "bottom" and bottomY) or 0
            return geo, dx, dy
        end
        -- HoTs switched on (in order): each gets the next place, nothing slides while in play
        local function Shown()
            local list = {}
            for i = 1, hotCount do if not (self.muiHotOff and self.muiHotOff[i]) then list[#list + 1] = i end end
            return list
        end
        P.hots = {
            width = function()
                local n = #Shown()
                if n == 0 then return nil end
                return n * (self.muiHotSize + 2 * px) - 2 * px
            end,
            place = function(spot, w, inset, bottomY)
                local geo, dx, dy = Offsets(spot, inset, bottomY)
                local step = self.muiHotSize + 2 * px
                local list = Shown()
                local n = math.max(1, math.min(#list, math.floor((w + 2 * px) / step)))
                local rank = {}
                for k, i in ipairs(list) do if k <= n then rank[i] = k end end
                for _, e in ipairs(entries) do
                    if e.kind == "hot" then
                        local k = rank[e.index]
                        e.hidden = not k
                        pcall(hots.SetAuraSlotEnabled, hots, e.key, k ~= nil)
                        if k then
                            k = k - 1
                            local x = (geo[2] == 1 and k * step) or (geo[2] == -1 and -k * step) or (k - (n - 1) / 2) * step
                            Pin(e, geo[1], dx + x, dy)
                        end
                    end
                end
            end,
            hide = function()
                for _, e in ipairs(entries) do
                    if e.kind == "hot" then e.hidden = true; pcall(hots.SetAuraSlotEnabled, hots, e.key, false) end
                end
            end,
        }
        if spells.marker then
            P.marker = {
                width = function() return not (self.muiHotOff and self.muiHotOff.marker) and self.muiHotSize or nil end,
                place = function(spot, _, inset, bottomY)
                    local geo, dx, dy = Offsets(spot, inset, bottomY)
                    for _, e in ipairs(entries) do
                        if e.kind == "marker" then
                            e.hidden = false
                            pcall(hots.SetAuraSlotEnabled, hots, e.key, true)
                            Pin(e, geo[1], dx, dy)
                        end
                    end
                end,
                hide = function()
                    for _, e in ipairs(entries) do
                        if e.kind == "marker" then e.hidden = true; pcall(hots.SetAuraSlotEnabled, hots, e.key, false) end
                    end
                end,
            }
        end
        self.muiAuraFrames[#self.muiAuraFrames + 1] = hots
        self.muiHealerSpots = entries -- for the preview
    end

    -- Health text (missing, percent, current ...): replaces the name when hurt, or a second line
    -- below it (ApplyLook). The minus is a separate text (never concatenate a secret number).
    local deficit = ns.CreateText(overlay, 12, "CENTER", "OUTLINE")
    deficit:SetPoint("CENTER", name, "CENTER", ns.Snap(2), 0)
    deficit:SetTextColor(1, 1, 1, 0)
    local minus = ns.CreateText(overlay, 12, "RIGHT", "OUTLINE")
    minus:SetPoint("RIGHT", deficit, "LEFT", ns.Snap(2), 0) -- compensate the minus glyph padding
    minus:SetText("-")
    minus:SetTextColor(1, 1, 1, 0)
    deficit.minus = minus
    self.muiDeficit = deficit

    -- Healer: if you can dispel a debuff, the whole frame gets a 2 px border in the dispel color.
    -- Trick: an aura button the size of the frame with a hidden icon - Blizzard colors its border
    -- itself (works with secret values in combat). HARMFUL|RAID = only what YOU can remove.
    if healer then
        local dispel = self:CreateAuras({ initialAnchor = "TOPLEFT", growthX = "RIGHT", growthY = "DOWN" })
        dispel:SetPoint("TOPLEFT")
        dispel:SetSize(width, height)
        dispel:SetFrameLevel(overlay:GetFrameLevel() + 2)
        dispel.width, dispel.height = width, height
        dispel.disableMouse = true
        dispel.disableCooldown = true
        dispel.PostCreateButton = function(element, button, options)
            ns.StyleAuraButton(element, button, setmetatable({ plainBorder = true }, { __index = options }))
            button.Icon:SetAlpha(0)
        end
        -- A slot pinned to the frame (a group drifted off the frame); only typed debuffs, so a
        -- debuff you can't remove (Weakened Soul) never lights the frame
        local key = dispel:AddSlot("HARMFUL|RAID", { dispelBand = "harmful",
            candidateFilters = { includeDispelTypes = DISPEL_TYPES } })
        pcall(function()
            local button = dispel:GetAuraSlotFrame(key)
            button:ClearAllPoints()
            button:SetAllPoints(self)
        end)
        self.muiAuraFrames[#self.muiAuraFrames + 1] = dispel
        self.muiDispelFrame = dispel
    end

    self.Range = { insideAlpha = 1, outsideAlpha = 0.4 }

    -- Place the parts from the settings (a frame built mid-fight gets its final spots afterwards)
    layoutFrames[self] = true
    local ok, err = pcall(Layout, self)
    if not ok then geterrorhandler()(err) end
    if InCombatLockdown() then ns.RelayoutGroupFrames() end
end

-- Hide Blizzard's raid frames (oUF handles party frames itself)
local function HideBlizzardRaid()
    local container = _G["CompactRaidFrameContainer"]
    if container then
        container:UnregisterAllEvents()
        container:Hide()
        container:SetParent(hidden)
    end
end

-- Missing health (healer): empty at full health, dead or offline; pass values through (secrets)
oUF.Tags.Methods["mui:deficit"] = [[function(u)
    local dead, online = UnitIsDeadOrGhost(u), UnitIsConnected(u)
    if (not issecretvalue(dead) and dead) or (not issecretvalue(online) and not online) then return end
    return C_StringUtil.TruncateWhenZero(UnitHealthMissing(u))
end]]
oUF.Tags.Events["mui:deficit"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION"
-- Health text modes of the group frames (secret values only go through string.format/AbbreviateNumbers)
oUF.Tags.Methods["mui:gpercent"] = [[function(u)
    local dead, online = UnitIsDeadOrGhost(u), UnitIsConnected(u)
    if (not issecretvalue(dead) and dead) or (not issecretvalue(online) and not online) then return end
    return string.format("%d %%", UnitHealthPercent(u, true, CurveConstants.ScaleTo100))
end]]
oUF.Tags.Events["mui:gpercent"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION"
oUF.Tags.Methods["mui:gcurrent"] = [[function(u)
    local dead, online = UnitIsDeadOrGhost(u), UnitIsConnected(u)
    if (not issecretvalue(dead) and dead) or (not issecretvalue(online) and not online) then return end
    return AbbreviateNumbers(UnitHealth(u))
end]]
oUF.Tags.Events["mui:gcurrent"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION"
oUF.Tags.Methods["mui:gcurmax"] = [[function(u)
    local dead, online = UnitIsDeadOrGhost(u), UnitIsConnected(u)
    if (not issecretvalue(dead) and dead) or (not issecretvalue(online) and not online) then return end
    return string.format("%s / %s", AbbreviateNumbers(UnitHealth(u)), AbbreviateNumbers(UnitHealthMax(u)))
end]]
oUF.Tags.Events["mui:gcurmax"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION"
-- Name in the group frame's own format (settings per group size)
local function FirstChar(text) return text:match("^[%z\1-\127\194-\244][\128-\191]*") or text:sub(1, 1) end
function ns.FormatGroupName(unit, frame)
    local first, last = UnitName(unit)
    if first == nil or issecretvalue(first) then return first end
    if last == nil or issecretvalue(last) or last == "" then return first end
    local mode = frame and frame.muiNameFormat or "first"
    if mode == "first" then return first end
    if mode == "last" then return last end
    if mode == "initials" then return first .. " " .. FirstChar(last) .. "." end
    if mode == "initialLast" then return FirstChar(first) .. ". " .. last end
    return first .. " " .. last
end
oUF.Tags.Vars.muiGroupName = ns.FormatGroupName
oUF.Tags.Methods["mui:gname"] = [[function(u, r) return _VARS.muiGroupName(r or u, _FRAME) end]]
oUF.Tags.Events["mui:gname"] = "UNIT_NAME_UPDATE"

oUF:RegisterStyle("MeredanGroup", Style)

-- Raid width: leave room on the right for the boss timers (left of the player frame), otherwise
-- the frames get narrower. columns = groups side by side.
local function FitWidth(width, columns)
    local edge = ns.LeftOfPlayerEdge()
    if not edge then return width end
    -- Reserve boss timer space only if they exist (Forever: no boss data from Blizzard)
    local reserve = (ns.IS_FOREVER or not ns.ModuleOn("bossMods")) and 0 or ns.Snap(BOSS_BAR_RESERVE)
    local available = edge - ns.Screen:GetLeft() - reserve - ns.Snap(ns.SCREEN_MARGIN) - (columns - 1) * FrameGap()
    return math.max(math.min(width, ns.Snap(math.floor(available / columns))), ns.Snap(40))
end

-- Spawns a group or raid header plus an anchor frame (size of a full 5-man column).
-- growLeft: first group at the anchor, more columns to the left (group next to the player frame);
-- otherwise to the right, fitted to the free width (raid).
-- rows: healer layout - members side by side, one row per group (fixed w, h)
local function SpawnGroup(factory, kind, name, visibility, columns, growLeft, rows, ...)
    local w, h = Size(kind)
    if rows then w, h = rows.w, rows.h end
    if columns > 1 and not growLeft and not rows then w = FitWidth(w, columns) end
    local gap = FrameGap()
    local layout = rows
        and { "point", "LEFT", "xOffset", gap, "columnAnchorPoint", "TOP", "columnSpacing", gap }
        or { "point", "TOP", "yOffset", -gap, "columnAnchorPoint", growLeft and "RIGHT" or "LEFT", "columnSpacing", gap }
    local header = factory:SpawnHeader(name, nil,
        "showPlayer", true, "showSolo", false,
        "groupBy", "GROUP", "groupingOrder", "1,2,3,4,5,6,7,8",
        "maxColumns", columns, "unitsPerColumn", rows and rows.per or 5,
        layout[1], layout[2], layout[3], layout[4], layout[5], layout[6], layout[7], layout[8],
        "oUF-initialConfigFunction", ([[ self:SetWidth(%f) self:SetHeight(%f) ]]):format(w, h), ...)
    -- Create every button now, out of combat: otherwise the header builds them when the first member
    -- joins - in combat that leaves them unstyled/invisible until a reload. A negative startingIndex
    -- makes the header lay out placeholder slots; then back to normal and hidden until visibility shows it.
    if not InCombatLockdown() then
        local slots = columns * (rows and rows.per or 5)
        header:SetAttribute("startingIndex", -(slots - 1))
        header:Show()
        header:SetAttribute("startingIndex", 1)
        header:Hide()
    end
    -- Before visibility: the buttons are only created once the header is shown
    header.muiKind, header.muiWidth, header.muiHeight = kind, w, h
    header.muiVisibility = visibility
    header:SetVisibility(visibility)
    local anchor = CreateFrame("Frame", name .. "Anchor", UIParent)
    if rows then
        anchor:SetSize(rows.per * w + (rows.per - 1) * gap, columns * h + (columns - 1) * gap)
    else
        anchor:SetSize(w, 5 * h + 4 * gap)
    end
    local corner = growLeft and "TOPRIGHT" or "TOPLEFT"
    header:SetPoint(corner, anchor, corner)
    return header, anchor, w
end

oUF:Factory(function(self)
    if not Enabled() then return end
    self:SetActiveStyle("MeredanGroup")

    -- Group: right-aligned with the boss timers left of the player frame (ns.LeftOfPlayerEdge), top
    -- above screen center. Also shows raids up to 15 (3 columns, growing left); from the 16th player
    -- the state driver switches ([@raid16,exists]), even in combat.
    -- Healer layout: fixed when built, so a layout change needs a reload.
    local healer = ns.LayoutFlag("healerGroups")
    local rows, raidRows, raid40Rows
    if healer then
        -- Healer: group between player and target above the cast bar, always in the same box
        -- (4 x 61 high): up to 20: rows of 5 (~107 x 61); 21-25: 5 rows of 5, flatter (~107 x 48);
        -- 26-40: 4 rows of 10 (~51 x 61)
        local H = ns.HEALER
        local width, gap = ns.Snap(H.groupWidth), FrameGap()
        local boxHeight = H.rows * ns.Snap(H.frameH) + (H.rows - 1) * gap
        rows = { per = 5, w = ns.Snap((width - 4 * gap) / 5), h = ns.Snap(H.frameH) }
        raidRows = { per = 5, w = rows.w, h = ns.Snap((boxHeight - 4 * gap) / 5) }
        raid40Rows = { per = 10, w = ns.Snap((width - 9 * gap) / 10), h = ns.Snap(H.frameH) }
    end
    -- Setting "show group frames when solo"
    local solo = ns.db.groupSolo == true
    local groupRest = solo and "show" or "[group] show; hide"
    local group, groupAnchor, groupWidth = SpawnGroup(self, "group", "MeredanUIGroup",
        (healer and "custom [@raid21,exists] hide; " or "custom [@raid16,exists] hide; ") .. groupRest,
        healer and 4 or 3, not healer, rows, "showParty", true, "showRaid", true, "showSolo", solo)
    group.muiSolo = solo
    -- Healer: group top = shared top edge with player/target (Core/Layouts.lua)
    local function PlaceHealer(anchor)
        local _, cy = UIParent:GetCenter()
        ns.PlaceFromCenter(anchor, "TOPLEFT", -anchor:GetWidth() / 2, ns.HealerGeometry().groupTop - cy)
    end
    ns.OnLayout(function()
        local cx = UIParent:GetCenter()
        if healer then return PlaceHealer(groupAnchor) end
        local edge = ns.LeftOfPlayerEdge()
        -- (ns.Snap never rounds below 1 px - so round first, then negate)
        local x = edge and (edge - groupWidth - cx) or -ns.Snap(ns.HalfWidth() / 2)
        ns.PlaceFromCenter(groupAnchor, "TOPLEFT", x, ns.Snap(300))
    end)
    ns.layoutFrames.groupframes = groupAnchor

    -- Raid from 16 players: bottom left above the chat, groups as columns to the right. Up to 25 the
    -- normal raid, from 26 the raid40 header with smaller frames - the state driver switches
    -- ([@raid16,exists], [@raid26,exists]), even in combat.
    local raid, raidAnchor = SpawnGroup(self, "raid", "MeredanUIRaid",
        healer and "custom [@raid26,exists] hide; [@raid21,exists] show; hide" or "custom [@raid26,exists] hide; [@raid16,exists] show; hide",
        5, false, raidRows, "showParty", false, "showRaid", true)
    local raid40, raid40Anchor = SpawnGroup(self, "raid40", "MeredanUIRaid40",
        "custom [@raid26,exists] show; hide", healer and 4 or 8, false, raid40Rows, "showParty", false, "showRaid", true)
    -- Same spot as the raid but bottom-aligned (same gap to the chat; raid40 is shorter). The header
    -- grows top-down: top = bottom + block height.
    if healer then
        ns.OnLayout(function() PlaceHealer(raid40Anchor) end) -- healer: own spot, same box
    else
        raid40:ClearAllPoints()
        raid40:SetPoint("TOPLEFT", raidAnchor, "BOTTOMLEFT", 0, raid40Anchor:GetHeight())
        raid40Anchor:Hide()
    end
    ns.OnLayout(function()
        if healer then return PlaceHealer(raidAnchor) end -- healer: 21-40 in the group's spot
        raidAnchor:ClearAllPoints()
        if ChatFrame1 then
            raidAnchor:SetPoint("BOTTOMLEFT", ChatFrame1, "TOPLEFT", ns.ThinShellReach(), ns.Snap(RAID_CHAT_GAP))
        else
            raidAnchor:SetPoint("BOTTOMLEFT", ns.Screen, "BOTTOMLEFT", ns.Snap(ns.SCREEN_MARGIN), ns.Snap(300))
        end
    end)
    ns.layoutFrames.raidframes = raidAnchor

    self:SetActiveStyle("Meredan")
    ns.groupHeaders = { group = group, raid = raid, raid40 = raid40 }
    HideBlizzardRaid()
end)

-- Demos (Settings > Group Frames), one at a time: the header shows the size even when solo and
-- fills gaps with you as placeholder (real members stay). /mui t includes the group. Out of combat
-- only (protected frames); entering combat ends the demo.
-- group10 = 10-man (Barrow Deeps, Warsong Gulch) - runs on the group frames
local TEST_COUNT = { group = 5, group10 = 10, group15 = 15, group20 = 20, raid = 25, raid40 = 40 }
-- Which header shows the size? Healer: group up to 20, above that the raid (rows of 10)
local function TestHeader(kind)
    local healer = ns.LayoutFlag("healerGroups")
    if kind == "group" or kind == "group10" or kind == "group15" then return "group" end
    if kind == "group20" then return healer and "group" or "raid" end
    if kind == "raid40" then return "raid40" end
    if kind == "raid" then return "raid" end
end

local function Buttons(header)
    local list = {}
    for _, child in ipairs({ header:GetChildren() }) do
        if child:IsObjectType("Button") then list[#list + 1] = child end
    end
    return list
end

-- Sample group for the preview: tank, healer, three DPS in class colors; states change every 4 s
-- (3 phases) to show aggro, debuffs, missing buff, shield, death, offline, ready check and target.
-- Only placeholder frames (unit = player) are filled; their oUF elements are disabled meanwhile.
local DEMO_PHASES = 3
local DEMO_SECONDS = 4
local DEMO_ELEMENTS = { "Health", "Power", "GroupRoleIndicator", "ThreatIndicator", "LeaderIndicator",
    "AssistantIndicator", "ReadyCheckIndicator", "Range", "TargetIndicator", "ResurrectIndicator",
    "SummonIndicator", "PhaseIndicator", "PrivateAuras", "RaidTargetIndicator" }
local MAGIC, CURSE, POISON = 136071, 136139, 136007   -- sample icons (as in the unit frame test)
local BOSS_ICON = 136113
local DEMO_GROUP = {
    { name = "Brakk", class = "WARRIOR", role = "TANK", hp = { 92, 70, 85 }, absorb = { 0, 25, 10 },
        target = { false, false, true }, hots = { { 12, 9, 25, marker = 24 }, { 8, 5, 21, under = 11 }, { 4, marker = 6 } } },
    { name = "Lunara", class = "PRIEST", role = "HEALER", hp = { 100, 64, 100 }, mana = { 80, 55, 30 },
        aggro = { "red", "orange", nil } },
    { name = "Felyra", class = "MAGE", role = "DAMAGER", hp = { 100, 90, 100 }, mana = { 70, 35, 12 }, missing = { false, true, false },
        debuff = { { MAGIC, "Magic" }, nil, { CURSE, "Curse" } }, hots = { nil, { 14, under = 40 }, { 10 } } },
    { name = "Kesh", class = "ROGUE", role = "DAMAGER", hp = { 75, 28, 60 }, boss = { { BOSS_ICON, "Magic" }, nil, { BOSS_ICON, "Disease" } },
        hots = { { nil, 6 }, { 15, 12, 28, marker = 18 }, { under = 3 } },
        debuff = { nil, { POISON, "Poison" }, nil } },
    { name = "Thalor", class = "HUNTER", role = "DAMAGER", hp = { 100, 0, 100 }, mana = { 90, 0, 60 }, leader = true, dead = { false, true, false },
        offline = { false, false, true }, ready = { "waiting", nil, "ready" } },
}
local demoPhase, demoTicker = 1, nil

local function DemoAura(button, container, size, thick)
    local aura = CreateFrame("Button", nil, button.muiDemoLayer)
    aura:EnableMouse(false)
    aura:SetSize(size, size)
    aura.Icon = aura:CreateTexture(nil, "BORDER")
    aura.Icon:SetAllPoints()
    aura.Time = aura:CreateFontString(nil, "OVERLAY")
    aura.Count = aura:CreateFontString(nil, "OVERLAY")
    ns.StyleAuraButton(container, aura, thick and { dispelBand = "preview" } or {})
    return aura
end

local function SetAura(aura, data, colors)
    if not data then return aura:Hide() end
    local icon, dispel = data, nil
    if type(data) == "table" then icon, dispel = data[1], data[2] end
    aura.Icon:SetTexture(icon)
    local color = dispel and colors and colors.dispel and colors.dispel[dispel]
    for _, edge in ipairs(aura.FrameBorder) do
        if color then edge:SetVertexColor(color:GetRGB()) else edge:SetVertexColor(unpack(ns.BORDER_COLOR)) end
    end
    aura:Show()
end

local function ApplyDemo(button, data, phase)
    if not button.muiDemo then
        button.muiDemo = true
        for _, element in ipairs(DEMO_ELEMENTS) do
            if button[element] then button:DisableElement(element) end
        end
        if button.muiName then button:Untag(button.muiName) end
        if button.muiDeficit then button:Untag(button.muiDeficit) end
        for _, frame in ipairs(button.muiAuraFrames or {}) do frame:Hide() end
        if not button.muiDemoLayer then
            local layer = CreateFrame("Frame", nil, button)
            layer:SetAllPoints()
            layer:SetFrameLevel(button:GetFrameLevel() + 8)
            button.muiDemoLayer = layer
            local frames = button.muiAuraFrames or {}
            button.muiDemoDebuff = DemoAura(button, frames[1], button.muiDebuffSize or DEBUFF_SIZE)
            button.muiDemoBoss = DemoAura(button, frames[2], button.muiBossSize or BOSS_SIZE, true)
            button.muiDemoBoss:SetPoint("CENTER", button, "CENTER", 0, 0)
            -- Healer: dispel-colored border around the whole frame
            local dispelBorder = CreateFrame("Frame", nil, layer)
            dispelBorder:SetAllPoints(button)
            dispelBorder.edges = ns.AddBorder(dispelBorder, true, 2)
            dispelBorder:Hide()
            button.muiDemoDispel = dispelBorder
            -- Healer: HoTs, marker and own debuff at the same spots as in play
            button.muiDemoHots = {}
            for i, info in ipairs(button.muiHealerSpots or {}) do
                local hot = DemoAura(button, frames[1], button.muiHotSize or HOT_SIZE)
                hot:SetFrameLevel(layer:GetFrameLevel() + (info.desat and 1 or 2))
                hot.Icon:SetTexture(C_Spell.GetSpellTexture(info.icon))
                hot.Icon:SetDesaturated(info.desat or false)
                hot.colour = hot:CreateTexture(nil, "ARTWORK", nil, 7)
                hot.colour:SetAllPoints(hot.Icon)
                hot.info = info
                button.muiDemoHots[i] = hot
            end
        end
        button.muiDemoLayer:Show()
    end
    local class = RAID_CLASS_COLORS[data.class]
    if button.muiName then button.muiName:SetText(data.name) end
    if button.muiDeficit then
        local hp = data.hp[phase] or 100
        local dead = data.dead and data.dead[phase]
        local missing = hp < 100 and not dead
        local mode = button.muiHealthMode or "missing"
        local text = ""
        if missing then
            local max, cur = 5200, hp * 52
            if mode == "missing" then text = tostring(max - cur)
            elseif mode == "percent" then text = hp .. " %"
            elseif mode == "current" then text = AbbreviateNumbers(cur)
            elseif mode == "currentmax" then text = AbbreviateNumbers(cur) .. " / " .. AbbreviateNumbers(max) end
        end
        button.muiDeficit:SetText(text)
        local a = missing and 1 or 0
        button.muiDeficit:SetTextColor(1, 1, 1, a)
        button.muiDeficit.minus:SetTextColor(1, 1, 1, a)
        local r, g, b = 1, 1, 1
        if button.muiNameClass and class then r, g, b = class.r, class.g, class.b end
        button.muiName:SetTextColor(r, g, b, button.muiReplaces and (1 - a) or 1)
    end
    -- Health in class color (or theme color), shield
    local health = button.Health
    local hp = data.hp[phase] or 100
    health:Show() -- oUF hides the bar when the element is disabled
    health:SetMinMaxValues(0, 100)
    health:SetValue(hp)
    if ns.STYLE.classHealth and class then
        health:SetStatusBarColor(class.r, class.g, class.b)
    else
        health:SetStatusBarColor(unpack(ns.HEALTH_COLOR))
    end
    ns.ColorBarBackground(health)
    if health.DamageAbsorb then
        local absorb = data.absorb and data.absorb[phase] or 0
        health.DamageAbsorb:SetMinMaxValues(0, 100)
        health.DamageAbsorb:SetValue(absorb)
        health.DamageAbsorb:SetShown(absorb > 0)
    end
    -- Mana bar as set (healers, all mana users, off)
    local mana = data.mana and data.mana[phase]
    button.muiDemoRole = data.role
    local manaMode = button.muiManaMode or "healers"
    if manaMode == "off" or (manaMode == "healers" and data.role ~= "HEALER") then mana = nil end
    if button.Power then
        button.Power:SetShown(mana ~= nil)
        if mana then
            local color = button.colors and button.colors.power and button.colors.power.MANA
            button.Power:SetMinMaxValues(0, 100)
            button.Power:SetValue(mana)
            if color then button.Power:SetStatusBarColor(color:GetRGB()) end
        end
    end
    -- Role, leader, target, aggro
    SetRoleIcon(button.GroupRoleIndicator, data.role)
    if button.LeaderIndicator then
        UpdateLeaderIcon(button.LeaderIndicator, true)
        button.LeaderIndicator:SetShown(data.leader == true)
    end
    if button.AssistantIndicator then button.AssistantIndicator:Hide() end
    if button.TargetIndicator then button.TargetIndicator:SetShown(data.target and data.target[phase] or false) end
    local aggro = data.aggro and data.aggro[phase]
    local threat = button.ThreatIndicator
    if threat then
        local color = aggro == "red" and AGGRO_COLOR or aggro == "orange" and button.muiAggroWarn ~= false and WARN_COLOR
        local mode = button.muiAggroMode or "notTanks"
        if mode == "off" or (mode == "notTanks" and data.role == "TANK") then color = nil end
        if color then
            local edges = button.muiAggroThick == false and threat.thin or threat.edges
            for _, list in ipairs({ threat.thin, threat.edges }) do
                for _, edge in ipairs(list) do
                    if list == edges then edge:SetVertexColor(color[1], color[2], color[3], 1); edge:Show() else edge:Hide() end
                end
            end
        end
        threat:SetShown(color and true or false)
    end
    -- Tank cooldown (example: Shield Wall) on tanks, at the part's spot
    if not button.muiDemoTank and button.muiTankCDs then
        button.muiDemoTank = DemoAura(button, button.muiTankCDs, button.muiTankSize or ICON_SIZE)
        button.muiDemoTank.Icon:SetTexture(C_Spell.GetSpellTexture(871) or 132362)
    end
    if button.muiDemoTank then
        local tank = button.muiDemoTank
        -- at the button, not at the aura container: Blizzard forbids anchoring to that
        local placed = button.muiTankSpot
        tank:SetSize(button.muiTankSize or ICON_SIZE, button.muiTankSize or ICON_SIZE)
        if placed then PlaceAt(tank, button, placed[1], placed[2], placed[3]) end
        tank.Time:SetText(tostring(12 - phase * 3))
        tank:SetShown(placed ~= nil and button.muiTankShow and data.role == "TANK" or false)
    end
    -- Missing buff (example: Arcane Intellect)
    local missing = data.missing and data.missing[phase] and not button.muiMissingOff
    if missing then button.MissingBuff:SetTexture(C_Spell.GetSpellTexture(1459) or 135932) end
    button.MissingBuff:SetShown(missing or false)
    -- Status below the name
    if button.DeadIcon then button.DeadIcon:SetShown(data.dead and data.dead[phase] or false) end
    if button.GhostIcon then button.GhostIcon:Hide() end
    if button.OfflineIcon then button.OfflineIcon:SetShown(data.offline and data.offline[phase] or false) end
    if button.AfkIcon then button.AfkIcon:Hide() end
    for _, key in ipairs({ "ResurrectIndicator", "SummonIndicator", "PhaseIndicator" }) do
        if button[key] then button[key]:Hide() end
    end
    local ready = data.ready and data.ready[phase]
    if button.ReadyCheckIndicator then
        if ready then UpdateReadyIcon(button.ReadyCheckIndicator, ready) end
        button.ReadyCheckIndicator:SetShown(ready ~= nil)
    end
    button:SetAlpha((data.offline and data.offline[phase]) and 0.4 or 1)
    -- Debuffs: dispellable (dispel-colored border) bottom left, boss debuff large in the center
    SetAura(button.muiDemoDebuff, data.debuff and data.debuff[phase], button.colors)
    local debuff = data.debuff and data.debuff[phase]
    local dispelColor = button.muiDispelFrame and type(debuff) == "table" and button.colors.dispel and button.colors.dispel[debuff[2]]
    if dispelColor then
        for _, edge in ipairs(button.muiDemoDispel.edges) do edge:SetVertexColor(dispelColor:GetRGB()) end
    end
    button.muiDemoDispel:SetShown(dispelColor and true or false)
    SetAura(button.muiDemoBoss, data.boss and data.boss[phase], button.colors)
    -- data.hots[phase] = { spot 1, spot 2, spot 3, marker = s, under = s }; spots as Layout() set them
    local hots = data.hots and data.hots[phase] or {}
    for _, hot in ipairs(button.muiDemoHots or {}) do
        local info = hot.info
        local key = (info.desat and "under") or (info.kind == "marker" and "marker") or info.index
        local left = not info.hidden and hots[key] or nil
        local spot = info.spot
        if spot then
            hot:ClearAllPoints()
            hot:SetPoint(spot[1], spot[2], spot[3], spot[4], spot[5])
        end
        hot.Time:SetText(left and tostring(left) or "")
        hot:SetShown(left ~= nil)
        hot:SetSize(button.muiHotSize or HOT_SIZE, button.muiHotSize or HOT_SIZE)
        local rgb = button.muiHotColourMode and info.rgb -- colour mode: the spell's colour square
        if rgb then hot.colour:SetColorTexture(rgb[1], rgb[2], rgb[3], 1) end
        hot.colour:SetShown(rgb and true or false)
    end
    local dspot = button.muiDebuffSpot
    if dspot and button.muiDemoDebuff then
        button.muiDemoDebuff:ClearAllPoints()
        button.muiDemoDebuff:SetPoint(dspot[1], button, dspot[1], dspot[2], dspot[3])
    end
end

local function RestoreDemo(button)
    if not button.muiDemo then return end
    button.muiDemo = nil
    if button.muiDemoLayer then button.muiDemoLayer:Hide() end
    for _, frame in ipairs(button.muiAuraFrames or {}) do frame:Show() end
    for _, element in ipairs(DEMO_ELEMENTS) do
        if button[element] then button:EnableElement(element) end
    end
    if button.muiName then button:Tag(button.muiName, "[mui:gname]") end
    if button.muiDeficit then
        local tag = HEALTH_TAGS[button.muiHealthMode or "missing"]
        if tag then button:Tag(button.muiDeficit, tag) end
    end
    if button.ThreatIndicator then button.ThreatIndicator:Hide() end
    button.MissingBuff:Hide()
    button:SetAlpha(1)
    if not button.muiTestFill and button.UpdateAllElements then button:UpdateAllElements("MeredanGroupTestEnd") end
end

local function DemoButtons(header)
    local list = {}
    local solo = not IsInGroup()
    for _, button in ipairs(Buttons(header)) do
        if button.muiTestFill or (solo and button:IsShown() and button:GetAttribute("unit")) then
            list[#list + 1] = button
        end
    end
    return list
end

local function UpdateDemo(header)
    for i, button in ipairs(DemoButtons(header)) do
        ApplyDemo(button, DEMO_GROUP[(i - 1) % #DEMO_GROUP + 1], demoPhase)
    end
end

local function StartHeader(header, kind)
    header:SetVisibility("custom show")
    header:SetAttribute("showSolo", true)
    header:SetAttribute("showParty", true)
    local fill = math.max(TEST_COUNT[kind] - math.max(GetNumGroupMembers(), 1), 0)
    header:SetAttribute("startingIndex", 1 - fill)
    ns.After("Timer GroupFrames.lua:1644", 0, function()
        if testing ~= kind then return end
        for _, button in ipairs(Buttons(header)) do
            if not button:GetAttribute("unit") then -- placeholders only, real members stay
                UnregisterUnitWatch(button)
                button:SetAttribute("unit", "player")
                button.muiTestFill = true
                RegisterUnitWatch(button, true)
                button:Show()
                if button.UpdateAllElements then button:UpdateAllElements("MeredanGroupTest") end
            end
        end
        -- Sample group with changing states
        demoPhase = 1
        UpdateDemo(header)
        if demoTicker then demoTicker:Cancel() end
        demoTicker = ns.NewTicker("Timer GroupFrames.lua:1660", DEMO_SECONDS, function()
            if testing ~= kind then return end
            demoPhase = demoPhase % DEMO_PHASES + 1
            UpdateDemo(header)
        end)
    end)
end

local function StopHeader(header)
    if demoTicker then demoTicker:Cancel(); demoTicker = nil end
    for _, button in ipairs(Buttons(header)) do
        RestoreDemo(button) -- also the own frame (when solo)
        if button.muiTestFill then
            button.muiTestFill = nil
            UnregisterUnitWatch(button)
            button:SetAttribute("unit", nil)
            RegisterUnitWatch(button)
        end
    end
    header:SetAttribute("startingIndex", 1)
    header:SetAttribute("showSolo", header.muiSolo or false)
    header:SetAttribute("showParty", header.muiKind == "group")
    header:SetVisibility(header.muiVisibility)
end

-- Role icon settings or icon style changed: redraw the role icons (and the preview group).
function ns.RefreshRoleIcons()
    local headers = ns.groupHeaders
    if not headers then return end
    for _, header in pairs(headers) do
        for _, button in ipairs(Buttons(header)) do
            if button.GroupRoleIndicator and button:IsVisible() then UpdateRole(button) end
        end
    end
    if testing and TestHeader(testing) and headers[TestHeader(testing)] then UpdateDemo(headers[TestHeader(testing)]) end
end

-- Group settings changed: redraw the running demo
function ns.RefreshGroupDemo()
    local headers = ns.groupHeaders
    if testing and headers and TestHeader(testing) and headers[TestHeader(testing)] then UpdateDemo(headers[TestHeader(testing)]) end
end

function ns.GroupDemoStop()
    local headers = ns.groupHeaders
    if not headers or not testing or InCombatLockdown() then return end
    local header = headers[TestHeader(testing)]
    testing = false
    if header then StopHeader(header) end
end

-- kind: "group", "raid" or "raid40"
function ns.GroupDemo(kind)
    local headers = ns.groupHeaders
    if not headers or not TestHeader(kind) or not headers[TestHeader(kind)] then return end
    if InCombatLockdown() then
        ns.Print(ns.L["Not possible in combat."])
        return
    end
    ns.GroupDemoStop()
    testing = kind
    StartHeader(headers[TestHeader(kind)], kind)
end

-- /mui t (unit frame test): the group shows too
function ns.GroupTestStart() if not testing then ns.GroupDemo("group") end end
function ns.GroupTestStop() if testing == "group" then ns.GroupDemoStop() end end

ns:On("PLAYER_REGEN_DISABLED", "GroupFrames.lua:1728", function() ns.GroupDemoStop() end)
