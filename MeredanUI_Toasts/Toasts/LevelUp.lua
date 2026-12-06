-- Level-up display (rune look): replaces Blizzard's level-up banner and the level-up toast.
-- Top centre, no box: a soft dark shadow, a bronze divider with a gem, "LEVEL UP" and the new level
-- in Cinzel; below what grew (health and power, then the attributes) and, glowing, the new talent
-- point; then the few unlocks the game itself reports (a dungeon ...). No list of trainer spells:
-- nobody learns them all, so it was mostly noise. Fades in, holds, fades out; hovering pauses it,
-- right-click closes. Follows the toast setting: toasts off = Blizzard's banner stays.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local WIDTH = 560
local TOP = 160          -- from the top edge, where Blizzard shows its banner
local ICON = 34
local MAX_ROWS = 4
local FADE_IN, HOLD, FADE_OUT = 0.4, 6, 0.8
local LIGHT = { 0.953, 0.902, 0.769 }

-- Blizzard's level-up toast types (Enum.EventToastEventType)
local LEVEL_TYPES = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [15] = true }

local function Enabled() return ns.db and ns.db.toasts ~= false end
ns.LevelUpDisplayOn = Enabled

local frame, rows, more
local GOLD = { 1, 0.82, 0.35 }
local state, timer -- "in", "hold", "out"; seconds in the current state
local demo = false

local function Divider(parent, inset, gem)
    local m = ns.Material()
    local r, g, b = m.lit[1], m.lit[2], m.lit[3]
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(16)
    for i = 1, 2 do
        local line = holder:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 1, 1, 1)
        line:SetHeight(ns.PixelSize())
        line:SetPoint(i == 1 and "LEFT" or "RIGHT", holder, i == 1 and "LEFT" or "RIGHT", i == 1 and inset or -inset, 0)
        line:SetPoint(i == 1 and "RIGHT" or "LEFT", holder, "CENTER", i == 1 and (gem and -10 or 0) or (gem and 10 or 0), 0)
        local faded, full = CreateColor(r, g, b, 0), CreateColor(r, g, b, 0.9)
        if i == 1 then line:SetGradient("HORIZONTAL", faded, full) else line:SetGradient("HORIZONTAL", full, faded) end
    end
    if gem then ns.UI.Diamond(holder, 8):SetPoint("CENTER") end
    return holder
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, frame.list)
    row:SetHeight(ICON)
    row.holder = CreateFrame("Frame", nil, row)
    row.holder:SetSize(ICON, ICON)
    row.holder:SetPoint("LEFT")
    ns.AddSlotBackground(row.holder)
    ns.AddItemFrame(row.holder, nil, 2)
    row.icon = row.holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(row.holder, row.icon, nil, 2)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = ns.CreateText(row, 14, "LEFT", "OUTLINE")
    row.name:SetPoint("BOTTOMLEFT", row.holder, "RIGHT", 12, 1)
    row.sub = ns.CreateText(row, 12, "LEFT", "OUTLINE")
    row.sub:SetPoint("TOPLEFT", row.holder, "RIGHT", 12, -2)
    row.sub:SetTextColor(unpack(ns.UI.MUTED))
    -- clickable rows (class quests: map pin); right-click still closes the display
    ns.SetScript(row, "OnMouseUp", "OnMouseUp LevelUp.lua:65", function(self, button)
        if button == "RightButton" then state, timer = "out", 0
        elseif self.onClick then self.onClick() end
    end)
    rows[i] = row
    return row
end

