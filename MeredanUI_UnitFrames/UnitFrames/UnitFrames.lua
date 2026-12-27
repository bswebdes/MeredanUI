-- Unit frame layout (oUF style "Meredan"). The target mirrors the player.
--
--                     [buffs, starting inside ...]
--   o                                       NAME    <- name large, on the top edge
--   +--------------------------------------------+
--   |                 status                     |  <- cast bar overlays the health bar,
--   | power                               health |     spell icon outside next to it
--   +--------------------------------------------+
--   ============================================      <- resource bar, thin, detached
--                     [debuffs, one row, starting inside ...]
--                                     [pet / target of target]
-- o = raid marker. "Inside" = towards screen center (player: right, target: left).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("UnitFrames") -- module MeredanUI_UnitFrames

local PORTRAIT_ALPHA = 0.35 -- 3D portrait in the health bar: faint, the bar colour and numbers stay readable
local PORTRAIT_TURN = 0.5    -- target portrait turn (radians) so it looks inward like the player's
local PORTRAIT_SHIFT = 0.36  -- target portrait head moved right by this share of the bar width

-- Setting "barPortrait": oUF's Portrait element on or off for player and target
-- Immersion's "Hide interface" only fades UIParent's alpha, but 3D models ignore it and stayed on
-- screen during NPC talks (GitHub #54). Like the minimap: really hidden while Immersion hides the UI.
local portraitsHiddenByImmersion

function ns.ApplyBarPortraits()
    for _, key in ipairs({ "player", "target" }) do
        local frame = ns.frames and ns.frames[key]
        if frame and frame.Portrait then
            local on = ns.UnitSetting("barPortrait", key) and true or false
            if on then
                frame:EnableElement("Portrait")
                frame.Portrait:SetShown(not portraitsHiddenByImmersion)
                frame.Portrait:ForceUpdate()
            else
                frame:DisableElement("Portrait")
                frame.Portrait:Hide()
            end
            if frame.Portrait.muiCover then frame.Portrait.muiCover:SetShown(on) end
        end
    end
end

ns:On("PLAYER_LOGIN", "UnitFrames.lua:44", function()
    local immersion = _G["ImmersionFrame"]
    if not (immersion and immersion.FadeIn and immersion.FadeOut) then return end
    ns.Hook("Hook UnitFrames.lua:47", immersion, "FadeIn", function(self)
        if not self.ignoredFadeFrames or portraitsHiddenByImmersion then return end -- set only on "Hide interface"
        portraitsHiddenByImmersion = true
        ns.ApplyBarPortraits()
    end)
    ns.Hook("Hook UnitFrames.lua:52", immersion, "FadeOut", function()
        if not portraitsHiddenByImmersion then return end
        portraitsHiddenByImmersion = nil
        ns.ApplyBarPortraits()
    end)
end)

-- 3D models ignore their parents' alpha: when UIParent fades (AFK screen, RP mode) the portraits
-- would stay visible on their own (#109). Follow UIParent's alpha by hand.
ns.Hook("Hook UnitFrames.lua:61", UIParent, "SetAlpha", function(_, alpha)
    if issecretvalue(alpha) or type(alpha) ~= "number" then return end
    for _, key in ipairs({ "player", "target" }) do
        local frame = ns.frames and ns.frames[key]
        if frame and frame.Portrait then frame.Portrait:SetAlpha(PORTRAIT_ALPHA * alpha) end
    end
end)
local oUF = ns.oUF

local SIZE = {
    width = 235,       -- "medium" size; ns.db.frameSize scales it (ns.FRAME_SCALES)
    health = 28,       -- "medium" size
    power = 6,
    classPower = 14,   -- class bar centered between the frames: box height incl. item frame (width = main bar)
    classPowerGap = 12, -- class bar <-> top of the frames (action bar below)
    powerGap = 2,      -- health bar <-> resource
    gap = 4,           -- between the bars below the health bar
    nameSize = 18,     -- Cinzel caps above the frame
    valueSize = 12,    -- power text (hidden on player/target), small frames
    healthValueSize = 15,
    platePad = 2,      -- dark band between the health bar and the bronze hairline
    auraSize = 30,     -- target icon size: wider frames show more auras, not bigger ones
    auraOffset = 6,    -- frame <-> aura row
}

-- Small frames (pet, target of target): as wide as the big frame, name and percent in the
-- health bar, pet has a resource bar below.
local SMALL = {
    health = 22,
    power = 4,
}

-- Side frames (focus, boss 1-5): slim like pet/target of target, cast bar overlay with the icon
-- outside right (for interrupts), raid marker on the top edge, one debuff row below (own first).
-- Focus: right of the target, top-aligned. Bosses: column in line with the focus, top-aligned
-- with the quest tracker (there is room below for all five).
local SIDE = {
    width = 200,     -- shrinks if the screen is too narrow (high UI scale)
    health = 26,
    power = 4,
    auraSize = 20,
    auraOffset = 6,  -- frame <-> debuff row
    gap = 10,        -- between boss frames (below the debuff row)
}
local SIDE_BUFFS = 3 -- important enemy buffs on the right of the aura row (the rest are debuffs)

-- Default position: inner edge INNER_X from screen center, top edge TOP_Y below it.
local INNER_X, TOP_Y = 220, ns.FRAME_TOP_Y -- Core/Shared.lua

-- Size steps: player + target together, pet, target of target and focus follow; boss frames have
-- their own step. Anchors stay (inner edge, top edge), frames grow outwards and down.
ns.FRAME_SCALES = { small = 0.88, medium = 1, large = 1.15 }
ns.BOSS_SCALES = { small = 0.85, medium = 1, large = 1.2 }
local function FrameScale() return ns.FRAME_SCALES[ns.db.frameSize] or 1 end
local function BossScale() return ns.BOSS_SCALES[ns.db.bossSize] or 1 end

-- Width of player/target/pet/target of target: from the size step, but capped so the frames do not
-- extend past the screen edge from the default position (16:9, high UI scale).
local function FrameWidth()
    local maxWidth = UIParent:GetWidth() / 2 - INNER_X - ns.SCREEN_MARGIN
    return ns.Snap(math.min(SIZE.width * FrameScale(), maxWidth))
end
ns.FrameWidth = FrameWidth

local BIG_DEBUFF_SIZE = 40 -- own debuffs in the tank layout (otherwise ~30)

-- How many auras fit in a row: as many as keep the icons closest to size (default SIZE.auraSize);
-- they are then adjusted slightly so the row is flush.
local function AuraCount(width, size)
    size = size or SIZE.auraSize
    return math.max(math.floor((width + 4) / (size + 4) + 0.5), 1)
end

-- Icon size at which count icons plus 4 px gaps fill width. Second value: inset that spreads the
-- rounding remainder evenly on both sides (row centered).
local function FitIcons(count, width)
    local px = ns.PixelSize()
    local totalPx = math.floor(width / px + 0.5)
    local sizePx = math.floor((totalPx - (count - 1) * 4) / count)
    local restPx = totalPx - count * sizePx - (count - 1) * 4
    return sizePx * px, math.floor(restPx / 2) * px
end

-- Auras per row and "only your debuffs" per frame (Settings > Buffs & debuffs). No value = the count
-- that fits the frame width at the standard icon size, as before.
local function FrameKey(unit)
    if unit:match("^boss%d") then return "Boss" end
    if unit:match("^arena%d") then return "BG" end -- battleground flag carriers (Blizzard's arena units)
    return ({ player = "Player", target = "Target", targettarget = "ToT", focus = "Focus" })[unit]
end
-- kind = "Buffs" or "Debuffs" (own count each). An older single count (auraCount<Key>) still counts
-- for both rows of player, target and target of target; on the side frames it was the whole row
-- (debuffs + SIDE_BUFFS), so its debuffs are that minus the buffs.
local SIDE_KEYS = { Focus = true, Boss = true, BG = true }
local function CountFor(unit, auto, kind)
    local key = FrameKey(unit)
    if not key then return auto end
    local value = ns.db["auraCount" .. kind .. key]
    if type(value) == "number" and value >= 0 then return math.floor(value) end
    local old = ns.db["auraCount" .. key]
    if type(old) == "number" and old >= 1 then
        if not SIDE_KEYS[key] then return math.floor(old) end
        if kind == "Debuffs" then return math.max(math.floor(old) - SIDE_BUFFS, 1) end
    end
    return auto
end
-- "only your debuffs" is on unless switched off (false); nil = default = on
local function OwnOnly(frameKey) return ns.db["auraOwn" .. frameKey] ~= false end

-- "Only your debuffs": the group of other players' debuffs per frame, switched without reload
local othersGroups = {} -- frameKey -> { { element, groupKey }, ... }
local function TrackOthers(unit, element, groupKey)
    local key = FrameKey(unit)
    if not key then return end
    othersGroups[key] = othersGroups[key] or {}
    table.insert(othersGroups[key], { element, groupKey })
    element:SetAuraGroupEnabled(groupKey, not OwnOnly(key))
end
function ns.ApplyOwnDebuffs()
    for key, list in pairs(othersGroups) do
        for _, entry in ipairs(list) do pcall(entry[1].SetAuraGroupEnabled, entry[1], entry[2], not OwnOnly(key)) end
    end
end

-- Buffs only on enemies (Benny 06.12.2026): the groups are on while the unit can be attacked.
-- Switched on target/focus change and when it turns hostile or friendly; works in combat.
-- Aura row sizes from the counts (build and live changes use the same math)
-- Buffs on friendly targets (Settings > Unit frames > Target): off, short ones or all, FRIEND_PER_ROW
-- per row in 1-4 rows above the name, where enemies show theirs. "Short" leaves out the long class
-- buffs (30-60 min) and keeps HoTs, shields, blessings and procs.
local FRIEND_PER_ROW, FRIEND_SHORT = 8, 300
local function FriendMode()
    local mode = ns.db.friendBuffsTarget
    return (mode == "short" or mode == "all") and mode or "off"
end
local function FriendRows()
    local rows = tonumber(ns.db.friendBuffRowsTarget) or 1
    return math.min(math.max(math.floor(rows), 1), 4)
end

local function ComputeBigAuras(S, unit)
    S.friendBuff, S.friendInset = FitIcons(FRIEND_PER_ROW, S.width)
    S.friendCount = FRIEND_PER_ROW * FriendRows()
    local auto = AuraCount(S.width)
    S.debuffCount = math.max(CountFor(unit, auto, "Debuffs"), 1)
    S.buffCount = math.max(CountFor(unit, auto, "Buffs"), 1)
    -- Tank layout: bigger own debuffs (boss mechanics, stacks); fewer fit in the row
    if unit == "player" and ns.LayoutFlag("bigDebuffs") then
        S.debuffCount = math.max(CountFor(unit, AuraCount(S.width, BIG_DEBUFF_SIZE), "Debuffs"), 1)
    end
    S.auraCount = S.debuffCount
    S.aura, S.debuffInset = FitIcons(S.debuffCount, S.width)
    S.buff, S.buffInset = FitIcons(S.buffCount, S.width)
end
local function ComputeToTAuras(S, unit)
    S.auraCount = math.max(CountFor(unit, AuraCount(S.debuffWidth), "Debuffs"), 1)
    S.aura, S.debuffInset = FitIcons(S.auraCount, S.debuffWidth)
end
-- side frames: one row, debuffs on the left, up to SIDE_BUFFS buffs on the right; the icon size fits both
local function ComputeSideAuras(S, unit)
    local autoTotal = AuraCount(S.width, S.auraSize)
    S.sideBuffs = math.min(math.max(CountFor(unit, SIDE_BUFFS, "Buffs"), 0), SIDE_BUFFS)
    S.sideDebuffs = math.max(CountFor(unit, math.max(autoTotal - SIDE_BUFFS, 1), "Debuffs"), 1)
    S.sideDebuffs = math.max(math.min(S.sideDebuffs, 12 - S.sideBuffs), 1) -- one row of at most 12
    S.auraCount = S.sideDebuffs + S.sideBuffs
    S.aura, S.debuffInset = FitIcons(S.auraCount, S.width)
    -- height of one block in the column: frame + debuff row (boss spacing), shell above and below
    if S.aurasBelow then S.block = S.health + S.px + S.power + S.aurasBelow + S.aura + S.plateOut end
end
-- max frames of a group from the sizes: a number, or a size key ("debuffCount", ...) or a rule
local GROUP_COUNTS = {
    sideFirstBuff = function(S) return S.sideBuffs > 0 and 1 or 0 end,
    sideOtherBuffs = function(S) return math.max(S.sideBuffs - 1, 0) end,
}
local function GroupCount(S, rule)
    if GROUP_COUNTS[rule] then return GROUP_COUNTS[rule](S) end
    return S[rule] or 1
end

-- onSwitch(hostile): optional, for the friendly buffs; self.muiBuffSwitch re-runs it (setting changed)
local function EnemyOnlyBuffs(self, unit, element, groups, onSwitch)
    local shown
    local function Update()
        local hostile = UnitCanAttack("player", unit)
        if issecretvalue and issecretvalue(hostile) then hostile = true end
        hostile = hostile == true
        if hostile == shown then return end
        shown = hostile
        for _, key in ipairs(groups) do element:SetAuraGroupEnabled(key, hostile) end
        if onSwitch then onSwitch(hostile) end
    end
    if onSwitch then self.muiBuffSwitch = function() shown = nil; Update() end end
    Update()
    self:RegisterEvent(unit == "focus" and "PLAYER_FOCUS_CHANGED" or "PLAYER_TARGET_CHANGED", Update, true)
    self:RegisterEvent("UNIT_FACTION", function(_, _, who) if who == unit then Update() end end)
    self:RegisterEvent("UNIT_FLAGS", function(_, _, who) if who == unit then Update() end end)
end

-- Tooltip only for existing units (e.g. no target in test mode - Blizzard's tooltip code errors).
local function UnitFrame_OnEnterHook(self)
    if self.unit and UnitExists(self.unit) then UnitFrame_OnEnter(self) end
end

-- Slight highlight over region while the mouse is over the frame.
local function AddHighlight(self, region) ns.AddHoverHighlight(self, region) end

-- For [mui:name]: name shortened to fit the name field width
local function ShortenName(self, name)
    return ns.ShortenName(name, self.NameText)
end

local function SetupUnitButton(self)
    self.ShortenName = ShortenName
    self:RegisterForClicks("AnyUp")
    ns.SetScript(self, "OnEnter", "OnEnter UnitFrames.lua:275", UnitFrame_OnEnterHook)
    ns.SetScript(self, "OnLeave", "OnLeave UnitFrames.lua:276", UnitFrame_OnLeave)
end

-- Owner of a pet (own pet or a group member's pet), or nil. Pets of players outside the group
-- have no unit token for their owner, they keep the reaction color.
local function PetOwner(unit)
    if unit == "pet" then return "player" end
    if not ns.Plain(UnitPlayerControlled(unit)) or ns.Plain(UnitIsPlayer(unit)) ~= false then return end
    if ns.Plain(UnitIsUnit(unit, "pet")) then return "player" end
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do
        if ns.Plain(UnitIsUnit(unit, prefix .. "pet" .. i)) then return prefix .. i end
    end
end

local function SetupHealthColors(health)
    health.isHealth = true -- dark theme: dark fill, missing health lighter
    health.colorDisconnected = true
    health.colorTapping = true
    health.colorClass = ns.STYLE.classHealth -- "class color" theme
    health.colorReaction = true -- hostile red, neutral yellow, friendly green
    health.colorHealth = true
    -- "class color" theme: pets wear their owner's class color (oUF colors them by reaction,
    -- pets are no players). Set before ShadeBar, which shades the final color.
    -- CreateBar's theme colouring (ns.ColorBarBackground: dark health, empty colour, lost health)
    -- runs after it: replacing it left the "Dark" theme green after the first update
    local themed = health.PostUpdateColor
    health.PostUpdateColor = function(element, unit, ...)
        if ns.STYLE.classHealth and unit then
            local owner = PetOwner(unit)
            local class = owner and ns.Plain(UnitClassBase(owner))
            local color = class and element.__owner.colors.class[class]
            if color then element:SetStatusBarColor(color:GetRGB()) end
        end
        if themed then themed(element, unit, ...) end
    end
end

-- Text with an oUF tag; the tag is kept on the FontString for test mode.
local function TagText(self, text, tag)
    text.tagString = tag
    self:Tag(text, tag)
end

-- Aura row above or below the frame, starting inside (far).
local function CreateAuraRow(self, S, above, size, width, inset, offset)
    local near, far, dir = S.near, S.far, S.dir
    local vertical = above and "BOTTOM" or "TOP"
    local auras = self:CreateAuras({
        initialAnchor = vertical .. far,
        growthX = near,
        growthY = above and "UP" or "DOWN",
        layoutLimit = width + S.px / 2, -- half a pixel slack against rounding errors
    })
    local edge = above and "TOP" or "BOTTOM"
    auras:SetPoint(vertical .. far, self, edge .. far, -inset * dir, above and offset or -offset)
    auras:SetSize(width, size)
    auras.size = size
    auras.elementSpacing = S.auraSpacing
    auras.lineSpacing = S.auraSpacing
    auras.showCount = true
    auras.showDuration = true
    auras.durationFormatter = ns.DurationFormatter
    auras.PostCreateButton = ns.StyleAuraButton
    return auras
end

-- Power:GetDisplayPower for the player: mana when the main resource is shown in the center;
-- otherwise like oUF (encounter alternate power in groups).
local function PlayerDisplayPower(_, unit)
    if ns.UsesCenterPower(unit) then return Enum.PowerType.Mana, 0 end
    local barInfo = GetUnitPowerBarInfo(unit)
    if barInfo and barInfo.showOnRaid and (UnitInParty(unit) or UnitInRaid(unit) ~= nil) then
        return Enum.PowerType.Alternate, barInfo.minPower
    end
end

-- PvP flag: the faction crest as a faint watermark in the player's health bar, cut off by the bar
-- (same art and tint as the battleground score board). Hidden in battlegrounds and arenas.
local PVP_LOGO = { Alliance = 516949, Horde = 516953 } -- Interface\Timer\<faction>-logo
local PVP_RGB = { Alliance = { 0.30, 0.55, 1 }, Horde = { 0.90, 0.22, 0.20 } }
local function AddPvPMark(health, barHeight)
    -- clipping applies to the children of the clipping frame
    local clip = CreateFrame("Frame", nil, health)
    clip:SetAllPoints()
    clip:SetClipsChildren(true)
    clip:SetFrameLevel(health:GetFrameLevel() + 2) -- above fill and bar portrait, below the texts
    local inner = CreateFrame("Frame", nil, clip)
    inner:SetAllPoints()
    local mark = inner:CreateTexture(nil, "ARTWORK")
    local size = ns.Snap(barHeight * 2.15)
    mark:SetSize(size, size)
    mark:SetPoint("CENTER", health, "CENTER", 0, -ns.Snap(barHeight * 0.18))
    mark:SetDesaturated(true)
    clip:Hide()

    local demo = false
    local function Update()
        local flagged = demo or ns.Plain(UnitIsPVP("player"))
        local _, kind = IsInInstance()
        local faction = ns.Plain(UnitFactionGroup("player"))
        local logo = faction and PVP_LOGO[faction]
        if not (flagged and logo) or (not demo and (kind == "pvp" or kind == "arena")) then
            clip:Hide()
            return
        end
        local c = PVP_RGB[faction]
        mark:SetTexture(logo)
        mark:SetVertexColor(c[1] * 0.6 + 0.4, c[2] * 0.6 + 0.4, c[3] * 0.6 + 0.4, 0.3)
        clip:Show()
    end
    ns:On("PLAYER_FLAGS_CHANGED", "UnitFrames.lua:387", function(_, who) if who == "player" then Update() end end)
    ns:On("UNIT_FACTION", "UnitFrames.lua:388", function(_, who) if who == "player" then Update() end end)
    ns:On("PLAYER_ENTERING_WORLD", "UnitFrames.lua:389", Update)
    ns:On("ZONE_CHANGED_NEW_AREA", "UnitFrames.lua:390", Update)
    -- Preview (Core/Preview.lua): crest shows even without the PvP flag
    ns.PvPMarkDemo = {
        Start = function() demo = true; Update() end,
        Stop = function() demo = false; Update() end,
        IsActive = function() return demo end,
    }
    Update()
end

local function Style(self, unit)
    local mirrored = unit == "target" -- target mirrors the player layout
    local near, far = mirrored and "RIGHT" or "LEFT", mirrored and "LEFT" or "RIGHT"
    local dir = mirrored and -1 or 1

    -- Round all sizes to real pixels.
    local px = ns.PixelSize()
    local border = ns.BORDER_PIXELS
    local S = { px = px, near = near, far = far, dir = dir }
    for key, value in pairs(SIZE) do S[key] = ns.Snap(value) end
    -- Class bar is center-anchored: use an even pixel width, otherwise edges land on half pixels
    S.classPowerWidth = ns.MainBarWidth() -- class bar exactly as wide as the main action bar
    S.width, S.health = FrameWidth(), ns.Snap(SIZE.health * FrameScale())
    S.auraSpacing = 4 * px
    ComputeBigAuras(S, unit) -- the pet moves down with bigger debuffs (tank layout)
    S.debuffWidth, S.buffWidth = S.width, S.width
    S.step = S.gap + 2 * border * px -- bar-to-bar distance including borders

    -- The frame is the health bar; everything else hangs above and below it.
    self:SetSize(S.width, S.health)
    SetupUnitButton(self)

    -- Shell around the bar, from the inside out: black line, warm dark band, bronze edge lit from
    -- above, black outline, soft shadow. Depth comes from the stacked lines, not from one border.
    -- one shell around health and resource bar (resource sits right below, 1 px black seam)
    local body = CreateFrame("Frame", nil, self)
    body:SetPoint("TOPLEFT")
    body:SetPoint("BOTTOMRIGHT", 0, -(px + S.power))
    S.plateOut = ns.AddDeepShell(body, S.platePad)

    -- Health
    local health = ns.CreateBar(self, S.health)
    health:SetAllPoints()
    health:SetReverseFill(mirrored)
    SetupHealthColors(health)
    ns.ShadeBar(health, mirrored)
    ns.AddHealPrediction(health, mirrored) -- heals + shield (Core/Style.lua)
    self.Health = health
    if unit == "player" then AddPvPMark(health, S.health) end

    -- Texts above the bar on their own level
    local texts = CreateFrame("Frame", nil, self)
    texts:SetAllPoints()
    texts:SetFrameLevel(health:GetFrameLevel() + 5)
    AddHighlight(self, texts)

    -- Optional 3D portrait inside the health bar (setting "barPortrait", Comfort taste, off by default):
    -- the unit's model zoomed to head and shoulders, faint, between the bar and the texts. oUF's Portrait
    -- element keeps it on the right unit; ns.ApplyBarPortraits switches it on and off.
    if unit == "player" or unit == "target" then
        local portrait = CreateFrame("PlayerModel", nil, self)
        portrait:SetAllPoints(health)
        portrait:SetFrameLevel(health:GetFrameLevel() + 1)
        portrait:SetAlpha(PORTRAIT_ALPHA)
        -- The model only shows over the filled part: a cover in the empty-bar colour lies over the
        -- missing health. It hangs on the fill texture's edge, so the client moves it (works with
        -- secret health values too, no maths in Lua). Incoming heals and shields go above it.
        local cover = CreateFrame("Frame", nil, self)
        cover:SetAllPoints(health)
        cover:SetFrameLevel(health:GetFrameLevel() + 2)
        local mask = cover:CreateTexture(nil, "ARTWORK")
        mask:SetTexture(health.bg:GetTexture())
        local fill = health:GetStatusBarTexture()
        if mirrored then
            mask:SetPoint("TOPLEFT", health, "TOPLEFT")
            mask:SetPoint("BOTTOMRIGHT", fill, "BOTTOMLEFT")
        else
            mask:SetPoint("TOPLEFT", fill, "TOPRIGHT")
            mask:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT")
        end
        local post = health.PostUpdateColor
        health.PostUpdateColor = function(element, ...)
            if post then post(element, ...) end
            mask:SetVertexColor(element.bg:GetVertexColor())
        end
        mask:SetVertexColor(health.bg:GetVertexColor())
        for _, child in ipairs({ health:GetChildren() }) do -- heal prediction bars above the cover
            child:SetFrameLevel(health:GetFrameLevel() + 3)
        end
        portrait.muiCover = cover
        -- target mirrors the player: turned to look left (inward) and the head moved to the right
        -- side. oUF resets the model on every unit change, so this runs after each update.
        if mirrored then
            portrait.PostUpdate = function(element)
                local visible = UnitIsVisible(element.__owner.unit or "target")
                if issecretvalue(visible) or not visible then return end -- question mark model: leave it
                element:SetFacing(-PORTRAIT_TURN)
                element:SetViewTranslation(element:GetWidth() * PORTRAIT_SHIFT, 0)
            end
        end
        self.Portrait = portrait
    end

    -- Cast bar as overlay on the health bar (visible only while casting), spell icon outside
    -- icon outside with a gap for both shells (frame and icon)
    local castbar = ns.CreateCastbar(self, S.health, mirrored, unit == "target", S.step + 2 * S.plateOut)
    castbar:SetAllPoints(self)
    castbar:SetFrameLevel(texts:GetFrameLevel() + 1)
    self.Castbar = castbar

    -- Latency (player only): red zone at the end of the bar - queue the next spell there and no
    -- time is lost. oUF sets position and width (from GetNetStats) per cast.
    if unit == "player" then
        local safeZone = castbar:CreateTexture(nil, "ARTWORK", nil, 2)
        safeZone:SetTexture("Interface\\Buttons\\WHITE8X8")
        safeZone:SetVertexColor(unpack(ns.STYLE.castLatencyColor))
        castbar.SafeZone = safeZone
        -- Tick marks for channeled spells, GCD line on the bottom edge (Core/Style.lua)
        castbar.channelTicks = {}
        castbar.PostCastStart = ns.UpdateChannelTicks
        local gcd = ns.CreateGCDBar(self, mirrored)
        gcd:SetFrameLevel(castbar:GetFrameLevel() + 3)
        castbar.muiHome = { self, S.health } -- default spot (for re-attaching)
        ns.playerCastbar = castbar
    elseif unit == "target" then
        ns.AddExecuteLine(health, "target")
    end

    -- Name and raid marker stay visible while casting
    local top = CreateFrame("Frame", nil, self)
    top:SetAllPoints()
    top:SetFrameLevel(castbar:GetFrameLevel() + 5)

    -- Name in Cinzel capitals above the plate, on the outer side (player left, target right)
    local name = ns.CreateText(top, S.nameSize, near, nil, "display")
    name:SetShadowOffset(0, -2)
    name:SetShadowColor(0, 0, 0, 0.85)
    name:SetPoint("BOTTOM" .. near, self, "TOP" .. near, -S.plateOut * dir, S.plateOut + 4 * px)
    name:SetWidth(S.width * 0.8)
    -- Player: level in Surf Green before the name (below max level); target (mirrored): level in
    -- difficulty color after the name
    local nameTag = unit == "player" and "[mui:level][mui:uname]" or "[mui:uname][mui:away]"
    TagText(self, name, nameTag)
    self.NameText = name
    -- Target: level and the elite/rare dragon in their own strings, so a long name is shortened
    -- instead of pushing the level out ("NAME... 24" + dragon)
    if unit == "target" then
        local anchorX, anchorY = -S.plateOut * dir, S.plateOut + 4 * px
        local dragon = top:CreateTexture(nil, "OVERLAY")
        local dragonSize = ns.Snap(S.nameSize + 2)
        dragon:SetSize(dragonSize, dragonSize)
        dragon:SetPoint("BOTTOMRIGHT", self, "TOPRIGHT", anchorX, anchorY - ns.Snap(2))
        dragon:Hide()
        local level = ns.CreateText(top, S.nameSize, "RIGHT", nil, "display")
        level:SetShadowOffset(0, -2)
        level:SetShadowColor(0, 0, 0, 0.85)
        TagText(self, level, "[mui:tlevel]")
        name:ClearAllPoints()
        name:SetPoint("BOTTOMRIGHT", level, "BOTTOMLEFT", 0, 0)
        name:SetWidth(S.width * 0.8 - ns.Snap(S.nameSize * 2.6)) -- room for " 60" and the dragon
        local function UpdateDragon(_, preview)
            local c = preview or ns.Plain(UnitClassification("target"))
            local atlas = (c == "elite" or c == "worldboss") and "nameplates-icon-elite-gold"
                or (c == "rare" or c == "rareelite") and "nameplates-icon-elite-silver" or nil
            level:ClearAllPoints()
            if atlas then
                dragon:SetAtlas(atlas)
                dragon:Show()
                level:SetPoint("BOTTOMRIGHT", dragon, "BOTTOMLEFT", -ns.Snap(2), ns.Snap(2))
            else
                dragon:Hide()
                level:SetPoint("BOTTOMRIGHT", self, "TOPRIGHT", anchorX, anchorY)
            end
        end
        ns:On("PLAYER_TARGET_CHANGED", "UnitFrames.lua:564", UpdateDragon)
        ns:On("UNIT_CLASSIFICATION_CHANGED", "UnitFrames.lua:565", function(_, who) if who == "target" then UpdateDragon() end end)
        UpdateDragon()
        self.LevelText, self.UpdateEliteDragon = level, UpdateDragon
    end

    local healthText = ns.CreateText(texts, S.healthValueSize, far, "OUTLINE")
    healthText:SetPoint(far, self, far, -6 * dir, 0)
    TagText(self, healthText, "[mui:health]")
    self.HealthText = healthText

    -- power value on the other side, same height as the health value; off by default (setting powerText)
    local powerText = ns.CreateText(texts, S.valueSize, near, "OUTLINE")
    powerText:SetPoint(near, self, near, 6 * dir, 0)
    TagText(self, powerText, "[mui:power]")
    powerText:SetShown((ns.UnitSetting("powerText", unit) or "off") ~= "off")
    self.PowerText = powerText

    -- Status icons: one row centered in the health bar (visible ones close ranks); resting icon
    -- and raid marker on the top corner, half over the edge like the name.
    local STYLE = ns.STYLE
    local row = ns.CreateStatusRow(self, 18, 4)
    local function Status(name, color) return row.Add(ns.CreateStatusIcon(top, name, 18, color)) end

    self.DeadIcon = Status("Dead", STYLE.deadColor)
    self.GhostIcon = Status("Ghost", STYLE.ghostColor)
    self.ResurrectIndicator = Status("Resurrect", STYLE.resurrectColor)
    health.PostUpdate = ns.UpdateDeathIcons
    if unit == "player" then
        self.CombatIndicator = Status("Combat", STYLE.combatColor)
        local summon = Status("Summon", STYLE.summonColors[1])
        summon.PostUpdate = ns.UpdateSummonIcon
        self.SummonIndicator = summon

        local resting = ns.CreateStatusIcon(top, "Resting", 18, STYLE.restingColor)
        resting:SetPoint("CENTER", self, "TOP" .. far, -14 * dir, ns.Snap(5))
        self.RestingIndicator = resting
    else
        self.QuestIndicator = Status("Quest", STYLE.questColor)
        self.PhaseIndicator = Status("Phase", STYLE.phaseColor)
    end

    local raidIcon = top:CreateTexture(nil, "OVERLAY", nil, 7)
    raidIcon:SetSize(22, 22)
    raidIcon:SetPoint("CENTER", self, "TOP", 0, S.plateOut)
    self.RaidTargetIndicator = raidIcon

    -- Class bar (combo points etc. or runes): centered between player and target, placed in the
    -- factory (the main action bar goes below it).
    if unit == "player" then
        local _, class = UnitClass("player")
        if class == "DEATHKNIGHT" then
            self.Runes = ns.CreateRunes(top, S.classPower, S.classPowerWidth)
        else
            self.ClassPower = ns.CreateClassPower(top, S.classPower, S.classPowerWidth)
        end
        -- Brewmaster: stagger in the same spot, same width
        if class == "MONK" then
            self.Stagger = ns.CreateStagger(top, S.classPower, S.classPowerWidth)
        end
        -- Balance/Shadow/Elemental: main resource in the same spot, mana on the frame
        if class == "DRUID" or class == "PRIEST" or class == "SHAMAN" then
            self.CenterPower = ns.CreateCenterPower(top, S.classPower, S.classPowerWidth)
        end
    end

    -- Resource bar inside the shell, below the health bar with a 1 px black seam
    local y = -(S.health + px)

    local seam = self:CreateTexture(nil, "BORDER")
    self.muiSeam = seam
    seam:SetAlpha(ns.STYLE.lostHealth and 0 or 1)
    seam:SetColorTexture(0, 0, 0, 1)
    seam:SetPoint("TOPLEFT", self, "BOTTOMLEFT")
    seam:SetPoint("TOPRIGHT", self, "BOTTOMRIGHT")
    seam:SetHeight(px)

    local power = ns.CreateBar(self, S.power)
    power:SetPoint("TOPLEFT", self, "TOPLEFT", 0, y)
    power:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, y)
    power:SetReverseFill(mirrored)
    power.frequentUpdates = true
    power.colorPower = true
    power.PostUpdateColor = ns.ColorPowerBar
    ns.ShadeBar(power, mirrored) -- wraps PostUpdateColor, so after it is set
    local shaded = power.PostUpdateColor
    power.PostUpdateColor = function(element, ...)
        shaded(element, ...)
        ns.ColorPowerText(element.__owner, (...)) -- first argument: unit
    end
    power.PostUpdate = ns.HideEmptyPowerText
    if unit == "player" then
        -- If the main resource is shown in the center (Balance, Shadow, Elemental), the bar shows mana
        power.displayAltPower = true
        power.GetDisplayPower = PlayerDisplayPower
    end
    self.Power = power
    y = y - S.power - S.plateOut - S.step

    -- Auras: buffs above the name, debuffs below (one row).
    --   Player: all debuffs; short buffs (<= 2 min, no heal HoTs) - potions, Heroism, procs.
    --   Target: own debuffs first, then others (gray); dispellable buffs (e.g. Enrage).
    S.aurasAbove = S.plateOut + S.nameSize + 6 + S.auraOffset
    S.aurasBelow = -y - S.health + S.auraOffset - S.step

    local debuffs = CreateAuraRow(self, S, false, S.aura, S.width, S.debuffInset, S.aurasBelow)
    debuffs:SetClipsChildren(true) -- exactly one row; the container has no row limit
    -- Player buffs: one row starting at the right edge and growing left; shortest-running on the
    -- right, longer ones to the left - when the row is full the longest drop out, never the short ones
    local buffs = CreateAuraRow(self, S, true, S.buff, S.width, S.buffInset, S.aurasAbove)
    local debuffRow = { container = debuffs, R = S, size = "aura", inset = "debuffInset", offset = "aurasBelow", groups = {} }
    local buffRow = { container = buffs, R = S, above = true, size = "buff", inset = "buffInset", offset = "aurasAbove", groups = {} }
    local function Group(row, rule, ...)
        local key = ns.AuraGroup(...)
        row.groups[#row.groups + 1] = { key, rule }
        return key
    end
    if unit == "player" then
        Group(debuffRow, "debuffCount", debuffs, "frames", "HARMFUL", { maxFrameCount = S.debuffCount, dispelBand = "harmful" })
        Group(buffRow, "buffCount", buffs, "frames", "HELPFUL|!RAID_IN_COMBAT", {
            maxFrameCount = S.buffCount,
            sortMethod = AuraContainerSortMethod.ExpirationOnly,
            sortDirection = AuraContainerSortDirection.Normal,
            candidateFilters = { maxDuration = 120 }, -- also excludes permanent buffs (mount, tabard)
        })
    else
        Group(debuffRow, "debuffCount", debuffs, "frames", "HARMFUL|PLAYER", { maxFrameCount = S.debuffCount, dispelBand = "harmful" })
        TrackOthers(unit, debuffs, Group(debuffRow, "debuffCount", debuffs, "frames", "HARMFUL|!PLAYER", { maxFrameCount = S.debuffCount, desaturate = true }))
        -- Enemies: all buffs, the ones you can remove first with the dispel band (e.g. Enrage), one row.
        -- Friendly targets: their own rows in the same place (setting, short ones by default).
        buffs:SetClipsChildren(true)
        local friendBuffs = CreateAuraRow(self, S, true, S.friendBuff, S.width, S.friendInset, S.aurasAbove)
        local friendRow = { container = friendBuffs, R = S, above = true, size = "friendBuff", inset = "friendInset", offset = "aurasAbove", groups = {} }
        local friendGroups = {
            short = Group(friendRow, "friendCount", friendBuffs, "frames", "HELPFUL", { maxFrameCount = S.friendCount, candidateFilters = { maxDuration = FRIEND_SHORT } }),
            all = Group(friendRow, "friendCount", friendBuffs, "frames", "HELPFUL", { maxFrameCount = S.friendCount }),
        }
        EnemyOnlyBuffs(self, unit, buffs, {
            Group(buffRow, "buffCount", buffs, "frames", "HELPFUL|RAID_PLAYER_DISPELLABLE", { maxFrameCount = S.buffCount, dispelBand = "helpful" }),
            Group(buffRow, "buffCount", buffs, "frames", "HELPFUL|!RAID_PLAYER_DISPELLABLE", { maxFrameCount = S.buffCount }),
        }, function(hostile)
            local mode = FriendMode()
            for kind, key in pairs(friendGroups) do friendBuffs:SetAuraGroupEnabled(key, not hostile and mode == kind) end
        end)
        self.AuraRows = { debuffs, buffs, friendBuffs }
        self.muiAuraSetup = { compute = function() ComputeBigAuras(S, unit) end, rows = { debuffRow, buffRow, friendRow } }
    end
    self.AuraRows = self.AuraRows or { debuffs, buffs }
    self.Sizes = S
    self.muiAuraSetup = self.muiAuraSetup or { compute = function() ComputeBigAuras(S, unit) end, rows = { debuffRow, buffRow } }
end

local function SmallStyle(self, unit)
    local mirrored = unit == "targettarget" -- sits below the target, mirrored like it
    local near, far = mirrored and "RIGHT" or "LEFT", mirrored and "LEFT" or "RIGHT"
    local dir = mirrored and -1 or 1
    local px = ns.PixelSize()
    local S = { px = px, near = near, far = far, dir = dir }
    for key, value in pairs(SMALL) do S[key] = ns.Snap(value) end
    local hasPower = unit == "pet"

    self:SetSize(FrameWidth(), S.health + (hasPower and (px + S.power) or 0))
    SetupUnitButton(self)
    S.plateOut = ns.AddDeepShell(self, ns.Snap(SIZE.platePad))
    AddHighlight(self, self)

    local health = ns.CreateBar(self, S.health)
    health:SetPoint("TOPLEFT")
    health:SetPoint("TOPRIGHT")
    health:SetReverseFill(mirrored)
    SetupHealthColors(health)
    ns.ShadeBar(health, mirrored)
    ns.AddHealPrediction(health, mirrored) -- heals + shield (Core/Style.lua)
    self.Health = health

    local healthText = ns.CreateText(health, nil, far, "OUTLINE")
    healthText:SetPoint(far, health, far, -4 * dir, 0)
    TagText(self, healthText, "[dead][offline][perhp]%")
    self.HealthText = healthText

    local name = ns.CreateText(health, nil, near, "OUTLINE")
    name:SetPoint(near, health, near, 4 * dir, 0)
    name:SetPoint(far, healthText, near, -4 * dir, 0)
    TagText(self, name, "[mui:name]")
    self.NameText = name

    if hasPower then
        local power = ns.CreateBar(self, S.power)
        power:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -px)
        power:SetPoint("BOTTOMRIGHT")
        power.colorPower = true
        power.PostUpdateColor = ns.ColorPowerBar
        ns.ShadeBar(power, mirrored)
        self.Power = power
        local seam = self:CreateTexture(nil, "BORDER")
        self.muiSeam = seam
        seam:SetAlpha(ns.STYLE.lostHealth and 0 or 1)
        seam:SetColorTexture(0, 0, 0, 1)
        seam:SetPoint("TOPLEFT", health, "BOTTOMLEFT")
        seam:SetPoint("TOPRIGHT", health, "BOTTOMRIGHT")
        seam:SetHeight(px)
    end

    -- Debuffs on target of target (one row, starting inside) - e.g. so tanks see stacks for taunt swaps
    if unit == "targettarget" then
        local width = self:GetWidth()
        S.auraSpacing = 4 * px
        S.debuffWidth = width
        ComputeToTAuras(S, unit)
        S.aurasBelow = ns.Snap(SIZE.auraOffset) + S.plateOut
        local auras = CreateAuraRow(self, S, false, S.aura, width, S.debuffInset, S.aurasBelow)
        auras:SetClipsChildren(true)
        local own = ns.AuraGroup(auras, "frames", "HARMFUL|PLAYER", { maxFrameCount = S.auraCount, dispelBand = "harmful" })
        local others = ns.AuraGroup(auras, "frames", "HARMFUL|!PLAYER", { maxFrameCount = S.auraCount, dispelBand = "harmful" })
        TrackOthers(unit, auras, others)
        self.AuraRows = { auras }
        self.Sizes = S
        self.muiAuraSetup = { compute = function() ComputeToTAuras(S, unit) end, rows = {
            { container = auras, R = S, width = width, size = "aura", inset = "debuffInset", offset = "aurasBelow",
              groups = { { own, "auraCount" }, { others, "auraCount" } } } } }
    end
end

-- Side frame width: SIDE.width, capped so the column right of the target still fits on screen
-- (margin included).
local function SideWidth(scale)
    local edge = ns.RightOfTargetEdge()
    local width = SIDE.width * scale
    if edge then width = math.min(width, UIParent:GetRight() - edge - ns.SCREEN_MARGIN) end
    return ns.Snap(math.max(width, 120))
end

-- For the settings page and its preview: width of a frame's aura row and the count that fits it at
-- the standard icon size (used while no own count is set). Side frames show 3 buffs on the right.
-- Returns width, fitting debuff count, fitting/standard buff count (side frames: debuffs + 3 buffs
-- share the row).
function ns.AuraRowInfo(frameKey)
    if SIDE_KEYS[frameKey] then
        local scale = frameKey == "Focus" and FrameScale() or BossScale()
        local width = SideWidth(scale)
        local total = AuraCount(width, ns.Snap(SIDE.auraSize * scale))
        return width, math.max(total - SIDE_BUFFS, 1), SIDE_BUFFS
    end
    local width = FrameWidth()
    local auto = AuraCount(width)
    local debuffs = auto
    if frameKey == "Player" and ns.LayoutFlag("bigDebuffs") then debuffs = AuraCount(width, BIG_DEBUFF_SIZE) end -- tank layout
    return width, debuffs, frameKey == "ToT" and 0 or auto
end
-- Real sizes of the slim frames for the settings preview: target of target (SMALL, own width) and the
-- side frames (SIDE, focus with the frame size, boss and battleground with the boss size)
function ns.SlimFrameMetrics(frameKey)
    local m = { platePad = ns.Snap(SIZE.platePad), valueSize = ns.Snap(SIZE.valueSize) }
    if frameKey == "ToT" then
        m.width, m.health, m.power, m.auraOffset = FrameWidth(), ns.Snap(SMALL.health), 0, ns.Snap(SIZE.auraOffset)
        return m
    end
    local scale = frameKey == "Focus" and FrameScale() or BossScale()
    m.width, m.health, m.power = SideWidth(scale), ns.Snap(SIDE.health * scale), ns.Snap(SIDE.power * scale)
    m.auraOffset = ns.Snap(SIDE.auraOffset)
    return m
end
-- the count a frame uses (settings and preview), kind = "Buffs" or "Debuffs"
function ns.AuraCountFor(frameKey, kind)
    local unit = ({ Player = "player", Target = "target", ToT = "targettarget", Focus = "focus", Boss = "boss1", BG = "arena1" })[frameKey]
    local _, debuffs, buffs = ns.AuraRowInfo(frameKey)
    local count = unit and CountFor(unit, kind == "Buffs" and buffs or debuffs, kind) or (kind == "Buffs" and buffs or debuffs)
    -- side frames share one row of at most 12: debuffs show what fits next to the buffs (the wish stays saved)
    if SIDE_KEYS[frameKey] and kind == "Debuffs" then
        local sideBuffs = math.min(math.max(ns.AuraCountFor(frameKey, "Buffs"), 0), SIDE_BUFFS)
        count = math.max(math.min(count, 12 - sideBuffs), 1)
    end
    return count
end

local FLAG_COLORS = { Alliance = { 0.30, 0.55, 1 }, Horde = { 0.90, 0.22, 0.20 } }

local function SideStyle(self, unit)
    local px = ns.PixelSize()
    local border = ns.BORDER_PIXELS
    -- near/far/dir only for the aura row: "inside" (start) is left here, towards screen center
    local S = { px = px, near = "RIGHT", far = "LEFT", dir = -1, valueSize = ns.Snap(SIZE.valueSize) }
    local scale = unit == "focus" and FrameScale() or BossScale()
    for key, value in pairs(SIDE) do S[key] = ns.Snap(value) end
    for _, key in ipairs({ "health", "power", "auraSize" }) do S[key] = ns.Snap(SIDE[key] * scale) end
    S.width = SideWidth(scale)
    S.step = ns.Snap(SIZE.gap) + 2 * border * px
    S.auraSpacing = 4 * px
    ComputeSideAuras(S, unit)
    S.debuffWidth = S.width
    self:SetSize(S.width, S.health + px + S.power)
    SetupUnitButton(self)
    S.plateOut = ns.AddDeepShell(self, ns.Snap(SIZE.platePad))
    S.aurasBelow = S.auraOffset + S.plateOut
    ComputeSideAuras(S, unit) -- again, now with the shell: the block height for the boss column

    local health = ns.CreateBar(self, S.health)
    health:SetPoint("TOPLEFT")
    health:SetPoint("TOPRIGHT")
    SetupHealthColors(health)
    ns.ShadeBar(health, false)
    ns.AddHealPrediction(health, false)
    self.Health = health

    local texts = CreateFrame("Frame", nil, self)
    texts:SetAllPoints(health)
    texts:SetFrameLevel(health:GetFrameLevel() + 5)
    AddHighlight(self, texts)

    local healthText = ns.CreateText(texts, S.valueSize, "RIGHT", "OUTLINE")
    healthText:SetPoint("RIGHT", health, "RIGHT", -4, 0)
    TagText(self, healthText, "[dead][offline][perhp]%")
    self.HealthText = healthText

    local name = ns.CreateText(texts, S.valueSize, "LEFT", "OUTLINE")
    name:SetPoint("LEFT", health, "LEFT", 4, 0)
    name:SetPoint("RIGHT", healthText, "LEFT", -4, 0)
    TagText(self, name, "[mui:name]")
    self.NameText = name

    -- Cast bar over the health bar; texts centered like name and percent, icon outside right
    -- (the column is on the right, so "outside" is right here - unlike the player frame)
    local castbar = ns.CreateCastbar(self, S.health, false, true, S.step + 2 * S.plateOut)
    castbar:SetAllPoints(health)
    castbar:SetFrameLevel(texts:GetFrameLevel() + 1)
    castbar.Time:ClearAllPoints()
    castbar.Time:SetPoint("RIGHT", castbar, "RIGHT", -4, 0)
    castbar.Text:ClearAllPoints()
    castbar.Text:SetPoint("LEFT", castbar, "LEFT", 4, 0)
    castbar.Text:SetPoint("RIGHT", castbar.Time, "LEFT", -4, 0)
    local iconFrame = castbar.Icon:GetParent()
    iconFrame:ClearAllPoints()
    iconFrame:SetPoint("LEFT", castbar, "RIGHT", S.step + 2 * S.plateOut, 0)
    self.Castbar = castbar

    -- Raid marker centered on the top edge, visible while casting too
    local top = CreateFrame("Frame", nil, self)
    top:SetAllPoints()
    top:SetFrameLevel(castbar:GetFrameLevel() + 5)
    local raidIcon = top:CreateTexture(nil, "OVERLAY", nil, 7)
    raidIcon:SetSize(16, 16)
    raidIcon:SetPoint("CENTER", self, "TOP", 0, 0)
    self.RaidTargetIndicator = raidIcon

    local power = ns.CreateBar(self, S.power)
    power:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -px)
    power:SetPoint("BOTTOMRIGHT")
    power.colorPower = true
    power.PostUpdateColor = ns.ColorPowerBar
    ns.ShadeBar(power, false)
    self.Power = power
    local seam = self:CreateTexture(nil, "BORDER")
    self.muiSeam = seam
    seam:SetAlpha(ns.STYLE.lostHealth and 0 or 1)
    seam:SetColorTexture(0, 0, 0, 1)
    seam:SetPoint("TOPLEFT", health, "BOTTOMLEFT")
    seam:SetPoint("TOPRIGHT", health, "BOTTOMRIGHT")
    seam:SetHeight(px)

    -- One row below the frame: debuffs on the left (inside), own first, then others (gray); on the
    -- far right important enemy buffs like on nameplates (purgeable with dispel band, plus Blizzard's
    -- "important" ones: shields, immunities, enrages), at most SIDE_BUFFS in total.
    local debuffs = CreateAuraRow(self, S, false, S.aura, S.width, S.debuffInset, S.aurasBelow)
    debuffs:SetClipsChildren(true)
    local own = ns.AuraGroup(debuffs, "frames", "HARMFUL|PLAYER", { maxFrameCount = S.sideDebuffs, dispelBand = "harmful" })
    local others = ns.AuraGroup(debuffs, "frames", "HARMFUL|!PLAYER", { maxFrameCount = S.sideDebuffs, desaturate = true })
    TrackOthers(unit, debuffs, others)
    local R = { px = px, near = "LEFT", far = "RIGHT", dir = 1, auraSpacing = S.auraSpacing }
    local buffs = CreateAuraRow(self, R, false, S.aura, S.width, S.debuffInset, S.aurasBelow)
    buffs:SetClipsChildren(true)
    -- buff groups always exist (count 0 = none), so a changed count works without reload
    local first, rest
    if unit == "focus" then
        -- like the target: every buff of an enemy (removable first), none on friendly units
        first = ns.AuraGroup(buffs, "frames", "HELPFUL|RAID_PLAYER_DISPELLABLE", { maxFrameCount = GroupCount(S, "sideFirstBuff"), dispelBand = "helpful" })
        rest = ns.AuraGroup(buffs, "frames", "HELPFUL|!RAID_PLAYER_DISPELLABLE", { maxFrameCount = GroupCount(S, "sideOtherBuffs") })
        EnemyOnlyBuffs(self, unit, buffs, { first, rest })
    else
        -- bosses carry many permanent buffs: only removable and Blizzard's "important" ones
        first = ns.AuraGroup(buffs, "frames", "HELPFUL|RAID_PLAYER_DISPELLABLE", { maxFrameCount = GroupCount(S, "sideFirstBuff"), dispelBand = "helpful" })
        rest = ns.AuraGroup(buffs, "frames", "HELPFUL|IMPORTANT", { maxFrameCount = GroupCount(S, "sideOtherBuffs") })
    end
    self.AuraRows = { debuffs, buffs }
    self.Sizes = S
    self.muiAuraSetup = { compute = function() ComputeSideAuras(S, unit) end, rows = {
        { container = debuffs, R = S, size = "aura", inset = "debuffInset", offset = "aurasBelow",
          groups = { { own, "sideDebuffs" }, { others, "sideDebuffs" } } },
        { container = buffs, R = R, size = "aura", inset = "debuffInset", offset = "aurasBelow",
          groups = { { first, "sideFirstBuff" }, { rest, "sideOtherBuffs" } } } } }

    -- Battleground flag carriers (Blizzard reuses the arena units): the carried flag outside left
    if unit:match("^arena%d$") then
        local flag = self:CreateTexture(nil, "OVERLAY")
        local size = S.health + px + S.power
        flag:SetSize(size, size)
        ns.SetIcon(flag, "Flag")
        flag:SetPoint("RIGHT", self, "LEFT", -(S.step + 2 * S.plateOut), 0)
        flag:Hide()
        health.PostUpdate = function(_, frameUnit)
            local faction = UnitFactionGroup(frameUnit)
            if faction == "Horde" or faction == "Alliance" then
                -- a Horde player carries the Alliance flag and vice versa (flag in its faction color)
                local color = faction == "Horde" and FLAG_COLORS.Alliance or FLAG_COLORS.Horde
                flag:SetVertexColor(color[1], color[2], color[3])
                flag:Show()
            else
                flag:Hide()
            end
        end
    end
end

-- Hide empty power on other units (e.g. beasts without energy). Other units' power is secret on
-- Forever/Midnight, so it cannot be compared - a step curve turns the percentage directly into
-- text alpha (0% -> invisible), as Blizzard does itself.
local ZERO_CURVE
if C_CurveUtil and C_CurveUtil.CreateCurve then
    ZERO_CURVE = C_CurveUtil.CreateCurve()
    ZERO_CURVE:SetType(Enum.LuaCurveType.Step)
    ZERO_CURVE:AddPoint(0, 0)
    ZERO_CURVE:AddPoint(0.001, 1)
end

function ns.HideEmptyPowerText(element, unit)
    local text = element.__owner and element.__owner.PowerText
    if not text then return end
    if not ZERO_CURVE or not UnitPowerPercent or UnitIsUnit(unit, "player") then return text:SetAlpha(1) end
    local alpha = UnitPowerPercent(unit, nil, false, ZERO_CURVE)
    if issecretvalue(alpha) then
        text:SetAlpha(alpha) -- SetAlpha accepts secret values
    elseif type(alpha) == "number" then
        text:SetAlpha(alpha)
    else
        text:SetAlpha(1)
    end
end

-- First and last name (Forever): UnitName returns the surname as second value.
-- ns.db.nameFormat: "first" Koratal, "full" Koratal Rabenruf, "firstInitial" Koratal R.,
-- "initialLast" K. Rabenruf, "last" Rabenruf. Secret names are passed through as is.
local function FirstChar(text)
    return text:match("^[%z\1-\127\194-\244][\128-\191]*") or text:sub(1, 1)
end
-- frameUnit: the frame showing the name; its own format (nameFormat<Key>) wins over the general one
function ns.FormatUnitName(unit, frameUnit)
    local first, last = UnitName(unit)
    if first == nil or issecretvalue(first) then return first end
    if last == nil or issecretvalue(last) or last == "" then return first end
    local key = frameUnit and FrameKey(frameUnit)
    local mode = ns.db and ((key and ns.db["nameFormat" .. key]) or ns.db.nameFormat) or "full"
    if mode == "first" then return first end
    if mode == "last" then return last end -- RP: surname as call name
    if mode == "firstInitial" then return first .. " " .. FirstChar(last) .. "." end
    if mode == "initialLast" then return FirstChar(first) .. ". " .. last end
    return first .. " " .. last
end
oUF.Tags.Vars.muiFormatName = ns.FormatUnitName

-- Rewrite all names (setting changed)
function ns.UpdateNameTags()
    for _, object in ipairs(oUF.objects) do
        if object.UpdateTags then object:UpdateTags() end
    end
end

-- Name, shortened if needed (ns.ShortenName); _FRAME is the frame the tag belongs to.
oUF.Tags.Methods["mui:name"] = [[function(u, r)
    local name = _VARS.muiFormatName(r or u, _FRAME and _FRAME.unit)
    if _FRAME and _FRAME.ShortenName then return _FRAME:ShortenName(name) end
    return name
end]]
oUF.Tags.Events["mui:name"] = "UNIT_NAME_UPDATE"

-- Name in capitals (Cinzel); secret names pass through unchanged
oUF.Tags.Methods["mui:uname"] = [[function(u, r)
    local name = _VARS.muiFormatName(r or u, _FRAME and _FRAME.unit)
    if name ~= nil and not issecretvalue(name) then name = name:upper() end
    if _FRAME and _FRAME.ShortenName then return _FRAME:ShortenName(name) end
    return name
end]]
oUF.Tags.Events["mui:uname"] = "UNIT_NAME_UPDATE"

-- Away flag after a player's name (" <AFK>" / " <DND>" in gold); secret flags show nothing
function ns.AwayFlag(unit)
    if not ns.Plain(UnitIsPlayer(unit)) then return end
    local afk, dnd = UnitIsAFK(unit), UnitIsDND(unit)
    if ns.Readable(afk) and afk then return CHAT_FLAG_AFK or "<AFK>" end
    if ns.Readable(dnd) and dnd then return CHAT_FLAG_DND or "<DND>" end
end
oUF.Tags.Vars.muiAwayFlag = ns.AwayFlag
oUF.Tags.Methods["mui:away"] = [[function(u)
    local flag = _VARS.muiAwayFlag(u)
    if flag then return " |cffd9a340" .. flag .. "|r" end
end]]
oUF.Tags.Events["mui:away"] = "PLAYER_FLAGS_CHANGED UNIT_NAME_UPDATE"

-- Level in Surf Green plus a trailing space, only below max level (empty otherwise)
oUF.Tags.Methods["mui:level"] = [[function(u)
    local level = UnitLevel(u)
    if issecretvalue(level) or not level or level <= 0 or level >= GetMaxLevelForPlayerExpansion() then return end
    return "|cff8ecbb4" .. level .. "|r "
end]]
oUF.Tags.Events["mui:level"] = "UNIT_LEVEL PLAYER_LEVEL_UP"

-- Target level in difficulty color (gray/green/yellow/orange/red like Classic), boss "??" red
oUF.Tags.Methods["mui:tlevel"] = [[function(u)
    local level = UnitLevel(u)
    if issecretvalue(level) or not level then return end
    if level <= 0 then return " |cffff2020??|r" end
    local color = GetCreatureDifficultyColor and GetCreatureDifficultyColor(level)
    if not color then return " " .. level end
    -- "same level" (Blizzard: yellow) in mUI sage; the other difficulty colors stay
    if QuestDifficultyColors and color == QuestDifficultyColors.difficult then return " |cff8ecbb4" .. level .. "|r" end
    return (" |cff%02x%02x%02x%d|r"):format(color.r * 255, color.g * 255, color.b * 255, level)
end]]
oUF.Tags.Events["mui:tlevel"] = "UNIT_LEVEL PLAYER_LEVEL_UP PLAYER_TARGET_CHANGED"

-- Health and power text of player and target (settings healthText, powerText, powerTextColor).
-- Values may be secret: only AbbreviateNumbers and string.format touch them (both accept secrets).
-- Shared with the preview (Core/Test.lua), which passes plain numbers.
-- unit: player/target use their own setting if set (ns.UnitSetting), others the general one
function ns.FormatHealthText(cur, max, percent, unit)
    local mode = ns.db and ns.UnitSetting("healthText", unit) or "value"
    if mode == "off" then return nil end
    if mode == "percent" then return string.format("%d %%", percent) end
    if mode == "both" then return string.format("%s · %d %%", cur, percent) end
    if mode == "max" then return string.format("%s / %s", cur, max) end
    return cur
end

function ns.FormatPowerText(cur, percent, unit)
    if ns.db and ns.UnitSetting("powerText", unit) == "percent" then return string.format("%d %%", percent) end
    return cur
end

oUF.Tags.Vars.muiHealth = function(u)
    return ns.FormatHealthText(AbbreviateNumbers(UnitHealth(u)), AbbreviateNumbers(UnitHealthMax(u)),
        UnitHealthPercent(u, true, CurveConstants.ScaleTo100), u)
end

-- Current health in the chosen format (abbreviated value by default: 107.9K)
oUF.Tags.Methods["mui:health"] = [[function(u)
    return _TAGS.dead(u) or _TAGS.offline(u) or _VARS.muiHealth(u)
end]]
oUF.Tags.Events["mui:health"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION"

-- If the main resource is shown in the center, the frame text shows mana (like the bar).
oUF.Tags.Methods["mui:power"] = function(u)
    local powerType = ns.UsesCenterPower(u) and Enum.PowerType.Mana or nil
    local max = UnitPowerMax(u, powerType)
    if not issecretvalue(max) and max == 0 then return end
    local power = UnitPower(u, powerType)
    -- Hide empty power on others (e.g. beasts without energy); on yourself the 0 stays
    if not issecretvalue(power) and power == 0 and not UnitIsUnit(u, "player") then return end
    return ns.FormatPowerText(AbbreviateNumbers(power), UnitPowerPercent(u, powerType, true, CurveConstants.ScaleTo100), u)
end

-- Power text white or in the colour of its bar (setting powerTextColor)
-- Colour from oUF's power colours by the shown power type (same choice as the text: mana while the
-- main resource sits in the centre), not from the bar - themes may tint the bar in class colour.
-- unit comes from the caller: frame.unit isn't set on mUI's frames
function ns.ColorPowerText(frame, unit)
    local text = frame and frame.PowerText
    unit = unit or (frame and (frame.unit or frame:GetAttribute("unit")))
    if not text then return end
    if unit and ns.UnitSetting("powerTextColor", unit) == "power" then
        local powerType, token
        if ns.UsesCenterPower(unit) then
            powerType, token = Enum.PowerType.Mana, "MANA"
        else
            powerType, token = UnitPowerType(unit)
        end
        local colors = ns.oUF.colors.power
        local color = (ns.Readable(token) and colors[token]) or (ns.Readable(powerType) and colors[powerType])
        if color and color.GetRGB then return text:SetTextColor(color:GetRGB()) end
        if DevLog then DevLog("MeredanUI", ("PowerTextColor no colour unit=%s type=%s token=%s"):format(unit,
            tostring(ns.Plain(powerType)), tostring(ns.Plain(token)))) end
    end
    text:SetTextColor(1, 1, 1)
end

-- Settings changed: retag and show/hide the power text on player and target
function ns.ApplyUnitTexts()
    for _, key in ipairs({ "player", "target" }) do
        local frame = ns.frames and ns.frames[key]
        if frame then
            if frame.HealthText and frame.HealthText.UpdateTag then frame.HealthText:UpdateTag() end
            if frame.PowerText then
                frame.PowerText:SetShown((ns.UnitSetting("powerText", key) or "off") ~= "off")
                if frame.PowerText.UpdateTag then frame.PowerText:UpdateTag() end
                ns.ColorPowerText(frame, key)
            end
        end
    end
end
oUF.Tags.Events["mui:power"] = "UNIT_POWER_FREQUENT UNIT_MAXPOWER UNIT_DISPLAYPOWER"

-- Shaded bar: own texture with soft vertical shading, colour as a gentle horizontal gradient
-- (darker at the start, full colour at the filled end). Re-applied after every colour update.
local BAR_SHADE = ns.MEDIA .. "BarShade"
local GRADIENT_DEPTH = 0.72
local function ApplyGradient(bar)
    local tex = bar:GetStatusBarTexture()
    if not tex then return end
    local r, g, b = bar:GetStatusBarColor()
    if not (ns.Readable(r) and ns.Readable(g) and ns.Readable(b)) then return end
    -- "Glass" theme: the fill stays invisible, only the lost part shows (Core/Style.lua)
    local a = (ns.STYLE.lostHealth and bar.isHealth) and 0 or 1
    -- two colour objects per bar, reused: this runs on every power tick (a new pair each time made
    -- lots of garbage, and the garbage collector's catch-up showed as stutters)
    local deep, full = bar.muiDeep, bar.muiFull
    if not deep then
        deep, full = CreateColor(0, 0, 0, 1), CreateColor(0, 0, 0, 1)
        bar.muiDeep, bar.muiFull = deep, full
    end
    deep:SetRGBA(r * GRADIENT_DEPTH, g * GRADIENT_DEPTH, b * GRADIENT_DEPTH, a)
    full:SetRGBA(r, g, b, a)
    if bar.muiMirrored then tex:SetGradient("HORIZONTAL", full, deep) else tex:SetGradient("HORIZONTAL", deep, full) end
    -- the bevel lines run across the whole bar: on a see-through bar only stray strokes would remain
    if bar.muiBevel then
        for _, line in ipairs(bar.muiBevel) do line:SetShown(not ns.STYLE.lostHealth) end
    end
end

function ns.ShadeBar(bar, mirrored)
    bar.muiMirrored = mirrored
    bar:SetStatusBarTexture(BAR_SHADE)
    bar.muiShaded = true -- style refreshes keep this texture
    local post = bar.PostUpdateColor
    bar.PostUpdateColor = function(element, ...)
        if post then post(element, ...) end
        ApplyGradient(element)
    end
    -- thin bevel over the fill: light top line, dark bottom line
    local top = bar:CreateTexture(nil, "OVERLAY", nil, 6)
    top:SetColorTexture(1, 1, 1, 0.10)
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(ns.PixelSize())
    local bottom = bar:CreateTexture(nil, "OVERLAY", nil, 6)
    bottom:SetColorTexture(0, 0, 0, 0.35)
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    bottom:SetHeight(ns.PixelSize())
    bar.muiBevel = { top, bottom }
end

oUF:RegisterStyle("Meredan", function(self, unit)
    ns.SnapBarsOnUnitChange(self)
    if unit == "pet" or unit == "targettarget" then
        SmallStyle(self, unit)
    elseif unit == "focus" or unit:match("^boss%d$") or unit:match("^arena%d$") then
        SideStyle(self, unit)
    else
        Style(self, unit)
    end
end)

oUF:Factory(function(self)
    ns.ApplySettings()
    -- Health color from the theme; friendly units get the same green.
    oUF.colors.health:SetRGB(unpack(ns.HEALTH_COLOR))
    ns.ApplyPowerColors()
    for reaction = 5, 8 do
        oUF.colors.reaction[reaction] = oUF.colors.health
    end

    self:SetActiveStyle("Meredan")
    -- Anchor at the inner top corner: all sizes are whole pixels, so all edges land on whole pixels.
    ns.frames = {
        player = self:Spawn("player"),
        target = self:Spawn("target"),
    }
    ns.ApplyBarPortraits()
    ns.OnLayout(function()
        local x, y = ns.Snap(INNER_X), ns.Snap(TOP_Y)
        if ns.LayoutFlag("healerGroups") then
            -- Healer: left/right of the group, top-aligned with it (Core/Layouts.lua)
            local geo = ns.HealerGeometry()
            local _, cy = UIParent:GetCenter()
            x, y = ns.Snap(geo.innerX), cy - geo.groupTop
        end
        ns.PlaceFromCenter(ns.frames.player, "TOPRIGHT", -x, -y)
        ns.PlaceFromCenter(ns.frames.target, "TOPLEFT", x, -y)
    end)

    -- Class bar centered between the frames, a bit above the health bars' top edge (the main
    -- action bar sits at frame height).
    local playerFrame = ns.frames.player
    local classBar = playerFrame.ClassPower or playerFrame.Runes
    if classBar then
        ns.OnLayout(function()
            if ns.LayoutFlag("healerGroups") then return end -- healer: ActionBars.lua places it above the group
            ns.PlaceFromCenter(classBar.strip, "BOTTOM", 0, -ns.Snap(TOP_Y) + ns.Snap(SIZE.classPowerGap))
        end)
        ns.layoutFrames.classpower = classBar.strip
        -- Stagger follows the class bar
        if playerFrame.Stagger then playerFrame.Stagger:SetPoint("CENTER", classBar.strip, "CENTER") end
        if playerFrame.CenterPower then playerFrame.CenterPower:SetPoint("CENTER", classBar.strip, "CENTER") end
    end

    -- Pet and target of target below the debuff row, inner edges aligned
    local S = ns.frames.player.Sizes
    local below = S.aurasBelow + S.aura + 3 * S.auraOffset
    ns.smallFrames = {
        pet = self:Spawn("pet"),
        targettarget = self:Spawn("targettarget"),
    }
    ns.smallFrames.pet:SetPoint("TOPRIGHT", ns.frames.player, "BOTTOMRIGHT", 0, -below)
    ns.smallFrames.targettarget:SetPoint("TOPLEFT", ns.frames.target, "BOTTOMLEFT", 0, -below)

    -- Focus: right of the target (shared edge ns.RightOfTargetEdge), top-aligned
    ns.sideFrames = { focus = self:Spawn("focus") }
    ns.OnLayout(function()
        local cx, cy = UIParent:GetCenter()
        local edge = ns.RightOfTargetEdge()
        local top = ns.frames.target:GetTop()
        local x = edge and (edge - cx) or ns.Snap(INNER_X + SIZE.width + 70)
        local y = top and (top - cy) or -ns.Snap(TOP_Y)
        ns.PlaceFromCenter(ns.sideFrames.focus, "TOPLEFT", x, y)
    end)
    ns.layoutFrames.focus = ns.sideFrames.focus

    -- Bosses hang on an anchor next to the quest tracker. Its anchor only exists after login
    -- (Quests/QuestTracker.lua then calls ns.PlaceBossFrames); until then, or without the tracker,
    -- right below the minimap.
    local bossAnchor = CreateFrame("Frame", "MeredanUIBossAnchor", UIParent)
    local bossCount = 5 -- like Blizzard's MAX_BOSS_FRAMES
    local side, step
    for i = 1, bossCount do
        local boss = self:Spawn("boss" .. i)
        side = side or boss.Sizes -- bosses have their own size step
        step = step or (side.block + side.gap)
        boss:SetPoint("TOPLEFT", bossAnchor, "TOPLEFT", 0, -(i - 1) * step)
        ns.sideFrames["boss" .. i] = boss
    end
    bossAnchor:SetSize(side.width, bossCount * step - side.gap)
    -- Left edge like the focus (follows the target, not the screen edge), top like the quest tracker.
    -- On 16:9 this overlaps the tracker - in the melee DPS layout the tracker moves below the visible
    -- boss frames and shows instance quests only (Quests/Tracker.lua).
    local function PlaceBossAnchor()
        local cx = UIParent:GetCenter()
        -- the tracker's right spot, also when the tracker sits on the left (Quests/Tracker.lua)
        local quest = _G["MeredanUIQuestSpot"] or _G["MeredanUIQuestAnchor"]
        local left = ns.sideFrames.focus:GetLeft() or (cx + ns.Snap(INNER_X + SIZE.width + 70))
        left = ns.Snap(left)
        bossAnchor:ClearAllPoints()
        bossAnchor:SetPoint("LEFT", UIParent, "LEFT", left, 0)
        if quest then
            bossAnchor:SetPoint("TOP", quest, "TOP", 0, 0)
        else
            local minimap = _G["MeredanUIMinimap"]
            local top = minimap and minimap:GetBottom() and (minimap:GetBottom() - ns.Snap(30)) or (UIParent:GetTop() - ns.Snap(300))
            bossAnchor:SetPoint("TOP", UIParent, "BOTTOM", 0, ns.Snap(top))
        end
    end
    ns.OnLayout(PlaceBossAnchor)
    -- Called by the quest tracker module after login
    function ns.PlaceBossFrames()
        -- Boss frames hang on the anchor: locked in combat (e.g. /reload in combat) -> defer
        if InCombatLockdown() then return ns.AfterCombat(ns.PlaceBossFrames) end
        PlaceBossAnchor()
        ns.layoutFrames.boss = bossAnchor
    end
    ns.After("Timer UnitFrames.lua:1328", 1, ns.PlaceBossFrames) -- in case the quest tracker module never calls

    -- Battleground flag carriers (arena1-2; Blizzard's old arena frames): same column as the boss
    -- frames - there are no bosses in battlegrounds. oUF hides Blizzard's frames.
    for i = 1, 5 do
        local arena = self:Spawn("arena" .. i)
        arena:SetPoint("TOPLEFT", bossAnchor, "TOPLEFT", 0, -(i - 1) * step)
        ns.sideFrames["arena" .. i] = arena
    end

    -- Live aura count changes (settings): pet and target of target below the player's debuff row,
    -- the boss/battleground column spacing follow the new rows. Out of combat (secure buttons).
    function ns.PlaceAuraDependents()
        local PS = ns.frames.player.Sizes
        local gap = PS.aurasBelow + PS.aura + 3 * PS.auraOffset
        ns.smallFrames.pet:ClearAllPoints()
        ns.smallFrames.pet:SetPoint("TOPRIGHT", ns.frames.player, "BOTTOMRIGHT", 0, -gap)
        ns.smallFrames.targettarget:ClearAllPoints()
        ns.smallFrames.targettarget:SetPoint("TOPLEFT", ns.frames.target, "BOTTOMLEFT", 0, -gap)
        local B = ns.sideFrames.boss1.Sizes
        local bossStep = B.block + B.gap
        for i = 1, bossCount do
            for _, prefix in ipairs({ "boss", "arena" }) do
                local frame = ns.sideFrames[prefix .. i]
                if frame then
                    frame:ClearAllPoints()
                    frame:SetPoint("TOPLEFT", bossAnchor, "TOPLEFT", 0, -(i - 1) * bossStep)
                end
            end
        end
        bossAnchor:SetSize(B.width, bossCount * bossStep - B.gap)
    end

end)

-- Re-size one frame's aura rows from the current counts (same anchors as CreateAuraRow)
local function ApplyAuraRows(frame)
    local setup, S = frame.muiAuraSetup, frame.Sizes
    if not (setup and S) then return end
    setup.compute()
    for _, row in ipairs(setup.rows) do
        local c, R = row.container, row.R
        local size, inset, offset = S[row.size], S[row.inset], S[row.offset]
        local vertical, edge = row.above and "BOTTOM" or "TOP", row.above and "TOP" or "BOTTOM"
        c:ClearAllPoints()
        c:SetPoint(vertical .. R.far, frame, edge .. R.far, -inset * R.dir, row.above and offset or -offset)
        c:SetSize(row.width or S.width, size)
        c.size = size -- buttons made later get it
        for _, group in ipairs(row.groups) do
            local key = group[1]
            pcall(c.SetAuraGroupMaxFrameCount, c, key, GroupCount(S, group[2]))
            local ok, count = pcall(c.GetAuraGroupFrameCount, c, key)
            for i = 1, ok and count or 0 do
                local found, button = pcall(c.GetAuraGroupFrame, c, key, i)
                if found and button then button:SetSize(size, size) end
            end
        end
    end
end

-- Settings: buffs on friendly targets changed (mode or rows) - at once, no reload
function ns.ApplyFriendBuffs()
    local target = ns.frames and ns.frames.target
    if target and target.muiBuffSwitch then target.muiBuffSwitch() end
    if ns.ApplyAuraCounts then ns.ApplyAuraCounts() end
end

-- Settings: auras per row changed - every unit frame takes it at once (no reload), out of combat
local applyQueued
function ns.ApplyAuraCounts()
    if InCombatLockdown() then
        if not applyQueued then
            applyQueued = true
            ns.AfterCombat(function() applyQueued = nil; ns.ApplyAuraCounts() end)
        end
        return
    end
    for _, group in ipairs({ ns.frames or {}, ns.smallFrames or {}, ns.sideFrames or {} }) do
        for _, frame in pairs(group) do
            local ok, err = pcall(ApplyAuraRows, frame)
            if not ok then geterrorhandler()(err) end
        end
    end
    if ns.PlaceAuraDependents then
        local ok, err = pcall(ns.PlaceAuraDependents)
        if not ok then geterrorhandler()(err) end
    end
    if ns.RefreshTestAuras then ns.RefreshTestAuras() end
end

-- Shared edges next to player and target frames (boss timers, group frames): the cast bar icon
-- sits outside the frame (health bar height + gap), then SIDE_GAP.
local SIDE_GAP = 30
local function CastIconSpace(frame)
    local sizes = frame and frame.Sizes
    return sizes and (sizes.health or 0) + (sizes.step or 0) + 3 * (sizes.plateOut or 0) or 0
end

-- Right edge of the column left of the player frame (nil until it is placed)
function ns.LeftOfPlayerEdge()
    local player = ns.frames and ns.frames.player
    if not (player and player:GetLeft()) then return end
    return player:GetLeft() - CastIconSpace(player) - ns.Snap(SIDE_GAP)
end

-- Left edge of the column right of the target frame
function ns.RightOfTargetEdge()
    local target = ns.frames and ns.frames.target
    if not (target and target:GetRight()) then return end
    return target:GetRight() + CastIconSpace(target) + ns.Snap(SIDE_GAP)
end

-- mUI's own power colours, or Blizzard's (theme "Blizzard"; oUF's defaults are Blizzard's)
function ns.ApplyPowerColors()
    for token, color in pairs(ns.POWER_COLORS) do
        local c = oUF.colors.power[token]
        if c then
            c.muiBlizzard = c.muiBlizzard or { c:GetRGB() }
            c:SetRGB(unpack(ns.STYLE.blizzardPower and c.muiBlizzard or color))
        end
    end
end

-- After a theme, font or texture change: let oUF recompute colors.
function ns.OnStyleRefreshed()
    oUF.colors.health:SetRGB(unpack(ns.HEALTH_COLOR))
    ns.ApplyPowerColors()
    for _, list in ipairs({ ns.frames, ns.smallFrames, ns.sideFrames }) do
        for _, frame in pairs(list) do
            frame.Health.colorClass = ns.STYLE.classHealth
            -- black seam between health and power: gone on the see-through "Glass" bars
            if frame.muiSeam then frame.muiSeam:SetAlpha(ns.STYLE.lostHealth and 0 or 1) end
            frame:UpdateAllElements("MeredanStyle")
        end
    end
end

-- Player cast bar above the bottom action bars (setting, default by layout: ns.CastbarAboveBars):
-- detached from the player frame, a slim bar with icon in deep shells whose outer edges line up
-- with the buttons, above the stance bar; texts vertically centered (name left, time right).
-- Otherwise an overlay in the player frame, texts on the health bar's baseline.
local BIG_CASTBAR_HEIGHT, BIG_CASTBAR_GAP = 18, 6 -- same as ns.HEALER.castHeight/castGap (Core/Layouts.lua loads later)

-- Texts: vertically centered on the slim bar, back on the bottom baseline in the frame
local function PlaceCastbarTexts(castbar, centered)
    local time, text = castbar.Time, castbar.Text
    if not (time and text) or castbar.muiTextsCentered == centered then return end
    castbar.muiTextsCentered = centered
    time:ClearAllPoints()
    text:ClearAllPoints()
    if centered then
        time:SetPoint("RIGHT", castbar, "RIGHT", -6, 0)
        text:SetPoint("LEFT", castbar, "LEFT", 6, 0)
        text:SetPoint("RIGHT", time, "LEFT", -4, 0)
    else
        time:SetPoint("BOTTOMRIGHT", castbar, "BOTTOMRIGHT", -5, 4)
        text:SetPoint("BOTTOMLEFT", castbar, "BOTTOMLEFT", 5, 4)
        text:SetPoint("BOTTOMRIGHT", time, "BOTTOMLEFT", -4, 0)
    end
end
function ns.PlacePlayerCastbar()
    local castbar = ns.playerCastbar
    if not (castbar and castbar.muiHome) then return end
    local home, homeHeight = castbar.muiHome[1], castbar.muiHome[2]
    local iconFrame = castbar.Icon and castbar.Icon:GetParent()
    -- Ranged: above bar 3 (stance bar above that); healer: above the main bar (bottom 3 rows,
    -- stance bar sits to the left there)
    local healer = ns.StackedBars()
    local alt = ns.layoutFrames and (healer and ns.layoutFrames.bar1 or ns.layoutFrames.bar3)
    castbar:ClearAllPoints()
    if ns.CastbarAboveBars() and alt and alt:GetLeft() then
        local height = ns.Snap(BIG_CASTBAR_HEIGHT)
        local gap = ns.Snap(BIG_CASTBAR_GAP)
        local stance = ns.layoutFrames.stancebar
        -- deep shell like the icon's; the outer edges of icon and bar line up with the buttons below
        local reach = ns.ShellReach(2)
        -- room for the stance bar only if the class has forms and the bar is always (or in combat)
        -- visible; hidden or mouseover: the cast bar sits right on the bar below, and a mouseover
        -- stance bar shows on top of it
        local forms = GetNumShapeshiftForms()
        local mode = ns.ActionBarMode and ns.ActionBarMode("stancebar")
        local visible = mode ~= "hidden" and mode ~= "mouseover"
        local stanceRoom = stance and ns.Readable(forms) and forms > 0 and visible
        -- shaman totem bar: same spot and setting; its buttons sit 3 units in from the holder's edges
        local totems = ns.layoutFrames.totembar
        local totemRoom = totems and visible and HasMultiCastActionBar and HasMultiCastActionBar()
        if not InCombatLockdown() then -- secure holders: strata/level only out of combat
            for _, bar in ipairs({ stance or false, totems or false }) do
                if bar then
                    bar:SetFrameStrata(castbar:GetFrameStrata())
                    bar:SetFrameLevel(castbar:GetFrameLevel() + 10)
                end
            end
        end
        local room = (totemRoom and totems:GetHeight() - 3) or (stanceRoom and stance:GetHeight())
        local above = (healer and gap or (room and room + 2 * gap or gap)) + reach
        local iconSpace = reach + height + 2 * reach + gap
        castbar:SetHeight(height)
        castbar:SetPoint("BOTTOMLEFT", alt, "TOPLEFT", iconSpace, above)
        castbar:SetPoint("BOTTOMRIGHT", alt, "TOPRIGHT", -reach, above)
        if iconFrame then
            iconFrame:SetSize(height, height)
            iconFrame:ClearAllPoints()
            iconFrame:SetPoint("RIGHT", castbar, "LEFT", -(2 * reach + gap), 0)
        end
        if not castbar.muiShell then
            local _, shell = ns.AddDeepShell(castbar, ns.Snap(2))
            shell:SetFrameLevel(math.max(castbar:GetFrameLevel() - 1, 0)) -- its shadow stays under the fill
            castbar.muiShell = shell
        end
        castbar.muiShell:Show()
        for _, edge in ipairs(castbar.muiBorder or {}) do edge:Hide() end
        PlaceCastbarTexts(castbar, true)
        castbar.muiDetached = true
    else
        for _, edge in ipairs(castbar.muiBorder or {}) do edge:Hide() end
        if castbar.muiShell then castbar.muiShell:Hide() end
        castbar:SetAllPoints(home)
        if iconFrame and castbar.muiDetached then
            -- Back to the default spot: outside the player frame, as high as the bar
            iconFrame:SetSize(homeHeight, homeHeight)
            iconFrame:ClearAllPoints()
            iconFrame:SetPoint(castbar.muiIconPoint[1], castbar, castbar.muiIconPoint[2], castbar.muiIconPoint[3], 0)
        end
        PlaceCastbarTexts(castbar, false)
        castbar.muiDetached = nil
    end
end
-- After the action bars (they set up on login)
ns:On("PLAYER_LOGIN", "UnitFrames.lua:1557", function()
    ns.After("Timer UnitFrames.lua:1558", 0.2, function()
        local castbar = ns.playerCastbar
        local iconFrame = castbar and castbar.Icon and castbar.Icon:GetParent()
        if iconFrame then -- remember the default icon spot
            local point, _, relPoint, x = iconFrame:GetPoint(1)
            castbar.muiIconPoint = { point, relPoint, x }
        end
        ns.OnLayout(ns.PlacePlayerCastbar)
        -- stance bar gained/lost its forms or was hidden/shown: move up or down with it
        ns:On("UPDATE_SHAPESHIFT_FORMS", "UnitFrames.lua:1567", ns.PlacePlayerCastbar)
        -- totem bar appeared/vanished (Blizzard counts its slots in the same event: wait a frame)
        ns:On("UPDATE_MULTI_CAST_ACTIONBAR", "UnitFrames.lua:1569", function()
            ns.After("Timer UnitFrames.lua:1570", 0, ns.PlacePlayerCastbar)
        end)
        if ns.ApplyActionBarVisibility then ns.Hook("Hook UnitFrames.lua:1572", ns, "ApplyActionBarVisibility", ns.PlacePlayerCastbar) end
    end)
end)