local function Create()
    frame = CreateFrame("Frame", "MeredanUILevelUp", UIParent)
    frame:SetSize(WIDTH, 200)
    frame:SetPoint("TOP", UIParent, "TOP", 0, -ns.Snap(TOP))
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(true)
    frame:Hide()
    rows = {}

    -- soft dark shadow behind everything, no box
    local shadow = frame:CreateTexture(nil, "BACKGROUND")
    shadow:SetTexture(ns.MEDIA .. "Glow")
    shadow:SetVertexColor(0, 0, 0, 0.75)
    shadow:SetPoint("TOPLEFT", -120, 60)
    shadow:SetPoint("BOTTOMRIGHT", 120, -60)

    frame.top = Divider(frame, 0, true)
    frame.top:SetPoint("TOPLEFT")
    frame.top:SetPoint("TOPRIGHT")
    frame.label = ns.UI.Heading(frame, 14, "CENTER")
    frame.label:SetPoint("TOP", frame.top, "BOTTOM", 0, -10)
    frame.label:SetText(L["Level up"])
    frame.level = ns.CreateText(frame, 48, "CENTER", nil, "display")
    frame.level:SetTextColor(unpack(LIGHT))
    frame.level:SetShadowOffset(0, -2)
    frame.level:SetPoint("TOP", frame.label, "BOTTOM", 0, -6)
    frame.bottom = Divider(frame, 60, false)
    frame.bottom:SetPoint("TOPLEFT", frame.level, "BOTTOM", -WIDTH / 2, -8)
    frame.bottom:SetPoint("TOPRIGHT", frame.level, "BOTTOM", WIDTH / 2, -8)
    -- what grew: two centred lines (health and power, then the attributes)
    frame.gain1 = ns.CreateText(frame, 15, "CENTER", "OUTLINE")
    frame.gain1:SetPoint("TOP", frame.bottom, "BOTTOM", 0, -8)
    frame.gain2 = ns.CreateText(frame, 14, "CENTER", "OUTLINE")
    frame.gain2:SetPoint("TOP", frame.gain1, "BOTTOM", 0, -6)
    -- the new talent point, glowing softly
    frame.talent = CreateFrame("Frame", nil, frame)
    frame.talent:SetSize(260, 34)
    local glow = frame.talent:CreateTexture(nil, "BACKGROUND", nil, 1)
    glow:SetTexture(ns.MEDIA .. "Glow")
    glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.55)
    glow:SetPoint("TOPLEFT", -40, 24)
    glow:SetPoint("BOTTOMRIGHT", 40, -24)
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.35)
    fade:SetDuration(1.1)
    fade:SetSmoothing("IN_OUT")
    frame.talent.pulse = pulse
    frame.talent.text = ns.CreateText(frame.talent, 18, "CENTER", "OUTLINE", "display")
    frame.talent.text:SetPoint("CENTER")
    frame.talent.text:SetTextColor(unpack(GOLD))
    frame.list = CreateFrame("Frame", nil, frame)
    more = ns.CreateText(frame, 12, "CENTER", "OUTLINE")
    more:SetTextColor(unpack(ns.UI.MUTED))

    ns.SetScript(frame, "OnMouseUp", "OnMouseUp LevelUp.lua:130", function(_, button) if button == "RightButton" then state, timer = "out", 0 end end)
    ns.SetOnUpdate(frame, "OnUpdate LevelUp.lua:131", function(self, elapsed)
        if demo then self:SetAlpha(1) return end
        if state == "hold" and self:IsMouseOver() then return end -- hovering pauses it
        timer = timer + elapsed
        if state == "in" then
            self:SetAlpha(math.min(timer / FADE_IN, 1))
            if timer >= FADE_IN then state, timer = "hold", 0 end
        elseif state == "hold" then
            if timer >= HOLD then state, timer = "out", 0 end
        else
            self:SetAlpha(math.max(1 - timer / FADE_OUT, 0))
            if timer >= FADE_OUT then self:Hide() end
        end
    end)
end

-- One line of gains: "+52 Health   +38 Mana" (value light, name muted)
local function GainLine(parts)
    local out = {}
    for _, part in ipairs(parts) do
        local value = part[2]
        if value and not (issecretvalue and issecretvalue(value)) and value > 0 then
            out[#out + 1] = ("|cfff3e6c4+%d|r |cffa7aaa8%s|r"):format(value, part[1])
        end
    end
    return table.concat(out, "     ")
end

-- gains: { health, power, powerName, stats = { { name, delta } ... }, talents }
-- entries: { { icon, name, sub } ... } (the game's own unlocks); keepFade = only the content changes
-- While loot roll frames are open the list stays hidden: it would cover their buttons (rolling
-- matters more); it shows up once the rolls are done (ns.LevelUpRefresh)
local function Show(level, gains, entries, keepFade)
    if not frame then Create() end
    frame.shownLevel, frame.gains, frame.entries = level, gains, entries
    if ns.LootRollsActive and ns.LootRollsActive() then entries = {} end
    frame.level:SetText((LEVEL or "Level") .. " " .. level)
    gains = gains or {}
    local line1 = GainLine({ { HEALTH or "Health", gains.health }, { gains.powerName or MANA or "Mana", gains.power } })
    local line2 = GainLine(gains.stats or {})
    frame.gain1:SetText(line1)
    frame.gain2:SetText(line2)
    frame.gain1:SetShown(line1 ~= "")
    frame.gain2:SetShown(line2 ~= "")
    local talents = gains.talents or 0
    if issecretvalue and issecretvalue(talents) then talents = 0 end
    frame.talent:SetShown(talents > 0)
    if talents > 0 then
        frame.talent.text:SetText((talents == 1 and L["+%d talent point"] or L["+%d talent points"]):format(talents))
        if not frame.talent.pulse:IsPlaying() then frame.talent.pulse:Play() end
    end
    -- stack: gains, talent, then the game's unlocks
    local below, gainHeight = frame.bottom, 0
    if line1 ~= "" then below, gainHeight = frame.gain1, gainHeight + 8 + 18 end
    if line2 ~= "" then below, gainHeight = frame.gain2, gainHeight + 6 + 17 end
    frame.talent:ClearAllPoints()
    frame.talent:SetPoint("TOP", below, "BOTTOM", 0, -10)
    if talents > 0 then below, gainHeight = frame.talent, gainHeight + 10 + 34 end
    frame.list:ClearAllPoints()
    frame.list:SetPoint("TOP", below, "BOTTOM", 0, -10)
    local width, height = 0, 0
    for i = 1, math.min(#entries, MAX_ROWS) do
        local e, row = entries[i], Row(i)
        row.icon:SetTexture(e.icon or 134400)
        row.name:SetText(e.name or "")
        row.sub:SetText(e.sub or "")
        row.onClick = e.onClick
        row:EnableMouse(e.onClick ~= nil and not InCombatLockdown())
        local w = ICON + 12 + math.max(row.name:GetUnboundedStringWidth(), row.sub:GetUnboundedStringWidth())
        width = math.max(width, w)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1) * (ICON + 8))
        row:Show()
        height = i * (ICON + 8) - 8
    end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    for i = MAX_ROWS + 1, #rows do rows[i]:Hide() end
    for i = 1, #rows do rows[i]:SetWidth(math.max(width, 1)) end
    frame.list:SetSize(math.max(width, 1), math.max(height, 1))
    frame.list:SetShown(#entries > 0)
    more:ClearAllPoints()
    more:SetPoint("TOP", frame.list, "BOTTOM", 0, -6)
    more:SetShown(#entries > MAX_ROWS)
    if #entries > MAX_ROWS then more:SetText(L["+%d more"]:format(#entries - MAX_ROWS)) end
    frame.bottom:SetShown(#entries > 0 or gainHeight > 0)
    -- height for the shadow and the mouse area: dividers, label, level, gains, talent, list, "+N more"
    local listHeight = #entries > 0 and (10 + height + (#entries > MAX_ROWS and 20 or 0)) or 0
    frame:SetHeight(16 + 10 + 18 + 6 + 56 + ((gainHeight > 0 or #entries > 0) and 24 or 0) + gainHeight + listHeight)
    if keepFade and frame:IsShown() then return end
    -- in combat it must not block clicks on the world (hover/right-click work out of combat)
    frame:EnableMouse(not InCombatLockdown())
    state, timer = "in", 0
    frame:SetAlpha(0)
    frame:Show()
end

function ns.LevelUpRefresh()
    if frame and frame:IsShown() and frame.entries then Show(frame.shownLevel, frame.gains, frame.entries, true) end
end

-- What the game reports for this level, without the "level reached" entry itself
local function Entries(level)
    local list = {}
    local infos = C_EventToastManager and C_EventToastManager.GetLevelUpDisplayToastsFromLevel
        and C_EventToastManager.GetLevelUpDisplayToastsFromLevel(level) or {}
    for _, info in ipairs(infos) do
        if info.eventType ~= 0 then
            local sub = (info.subtitle and info.subtitle ~= "" and info.subtitle) or info.instructionText
            list[#list + 1] = { icon = info.iconFileID, name = info.title, sub = sub }
        end
    end
    return list
end

-- Spirit isn't in PLAYER_LEVEL_UP: its base value before and after the level
local lastSpirit
local function BaseSpirit()
    local base = UnitStat and UnitStat("player", 5)
    if issecretvalue and issecretvalue(base) then return nil end
    return base
end

local STAT_NAMES = { SPELL_STAT1_NAME or "Strength", SPELL_STAT2_NAME or "Agility", SPELL_STAT3_NAME or "Stamina",
    SPELL_STAT4_NAME or "Intellect", SPELL_STAT5_NAME or "Spirit" }

ns:On("PLAYER_LOGIN", "LevelUp.lua:256", function() lastSpirit = BaseSpirit() end)
ns:On("PLAYER_LEVEL_UP", "LevelUp.lua:257", function(_, level, health, power, talents, _, str, agi, sta, int)
    if not Enabled() or not level then return end
    local _, token = UnitPowerType("player")
    local gains = {
        health = health, power = power, powerName = token and _G[token] or MANA, talents = talents,
        stats = { { STAT_NAMES[1], str }, { STAT_NAMES[2], agi }, { STAT_NAMES[3], sta }, { STAT_NAMES[4], int } },
    }
    Show(level, gains, Entries(level))
    -- spirit (not in the event) and late unlocks: a moment later the new base values are in
    ns.After("Timer LevelUp.lua:266", 1, function()
        local now = BaseSpirit()
        if now and lastSpirit and now > lastSpirit then gains.stats[5] = { STAT_NAMES[5], now - lastSpirit } end
        lastSpirit = now or lastSpirit
        if frame and frame:IsShown() then Show(level, gains, Entries(level), true) end
    end)
end)

-- Blizzard's level-up banner: invisible and click-through while it shows a level-up toast (the
-- queue keeps running, so other event toasts still appear)
ns:On("PLAYER_LOGIN", "LevelUp.lua:276", function()
    local manager = EventToastManagerFrame
    if not (manager and manager.DisplayToast) then return end
    ns.Hook("Hook LevelUp.lua:279", manager, "DisplayToast", function(self)
        local toast = self.currentDisplayingToast
        local info = toast and toast.toastInfo
        local hide = Enabled() and info and LEVEL_TYPES[info.eventType] or false
        self:SetAlpha(hide and 0 or 1)
        self:EnableMouse(not hide)
    end)
end)

-- Preview (/mui t): a sample level with gains, a talent point and one unlock, until the preview ends
ns.LevelUpDemo = {
    Start = function()
        if not Enabled() then return end
        demo = true
        Show(18, {
            health = 52, power = 38, powerName = MANA, talents = 1,
            stats = { { STAT_NAMES[1], 1 }, { STAT_NAMES[2], 2 }, { STAT_NAMES[3], 2 }, { STAT_NAMES[4], 1 }, { STAT_NAMES[5], 1 } },
        }, { { icon = 136243, name = L["Sample dungeon"], sub = L["Dungeon unlocked"] } })
    end,
    Stop = function()
        demo = false
        if frame then frame:Hide() end
    end,
    IsActive = function() return demo end,
}
