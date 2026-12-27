-- Live preview at the top of some settings pages (unit frames, nameplates, tooltip): sample frames
-- drawn the way the current settings make them. Hovering a part shows a thin accent frame and a
-- tooltip; a click jumps to its row (window.JumpTo, Config/Options.lua), like the settings search.
-- Plain frames, textures and font strings only: no unit buttons, no secure templates, no unit
-- watch, nothing protected, so it is safe in combat. Sample values are fixed numbers, never
-- secret values. Built the first time its page shows; redrawn when a row's value changes
-- (UI.SettingChanged, Config/Widgets.lua) and when the page is shown again.
local _, ns = ...
local L = ns.L
local UI = ns.UI

local Preview = {}
ns.SettingsPreview = Preview

local BUILDERS = {} -- page key -> { module, height, build(stage, Part, height) -> update }
-- another file adds its page's preview (Config/GroupSettings.lua)
function Preview.Register(key, def) BUILDERS[key] = def end
local HINT_HEIGHT = 20
local previews = {} -- every preview built so far

-- Is a page row there for this label? Module toggles carry "  <Addon> active" after the label.
local function Matches(itemLabel, label)
    return itemLabel == label or (type(itemLabel) == "string" and itemLabel:sub(1, #label + 2) == label .. "  ")
end
-- the found label and the frame view it belongs to (unit frames: rows of the other frames are in
-- the index without a row; a click switches the page to that frame)
local function FindLabel(page, labels, view)
    for _, label in ipairs(labels) do
        for _, item in ipairs(page.index or {}) do
            if Matches(item.label, label) and (not view or not item.view or item.view == view) then
                return label, item.view
            end
        end
    end
end

-- Shown and all parents up to the stage shown (FontStrings and textures included)
local function IsDrawn(region, stop)
    while region and region ~= stop do
        if not region:IsShown() then return false end
        region = region:GetParent()
    end
    return true
end

local function PartEnter(hit)
    local preview = hit.preview
    preview.highlight:ClearAllPoints()
    preview.highlight:SetAllPoints(hit)
    preview.highlight:Show()
    GameTooltip:SetOwner(hit, "ANCHOR_RIGHT")
    GameTooltip:SetText(hit.name, 1, 1, 1)
    local m = UI.MUTED
    GameTooltip:AddLine(L["Click to jump to its settings."], m[1], m[2], m[3])
    GameTooltip:Show()
end
local function PartLeave(hit)
    hit.preview.highlight:Hide()
    GameTooltip:Hide()
end
local function PartClick(hit)
    PartLeave(hit)
    local window = _G.MeredanUIOptions
    if window and window.JumpTo then window.JumpTo(hit.pageKey, hit.label, hit.view) end
end

local function Build(page, key, def, box)
    local preview = { page = page, key = key, parts = {} }
    local stage = CreateFrame("Frame", nil, box)
    stage:SetAllPoints()
    stage:SetFrameLevel(box:GetFrameLevel() + 1)
    -- hit frames above everything the builders draw (their frames climb a few levels)
    local hits = CreateFrame("Frame", nil, box)
    hits:SetAllPoints()
    hits:SetFrameLevel(stage:GetFrameLevel() + 40)
    local highlight = CreateFrame("Frame", nil, box)
    highlight:SetFrameLevel(hits:GetFrameLevel() + 60)
    local a = UI.ACCENT
    local fill = highlight:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(a[1], a[2], a[3], 0.08)
    for _, edge in ipairs(ns.AddBorder(highlight, false, 1)) do edge:SetVertexColor(a[1], a[2], a[3], 0.95) end
    highlight:Hide()
    preview.highlight = highlight

    -- Part(region, name, labels, pageKey, pad): makes region hoverable and clickable. labels: a
    -- row label or a list (the first one on the page wins); none found on the page: no part.
    -- pageKey: a row on another page (its rows aren't known here; nil label opens just the page).
    -- Later parts lie above earlier ones (small ones after the big bar they sit on).
    local function Part(region, name, labels, pageKey, pad, view)
        if type(labels) ~= "table" then labels = { labels } end
        local label, rowView
        if pageKey and pageKey ~= key then
            label = labels[1]
        else
            label, rowView = FindLabel(page, labels, view)
            if not label then return end
        end
        pad = pad or 2
        local hit = CreateFrame("Button", nil, hits)
        hit:SetPoint("TOPLEFT", region, "TOPLEFT", -pad, pad)
        hit:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", pad, -pad)
        hit:SetFrameLevel(hits:GetFrameLevel() + #preview.parts + 1)
        hit.preview, hit.region, hit.name, hit.label, hit.pageKey = preview, region, name, label, pageKey or key
        hit.view = rowView
        ns.SetScript(hit, "OnEnter", "OnEnter SettingsPreview.lua:106", PartEnter)
        ns.SetScript(hit, "OnLeave", "OnLeave SettingsPreview.lua:107", PartLeave)
        ns.SetScript(hit, "OnClick", "OnClick SettingsPreview.lua:108", PartClick)
        preview.parts[#preview.parts + 1] = hit
        return hit
    end

    local update = def.build(stage, Part, def.muiHeight or def.height)
    stage.muiUpdate = function() preview.Update() end -- a switch inside the preview redraws it
    function preview.Update()
        update()
        -- a part whose region is hidden (setting off) can't be hovered
        for _, hit in ipairs(preview.parts) do hit:SetShown(IsDrawn(hit.region, stage)) end
        if not highlight:IsShown() then return end
        for _, hit in ipairs(preview.parts) do
            if hit:IsShown() and hit:IsMouseOver() then return end
        end
        highlight:Hide()
        local owner = GameTooltip:GetOwner()
        if owner and owner.preview == preview then GameTooltip:Hide() end
    end
    previews[#previews + 1] = preview
    return preview
end

-- A row's value changed: redraw the previews on screen (pages built earlier stay as they are
-- until shown again)
UI.SettingChanged = function()
    for _, preview in ipairs(previews) do
        if preview.row and preview.row:IsVisible() then preview.Update() end
    end
end

-- Called by a page's build right after its title: the preview box (full width above the two
-- columns) and the hint below it. Nothing is drawn until the page shows.
function Preview.Add(page, key)
    local def = BUILDERS[key]
    if not def or (def.module and not ns.ModuleLoaded(def.module)) then return end
    -- def.compact(): only the builder's top bar (e.g. the unit frames switch on General), no frames
    local compact = def.compact and def.compact()
    local height = compact and def.compactHeight or def.height
    def.muiHeight = height
    local row = page:Row(height + (compact and 0 or HINT_HEIGHT))
    row.muiTitle = true -- LayoutColumns keeps title rows full width on top
    local box = CreateFrame("Frame", nil, row)
    box:SetPoint("TOPLEFT")
    box:SetPoint("TOPRIGHT")
    box:SetHeight(height)
    UI.Inset(box)
    local hint = UI.Text(row, 11, "LEFT", UI.MUTED)
    hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -6)
    hint:SetText(L["Click any part to jump to its setting."])
    hint:SetShown(not compact)
    local preview
    local function Draw()
        if not preview then
            preview = Build(page, key, def, box)
            preview.row = row
        end
        preview.Update()
    end
    ns.HookScript(row, "OnShow", "OnShow SettingsPreview.lua:167", Draw)
    -- page:Refresh (page shown again, profile switched); builds too, should OnShow not have fired
    function row:Refresh()
        if self:IsVisible() then Draw() end
    end
    return row
end

-- Shared pieces -------------------------------------------------------------------------

local function Colour(color)
    if color and color.GetRGB then return color:GetRGB() end
    if type(color) == "table" then return color[1], color[2], color[3] end
    return 1, 1, 1
end

-- oUF's colour tables (the base loads oUF; the unit frames module tints them at login)
local function Colors() return ns.oUF and ns.oUF.colors or {} end

-- Bar colour plus the theme's background and the shaded gradient (CreateBar / ShadeBar callbacks)
local function PaintBar(bar, r, g, b)
    bar:SetStatusBarColor(r, g, b)
    if bar.PostUpdateColor then bar:PostUpdateColor() end
end

-- Aura icon like the real rows (ns.StyleAuraButton). data: { texture, time, stacks, dispel type, foreign, band }
local function AuraIcon(parent, size, data)
    local button = CreateFrame("Frame", nil, parent)
    button:SetSize(size, size)
    button.Icon = button:CreateTexture(nil, "BORDER")
    button.Icon:SetAllPoints()
    button.Icon:SetTexture(data[1])
    button.Time = button:CreateFontString(nil, "OVERLAY")
    button.Count = button:CreateFontString(nil, "OVERLAY")
    ns.StyleAuraButton(nil, button, { desaturate = data[5], dispelBand = data[6] and "preview" or nil })
    button.Time:SetText(data[2] or "")
    button.Count:SetText(data[3] and tostring(data[3]) or "")
    local dispel = data[4] and Colors().dispel and Colors().dispel[data[4]]
    if dispel then
        local r, g, b = Colour(dispel)
        for _, edge in ipairs(button.FrameBorder or {}) do edge:SetVertexColor(r, g, b, 1) end
    end
    return button
end

-- Level in the difficulty colour (same-level sage), like the unit frame and nameplate tags
local function LevelColored(level)
    local color = GetCreatureDifficultyColor and GetCreatureDifficultyColor(level)
    if not color then return tostring(level) end
    if QuestDifficultyColors and color == QuestDifficultyColors.difficult then return "|cff8ecbb4" .. level .. "|r" end
    return ("|cff%02x%02x%02x%d|r"):format(color.r * 255, color.g * 255, color.b * 255, level)
end

local function PlayerLevel()
    local level = UnitLevel("player")
    if not ns.Readable(level) or type(level) ~= "number" or level < 1 then return 60 end
    return level
end

-- Sample enemy level: one above yours, within the game's range
local function EnemyLevel()
    local max = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion() or 60
    return math.min(PlayerLevel() + 1, (ns.Readable(max) and max or 60) + 3)
end

local function PlayerName(frameUnit) -- frameUnit: the frame's own name format (unit frames page)
    local name = ns.FormatUnitName and ns.FormatUnitName("player", frameUnit) or UnitName("player")
    if not ns.Readable(name) or type(name) ~= "string" or name == "" then name = UNKNOWNOBJECT or "?" end
    return name
end

local function PlayerClass()
    local _, class = UnitClass("player")
    return ns.Readable(class) and class or "WARRIOR"
end

local SPELL_FIREBALL = 133
local function SpellName(id, fallback)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    return ns.Readable(name) and name or fallback
end
local function SpellIcon(id, fallback)
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return ns.Readable(icon) and icon or fallback
end

-- Unit frames ---------------------------------------------------------------------------
-- Mirrors Style() in MeredanUI_UnitFrames/UnitFrames/UnitFrames.lua for player and target (the
-- real one needs oUF and a unit): shell, shaded bars, Cinzel name above the outer edge, health and
-- power text, cast bar over the health bar with the icon outside, buffs above, debuffs below.
local UF = { health = 28, power = 6, nameSize = 18, healthValueSize = 15, valueSize = 12, platePad = 2,
    auraOffset = 6, gap = 4, nameShare = 0.8, portraitAlpha = 0.35, portraitShift = 0.36 }
local UF_GAP = 64 -- between player and target in the preview
local ELITE_ATLAS = "nameplates-icon-elite-gold"

-- the same samples as the test mode (ns.SAMPLE_AURAS, Core/Shared.lua)
local UF_AURAS = {
    player = { buffs = ns.SAMPLE_AURAS.playerBuffs, debuffs = ns.SAMPLE_AURAS.playerDebuffs },
    target = { buffs = ns.SAMPLE_AURAS.enemyBuffs, debuffs = ns.SAMPLE_AURAS.enemyDebuffs },
}

-- Icon size at which count icons with 4 px gaps fill width, and the inset that centres the rest
local function FitIcons(count, width)
    local px = ns.PixelSize()
    local totalPx = math.floor(width / px + 0.5)
    local sizePx = math.floor((totalPx - (count - 1) * 4) / count)
    local restPx = totalPx - count * sizePx - (count - 1) * 4
    return sizePx * px, math.floor(restPx / 2) * px
end

local function AuraRow(parent, list)
    local row = { icons = {}, list = list }
    row.holder = CreateFrame("Frame", nil, parent)
    for i, data in ipairs(list) do row.icons[i] = AuraIcon(parent, 24, data) end
    return row
end

-- One row starting inside (far edge), growing outward; up to count icons
local function PlaceAuraRow(row, u, size, inset, count, above, y, skip)
    local far, near, dir = u.far, u.near, u.dir
    local vertical, edge = above and "BOTTOM" or "TOP", above and "TOP" or "BOTTOM"
    local step = size + 4 * ns.PixelSize()
    local shown, first, last = 0, nil, nil
    for i, icon in ipairs(row.icons) do
        icon:Hide()
        if shown < count and not (skip and skip(row.list[i])) then
            icon:SetSize(size, size)
            icon:ClearAllPoints()
            icon:SetPoint(vertical .. far, u.frame, edge .. far, -(inset + shown * step) * dir, y)
            icon:Show()
            shown = shown + 1
            first, last = first or icon, icon
        end
    end
    row.holder:ClearAllPoints()
    row.holder:SetShown(first ~= nil)
    if first then
        row.holder:SetPoint("TOP" .. far, first, "TOP" .. far)
        row.holder:SetPoint("BOTTOM" .. near, last, "BOTTOM" .. near)
    end
end

local function UnitSample(stage, unit)
    local mirrored = unit == "target"
    local u = { unit = unit, mirrored = mirrored }
    u.near, u.far, u.dir = mirrored and "RIGHT" or "LEFT", mirrored and "LEFT" or "RIGHT", mirrored and -1 or 1
    local px = ns.PixelSize()
    local f = CreateFrame("Frame", nil, stage)
    u.frame = f
    local power = ns.Snap(UF.power)
    -- one shell around health and resource bar (resource right below, 1 px black seam)
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT")
    body:SetPoint("BOTTOMRIGHT", 0, -(px + power))
    u.plateOut = ns.AddDeepShell(body, ns.Snap(UF.platePad))

    local health = ns.CreateBar(f, ns.Snap(UF.health))
    health:SetAllPoints()
    health:SetReverseFill(mirrored)
    health:SetMinMaxValues(0, 1)
    health.isHealth = true
    if ns.ShadeBar then ns.ShadeBar(health, mirrored) end
    u.health = health

    -- portrait over the filled part only, faint (the real one is a 3D model; a model would not clip
    -- inside the scrolling settings page)
    local clip = CreateFrame("Frame", nil, f)
    clip:SetFrameLevel(health:GetFrameLevel() + 1)
    clip:SetClipsChildren(true)
    local fill = health:GetStatusBarTexture()
    if mirrored then
        clip:SetPoint("TOPLEFT", fill, "TOPLEFT")
        clip:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT")
    else
        clip:SetPoint("TOPLEFT", health, "TOPLEFT")
        clip:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
    end
    local portrait = clip:CreateTexture(nil, "ARTWORK")
    portrait:SetAlpha(UF.portraitAlpha)
    portrait:SetTexCoord(0.12, 0.88, 0.12, 0.88)
    if mirrored then
        if portrait:SetTexture("Interface\\Icons\\INV_Misc_Bandana_03") == false then portrait:SetTexture(134400) end
    elseif SetPortraitTexture then
        SetPortraitTexture(portrait, "player")
    end
    -- hover spot: the bar-high middle of the portrait (the texture itself is larger than the bar)
    local spot = CreateFrame("Frame", nil, clip)
    u.portrait, u.portraitClip, u.portraitSpot = portrait, clip, spot

    local texts = CreateFrame("Frame", nil, f)
    texts:SetAllPoints()
    texts:SetFrameLevel(health:GetFrameLevel() + 5)

    local seam = f:CreateTexture(nil, "BORDER")
    seam:SetColorTexture(0, 0, 0, 1)
    seam:SetPoint("TOPLEFT", f, "BOTTOMLEFT")
    seam:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT")
    seam:SetHeight(px)
    u.seam = seam
    local powerBar = ns.CreateBar(f, power)
    powerBar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -px)
    powerBar:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -px)
    powerBar:SetReverseFill(mirrored)
    powerBar:SetMinMaxValues(0, 1)
    if ns.ShadeBar then ns.ShadeBar(powerBar, mirrored) end
    u.power = powerBar

    local healthText = ns.CreateText(texts, ns.Snap(UF.healthValueSize), u.far, "OUTLINE")
    healthText:SetPoint(u.far, f, u.far, -6 * u.dir, 0)
    u.healthText = healthText
    local powerText = ns.CreateText(texts, ns.Snap(UF.valueSize), u.near, "OUTLINE")
    powerText:SetPoint(u.near, f, u.near, 6 * u.dir, 0)
    u.powerText = powerText

    -- target: casting, uninterruptible look off (turquoise = interruptible)
    if mirrored then
        local step = ns.Snap(UF.gap) + 2 * ns.BORDER_PIXELS * px
        local castbar = ns.CreateCastbar(f, ns.Snap(UF.health), true, true, step + 2 * u.plateOut)
        castbar:SetAllPoints(f)
        castbar:SetFrameLevel(texts:GetFrameLevel() + 1)
        castbar:SetMinMaxValues(0, 1)
        castbar:SetValue(0.6)
        if castbar.Shield then castbar.Shield:SetAlpha(0) end
        castbar.Text:SetText(SpellName(SPELL_FIREBALL, L["Test Spell"]))
        castbar.Time:SetText("1.4")
        castbar.Icon:SetTexture(SpellIcon(SPELL_FIREBALL, 135812))
        u.castbar = castbar
        -- execute line: drawn over the cast so the preview shows it while casting
        local execute = castbar:CreateTexture(nil, "OVERLAY", nil, 3)
        execute:SetColorTexture(1, 1, 1, 0.8)
        execute:SetWidth(2 * px)
        u.execute = execute
    end

    local top = CreateFrame("Frame", nil, f)
    top:SetAllPoints()
    top:SetFrameLevel(texts:GetFrameLevel() + 8)
    local name = ns.CreateText(top, ns.Snap(UF.nameSize), u.near, nil, "display")
    name:SetShadowOffset(0, -2)
    name:SetShadowColor(0, 0, 0, 0.85)
    u.name = name
    if mirrored then
        local dragon = top:CreateTexture(nil, "OVERLAY")
        dragon:SetAtlas(ELITE_ATLAS)
        u.dragon = dragon
        local level = ns.CreateText(top, ns.Snap(UF.nameSize), "RIGHT", nil, "display")
        level:SetShadowOffset(0, -2)
        level:SetShadowColor(0, 0, 0, 0.85)
        u.level = level
    end

    local auras = UF_AURAS[unit]
    u.buffs, u.debuffs = AuraRow(f, auras.buffs), AuraRow(f, auras.debuffs)
    return u
end

local function UpdateUnitSample(u, width, height)
    local f, px, colors = u.frame, ns.PixelSize(), Colors()
    f:SetSize(width, height)
    local nameSize = ns.Snap(UF.nameSize)
    local out = u.plateOut
    -- health and power, coloured like the theme does it
    local r, g, b
    if u.mirrored then
        r, g, b = Colour(colors.reaction and colors.reaction[2] or { 0.85, 0.1, 0.1 })
    elseif ns.STYLE.classHealth and colors.class and colors.class[PlayerClass()] then
        r, g, b = Colour(colors.class[PlayerClass()])
    else
        r, g, b = Colour(colors.health or ns.HEALTH_COLOR)
    end
    local healthValue, maxHealth = u.mirrored and 0.62 or 0.85, u.mirrored and 2400 or 4200
    u.health:SetValue(healthValue)
    PaintBar(u.health, r, g, b)
    u.seam:SetAlpha(ns.STYLE.lostHealth and 0 or 1)
    local token = "MANA"
    if not u.mirrored then
        local _, playerToken = UnitPowerType("player")
        if ns.Readable(playerToken) and playerToken then token = playerToken end
    end
    local powerValue = u.mirrored and 0.45 or 0.7
    local pr, pg, pb = Colour(colors.power and colors.power[token] or ns.POWER_COLORS.MANA)
    if ns.STYLE.powerClassColor and not u.mirrored and colors.class and colors.class[PlayerClass()] then
        pr, pg, pb = Colour(colors.class[PlayerClass()])
    end
    u.power:SetValue(powerValue)
    PaintBar(u.power, pr, pg, pb)

    -- texts (Health text, Power text, Power text colour): the frame's own value or General's
    local unitKey = u.mirrored and "target" or "player"
    local function Setting(name) return ns.UnitSetting and ns.UnitSetting(name, unitKey) or ns.db[name] end
    local healthString = ns.FormatHealthText and ns.FormatHealthText(AbbreviateNumbers(math.floor(maxHealth * healthValue)),
        AbbreviateNumbers(maxHealth), math.floor(healthValue * 100 + 0.5), unitKey) or nil
    u.healthText:SetText(healthString or "")
    u.healthText:SetShown(healthString ~= nil)
    local powerOn = (Setting("powerText") or "off") ~= "off"
    local maxPower = u.mirrored and 1800 or 3000
    u.powerText:SetText(ns.FormatPowerText and ns.FormatPowerText(AbbreviateNumbers(math.floor(maxPower * powerValue)),
        math.floor(powerValue * 100 + 0.5), unitKey) or "")
    u.powerText:SetShown(powerOn)
    if Setting("powerTextColor") == "power" then
        local c = colors.power and colors.power[token]
        u.powerText:SetTextColor(Colour(c))
    else
        u.powerText:SetTextColor(1, 1, 1)
    end

    -- portrait (3D portrait in the health bar)
    u.portraitClip:SetShown(Setting("barPortrait") and true or false)
    local size = math.max(width * 0.42, height)
    u.portrait:SetSize(size, size)
    u.portrait:ClearAllPoints()
    u.portrait:SetPoint("CENTER", u.health, "CENTER", u.mirrored and width * UF.portraitShift or 0, 0)
    u.portraitSpot:SetSize(height * 1.6, height)
    u.portraitSpot:ClearAllPoints()
    u.portraitSpot:SetPoint("CENTER", u.portrait, "CENTER")

    -- name above the outer edge: player with level below max level, target with level and dragon
    local name = u.name
    name:ClearAllPoints()
    if u.mirrored then
        local anchorX, anchorY = out, out + 4 * px
        local dragonSize = ns.Snap(UF.nameSize + 2)
        u.dragon:SetSize(dragonSize, dragonSize)
        u.dragon:ClearAllPoints()
        u.dragon:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", anchorX, anchorY - ns.Snap(2))
        u.level:ClearAllPoints()
        u.level:SetPoint("BOTTOMRIGHT", u.dragon, "BOTTOMLEFT", -ns.Snap(2), ns.Snap(2))
        u.level:SetText(" " .. LevelColored(EnemyLevel()))
        name:SetPoint("BOTTOMRIGHT", u.level, "BOTTOMLEFT", 0, 0)
        name:SetWidth(width * UF.nameShare - ns.Snap(nameSize * 2.6))
        name:SetText(ns.ShortenName(L["Defias Pillager"]:upper(), name))
    else
        name:SetPoint("BOTTOMLEFT", f, "TOPLEFT", -out, out + 4 * px)
        name:SetWidth(width * UF.nameShare)
        local level = PlayerLevel()
        local max = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion()
        local prefix = (ns.Readable(max) and max and level < max) and ("|cff8ecbb4" .. level .. "|r ") or ""
        name:SetText(prefix .. ns.ShortenName(PlayerName("player"):upper(), name))
    end

    -- cast bar icon follows the bar height; execute line where the execute threshold would be
    if u.castbar then
        local iconFrame = u.castbar.Icon:GetParent()
        iconFrame:SetSize(height, height)
        u.execute:ClearAllPoints()
        local offset = -width * 0.2
        u.execute:SetPoint("TOP", u.castbar, "TOPRIGHT", offset, 0)
        u.execute:SetPoint("BOTTOM", u.castbar, "BOTTOMRIGHT", offset, 0)
        u.execute:SetShown(ns.db.executeLine ~= false)
    end

    -- aura rows: buffs and debuffs each with their own count (settings, or what fits), flush with the frame
    local key = u.mirrored and "Target" or "Player"
    local buffCount = math.max(ns.AuraCountFor and ns.AuraCountFor(key, "Buffs") or 7, 1)
    local debuffCount = math.max(ns.AuraCountFor and ns.AuraCountFor(key, "Debuffs") or 7, 1)
    local buffSize, buffInset = FitIcons(buffCount, width)
    local debuffSize, debuffInset = FitIcons(debuffCount, width)
    local above = out + nameSize + 6 + ns.Snap(UF.auraOffset)
    local below = px + ns.Snap(UF.power) + out + ns.Snap(UF.auraOffset)
    local ownOnly = u.mirrored and ns.db.auraOwnTarget ~= false
    PlaceAuraRow(u.buffs, u, buffSize, buffInset, buffCount, true, above)
    PlaceAuraRow(u.debuffs, u, debuffSize, debuffInset, debuffCount, false, -below, function(data) return ownOnly and data[5] end)
    return above + buffSize, below + debuffSize
end

-- Target of target, focus, boss and battleground: slim frames like the real ones (SmallStyle /
-- SideStyle in UnitFrames.lua): shaded bar(s) in the deep shell, name and percent inside the bar,
-- one aura row below (ToT: debuffs; side frames: debuffs inside left, up to 3 buffs on the right).
local SLIM_DEBUFFS = ns.SAMPLE_AURAS.enemyDebuffs
local SLIM_BUFFS = ns.SAMPLE_AURAS.sideBuffs
local SLIM_CLASS = { ToT = nil, BG = "ROGUE" } -- bar colour: ToT the player's class, BG an enemy rogue
local function SlimSample(stage)
    local u = { }
    local f = CreateFrame("Frame", nil, stage)
    u.frame = f
    local px = ns.PixelSize()
    u.shellPad = ns.Snap(UF.platePad)
    u.plateOut = ns.AddDeepShell(f, u.shellPad)
    u.health = ns.CreateBar(f, ns.Snap(22))
    u.health:SetPoint("TOPLEFT")
    u.health:SetPoint("TOPRIGHT")
    u.health:SetMinMaxValues(0, 1)
    u.health.isHealth = true
    u.power = ns.CreateBar(f, ns.Snap(4))
    u.power:SetPoint("TOPLEFT", u.health, "BOTTOMLEFT", 0, -px)
    u.power:SetPoint("BOTTOMRIGHT")
    u.power:SetMinMaxValues(0, 1)
    local texts = CreateFrame("Frame", nil, f)
    texts:SetAllPoints(u.health)
    texts:SetFrameLevel(u.health:GetFrameLevel() + 5)
    u.percent = ns.CreateText(texts, 12, "RIGHT", "OUTLINE")
    u.name = ns.CreateText(texts, 12, "LEFT", "OUTLINE")
    u.flag = f:CreateTexture(nil, "OVERLAY")
    if ns.SetIcon then ns.SetIcon(u.flag, "Flag") end
    u.debuffs = AuraRow(f, SLIM_DEBUFFS)
    u.buffs = AuraRow(f, SLIM_BUFFS)
    -- click areas per frame key (only the shown frame's are drawn): debuffs (left) and buffs (right)
    u.rows = {}
    for _, key in ipairs({ "ToT", "Focus", "Boss", "BG" }) do
        u.rows[key] = { debuffs = CreateFrame("Frame", nil, f), buffs = CreateFrame("Frame", nil, f) }
    end
    return u
end
local function UpdateSlim(u, key, stage)
    local m = ns.SlimFrameMetrics and ns.SlimFrameMetrics(key)
    if not m then return end
    local px, colors = ns.PixelSize(), Colors()
    local tot = key == "ToT"
    local f = u.frame
    f:SetSize(m.width, m.health + (m.power > 0 and (px + m.power) or 0))
    u.health:SetHeight(m.health)
    u.health:SetReverseFill(tot) -- target of target sits below the target, mirrored like it
    if ns.ShadeBar then ns.ShadeBar(u.health, tot) end
    u.health:SetValue(tot and 1 or (key == "BG" and 0.48 or 0.62))
    local r, g, b
    local class = tot and PlayerClass() or SLIM_CLASS[key]
    if class and colors.class and colors.class[class] then
        r, g, b = Colour(colors.class[class])
    else
        r, g, b = Colour(colors.reaction and colors.reaction[2] or { 0.85, 0.1, 0.1 })
    end
    PaintBar(u.health, r, g, b)
    u.power:SetShown(m.power > 0)
    if m.power > 0 then
        u.power:SetHeight(m.power)
        u.power:SetValue(0.55)
        PaintBar(u.power, Colour(colors.power and colors.power.MANA or ns.POWER_COLORS.MANA))
    end
    -- texts inside the bar: ToT mirrored (percent left, name right), side frames name left, percent right
    local near, far = tot and "RIGHT" or "LEFT", tot and "LEFT" or "RIGHT"
    local dir = tot and -1 or 1
    ns.SetFont(u.percent, m.valueSize, "OUTLINE")
    ns.SetFont(u.name, m.valueSize, "OUTLINE")
    u.percent:SetJustifyH(far)
    u.name:SetJustifyH(near)
    u.percent:ClearAllPoints()
    u.percent:SetPoint(far, u.health, far, -4 * dir, 0)
    u.name:ClearAllPoints()
    u.name:SetPoint(near, u.health, near, 4 * dir, 0)
    u.name:SetPoint(far, u.percent, near, -4 * dir, 0)
    u.percent:SetText(tot and "100%" or (key == "BG" and "48%" or "62%"))
    u.name:SetText((tot and PlayerName("targettarget")) or (key == "Boss" and "Gnarlpine Ambusher") or (key == "BG" and "Thalor")
        or L["Defias Pillager"])
    -- battleground: the carried flag outside left
    u.flag:SetShown(key == "BG")
    if key == "BG" then
        local size = f:GetHeight()
        u.flag:SetSize(size, size)
        u.flag:ClearAllPoints()
        u.flag:SetPoint("RIGHT", f, "LEFT", -(ns.Snap(4) + 2 * u.plateOut), 0)
    end
    -- aura row below: counts from the settings, the icon size fits debuffs and buffs together
    local side = not tot
    local debuffs = math.max(ns.AuraCountFor and ns.AuraCountFor(key, "Debuffs") or 7, 1)
    local buffs = side and math.min(math.max(ns.AuraCountFor and ns.AuraCountFor(key, "Buffs") or 3, 0), 3) or 0
    local size, inset = FitIcons(debuffs + buffs, m.width)
    local y = -(m.auraOffset + u.plateOut)
    local ownOnly = ns.db["auraOwn" .. key] ~= false
    -- debuffs start inside (left), buffs at the far right growing in
    PlaceAuraRow(u.debuffs, { frame = f, far = "LEFT", near = "RIGHT", dir = -1 }, size, inset, debuffs, false, y,
        function(data) return ownOnly and data[5] end)
    PlaceAuraRow(u.buffs, { frame = f, far = "RIGHT", near = "LEFT", dir = 1 }, size, inset, buffs, false, y)
    local step = size + 4 * px
    for rowKey, areas in pairs(u.rows) do
        local on = rowKey == key
        areas.debuffs:SetShown(on)
        areas.debuffs:ClearAllPoints()
        areas.debuffs:SetPoint("TOPLEFT", f, "BOTTOMLEFT", inset, y)
        areas.debuffs:SetSize(math.max(debuffs * step - 4 * px, 1), size)
        areas.buffs:SetShown(on and buffs > 0)
        areas.buffs:ClearAllPoints()
        areas.buffs:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -inset, y)
        areas.buffs:SetSize(math.max(buffs * step - 4 * px, 1), size)
    end
    -- centred in the box below the switch
    f:ClearAllPoints()
    f:SetPoint("CENTER", stage, "CENTER", 0, (-y + size) / 2 - 12)
end

-- The unit frame preview's switch: player & target, or one of the other frames
local UNIT_VIEWS = {
    { key = "General", label = "General" },
    { key = "Player", label = "Player" },
    { key = "Target", label = "Target" },
    { key = "ToT", label = "Target of target" },
    { key = "Focus", label = "Focus" },
    { key = "Boss", label = "Boss frames" },
    { key = "BG", label = "Battleground" },
}
local unitView = "General"
-- the frame the unit frames page shows (its settings below follow it, Config/Options.lua)
function Preview.UnitView() return unitView end
function Preview.SetUnitView(view) unitView = view end

BUILDERS.unitframes = {
    module = "UnitFrames", height = 226, -- room for the player's extras (cast bar, swing, threat)
    -- General has no frame of its own: just the switch
    compact = function() return unitView == "General" end, compactHeight = 38,
    build = function(stage, Part, boxHeight)
        local player, target = UnitSample(stage, "player"), UnitSample(stage, "target")
        local single = SlimSample(stage)
        -- switch at the top left, above the click layer
        local switch = CreateFrame("Frame", nil, stage)
        switch:SetFrameLevel(stage:GetFrameLevel() + 120)
        switch:SetPoint("TOPLEFT", 8, -8)
        switch:SetSize(1, 22)
        local buttons, previous = {}, nil
        for _, view in ipairs(UNIT_VIEWS) do
            local b = CreateFrame("Button", nil, switch)
            b:SetHeight(22)
            b.bg = UI.Box(b)
            b.text = UI.Text(b, 11, "CENTER")
            b.text:SetPoint("CENTER", 0, -1)
            b.text:SetText(L[view.label])
            b:SetWidth(math.ceil(b.text:GetUnboundedStringWidth()) + 20)
            if previous then b:SetPoint("LEFT", previous, "RIGHT", 4, 0) else b:SetPoint("LEFT") end
            b.view = view.key
            ns.SetScript(b, "OnClick", "OnClick SettingsPreview.lua:UnitView", function()
                if unitView == view.key then return end
                unitView = view.key
                -- the page below shows the chosen frame's settings: it is built again
                if Preview.onUnitView then Preview.onUnitView() elseif stage.muiUpdate then stage.muiUpdate() end
            end)
            buttons[#buttons + 1] = b
            previous = b
        end
        -- big parts first: the small ones on top of them stay reachable
        for _, u in ipairs({ player, target }) do
            local view = u.unit == "player" and "Player" or "Target"
            local auraLabel = L["Per row"]
            -- every part leads to the row on this frame's own tab (General only holds the defaults)
            Part(u.health, L["Health bar"], L["Health text"], nil, nil, view)
            Part(u.power, L["Power bar"], L["Power text"], nil, nil, view)
            Part(u.portraitSpot, L["Portrait"], L["3D portrait"], nil, nil, view)
            Part(u.healthText, L["Health text"], L["Health text"], nil, nil, view)
            Part(u.powerText, L["Power text"], L["Power text"], nil, nil, view)
            if ns.IS_FOREVER then Part(u.name, L["Name"], L["Name"], nil, nil, view) end -- name formats: Forever only
            Part(u.buffs.holder, L["Buffs"], auraLabel, nil, nil, view)
            Part(u.debuffs.holder, L["Debuffs"], auraLabel, nil, nil, view)
        end
        -- the target's cast bar has no settings of its own: not clickable
        Part(target.execute, L["Execute line"], L["Execute line"], nil, 3, "Target")
        -- Player tab: what belongs to you besides the frame - own cast bar (in the frame or above the
        -- action bars), class reagents next to the frame, swing timer and threat bar (below the main bar)
        local extras = {}
        extras.cast = ns.CreateCastbar(stage, ns.Snap(18), false, false, ns.Snap(6))
        extras.cast:SetMinMaxValues(0, 1)
        extras.cast:SetValue(0.55)
        if extras.cast.Shield then extras.cast.Shield:SetAlpha(0) end
        extras.cast.Text:SetText(SpellName(8690, L["Test Spell"]))
        extras.cast.Time:SetText("4.2")
        extras.cast.Icon:SetTexture(SpellIcon(8690, 134414))
        extras.castIcon = extras.cast.Icon:GetParent()
        extras.reagents = CreateFrame("Frame", nil, stage)
        extras.cells = {}
        local _, myClass = UnitClass("player")
        for i, reagent in ipairs(ns.CLASS_REAGENTS and ns.CLASS_REAGENTS[myClass] or {}) do
            local cell = CreateFrame("Frame", nil, extras.reagents)
            cell:SetSize(ns.Snap(16) + 30, ns.Snap(16))
            cell:SetPoint("TOPLEFT", 0, -(i - 1) * (ns.Snap(16) + ns.Snap(4)))
            local icon = cell:CreateTexture(nil, "ARTWORK")
            icon:SetSize(ns.Snap(16), ns.Snap(16))
            icon:SetPoint("LEFT")
            local itemIcon = reagent.item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(reagent.item)
            icon:SetTexture(ns.Readable(itemIcon) and itemIcon or 132382) -- arrows for ammunition
            local text = ns.CreateText(cell, 13, "LEFT", "OUTLINE")
            text:SetPoint("LEFT", icon, "RIGHT", 4, 0)
            text:SetText(reagent.ammo and "1200" or tostring(12 + i * 3))
            extras.cells[i] = cell
        end
        extras.reagents:SetSize(ns.Snap(16) + 30, math.max(#extras.cells * (ns.Snap(16) + ns.Snap(4)) - ns.Snap(4), 1))
        extras.swing = ns.CreateBar(stage, ns.Snap(4))
        extras.swing:SetMinMaxValues(0, 1)
        extras.swing:SetValue(0.6)
        PaintBar(extras.swing, 0.9, 0.9, 0.9)
        extras.threat = ns.CreateBar(stage, ns.Snap(4))
        extras.threat:SetMinMaxValues(0, 1)
        extras.threat:SetValue(0.7)
        PaintBar(extras.threat, 0.95, 0.45, 0.15)
        Part(extras.cast, L["Cast bar"], L["Cast bar"], nil, nil, "Player")
        Part(extras.castIcon, L["Cast bar"], L["Cast bar"], nil, nil, "Player")
        Part(extras.reagents, L["Class reagents"], L["Show class reagents"], nil, nil, "Player")
        Part(extras.swing, L["Swing timer"], L["Show swing timer"], nil, 3, "Player")
        Part(extras.threat, L["Threat bar"], L["Threat bar"], nil, 3, "Player")
        -- the slim frames' bar: boss size on the boss page, the others grow with player and target
        Part(single.health, L["Health bar"], unitView == "Boss" and L["Size of boss frames"] or L["Size of player and target"],
            nil, nil, unitView == "Boss" and "Boss" or "General")
        Part(single.name, L["Name"], L["Names"])
        -- one hit per frame for the aura row (the label decides which row lights up)
        for _, view in ipairs(UNIT_VIEWS) do
            local areas = single.rows[view.key]
            if areas then
                Part(areas.debuffs, L["Debuffs"], L["Per row"], nil, nil, view.key)
                Part(areas.buffs, L["Buffs"], L["Per row"], nil, nil, view.key)
            end
        end
        return function()
            for _, b in ipairs(buttons) do
                local on = b.view == unitView
                b.bg:SetColorTexture(unpack(on and UI.HOVER or UI.FIELD))
                b.text:SetTextColor(unpack(on and UI.ACCENT or UI.TEXT))
            end
            if unitView == "General" then
                player.frame:Hide()
                target.frame:Hide()
                single.frame:Hide()
                for _, region in ipairs({ extras.cast, extras.reagents, extras.swing, extras.threat }) do region:Hide() end
                return
            end
            local pair = unitView == "Player" or unitView == "Target"
            local onlyPlayer, onlyTarget = unitView == "Player", unitView == "Target"
            for _, region in ipairs({ extras.cast, extras.reagents, extras.swing, extras.threat }) do region:Hide() end
            player.frame:SetShown(pair and not onlyTarget)
            target.frame:SetShown(pair and not onlyPlayer)
            single.frame:SetShown(not pair)
            if not pair then return UpdateSlim(single, unitView, stage) end
            local width = ns.FrameWidth and ns.FrameWidth() or ns.Snap(235)
            local scale = ns.FRAME_SCALES and ns.FRAME_SCALES[ns.db.frameSize] or 1
            local height = ns.Snap(UF.health * scale)
            local above = UpdateUnitSample(player, width, height)
            local _, below = UpdateUnitSample(target, width, height)
            -- centred in the box below the switch (buff row on top to debuff row at the bottom); General
            -- shows the pair, Player and Target their frame alone
            local SWITCH = 30
            local px = ns.PixelSize()
            local extraHeight = 0
            local castInFrame = not ns.CastbarAboveBars()
            if onlyPlayer then
                -- below the debuff row: cast bar above the action bars (if placed there), swing timer, threat bar
                if not castInFrame then extraHeight = extraHeight + ns.Snap(8) + ns.Snap(18) end
                if ns.IS_FOREVER and ns.db.swingTimer ~= false then extraHeight = extraHeight + ns.Snap(6) + ns.Snap(4) end
                if (ns.db.threatBar or "group") ~= "hidden" then extraHeight = extraHeight + ns.Snap(6) + ns.Snap(4) end
            end
            local top = math.floor((boxHeight - SWITCH - (above + height + below + extraHeight)) / 2 + SWITCH + above + 0.5)
            player.frame:ClearAllPoints()
            target.frame:ClearAllPoints()
            if onlyPlayer then
                player.frame:SetPoint("TOP", stage, "TOP", 0, -top)
            elseif onlyTarget then
                target.frame:SetPoint("TOP", stage, "TOP", 0, -top)
            else
                player.frame:SetPoint("TOPRIGHT", stage, "TOP", -UF_GAP / 2, -top)
                target.frame:SetPoint("TOPLEFT", stage, "TOP", UF_GAP / 2, -top)
            end
            if not onlyPlayer then return end
            -- own cast bar: over the health bar (in the frame) or as its own bar below (above the bars)
            local cast = extras.cast
            cast:ClearAllPoints()
            local y = top + height + below
            if castInFrame then
                cast:SetHeight(height)
                cast:SetAllPoints(player.frame)
                cast:SetFrameLevel(player.frame:GetFrameLevel() + 20)
            else
                y = y + ns.Snap(8)
                cast:SetHeight(ns.Snap(18))
                cast:SetPoint("TOPLEFT", stage, "TOP", -width / 2 + ns.Snap(18) + ns.Snap(6), -y)
                cast:SetPoint("TOPRIGHT", stage, "TOP", width / 2, -y)
                y = y + ns.Snap(18)
            end
            extras.castIcon:SetSize(cast:GetHeight(), cast:GetHeight())
            cast:Show()
            if ns.IS_FOREVER and ns.db.swingTimer ~= false then
                y = y + ns.Snap(6)
                extras.swing:ClearAllPoints()
                extras.swing:SetPoint("TOPLEFT", stage, "TOP", -width / 2, -y)
                extras.swing:SetPoint("TOPRIGHT", stage, "TOP", width / 2, -y)
                extras.swing:Show()
                y = y + ns.Snap(4)
            end
            if (ns.db.threatBar or "group") ~= "hidden" then
                y = y + ns.Snap(6)
                extras.threat:ClearAllPoints()
                extras.threat:SetPoint("TOPLEFT", stage, "TOP", -width / 2, -y)
                extras.threat:SetPoint("TOPRIGHT", stage, "TOP", width / 2, -y)
                extras.threat:Show()
            end
            -- class reagents next to the frame, vertically centred: right of it (clear of its shell), in the
            -- healer layout left of it (the group frames sit to the right)
            if ns.IS_FOREVER and ns.db.ammoCounter ~= false and #extras.cells > 0 then
                extras.reagents:ClearAllPoints()
                if ns.LayoutFlag("healerGroups") then
                    extras.reagents:SetPoint("RIGHT", player.frame, "LEFT", -(ns.Snap(8) + ns.Snap(UF.platePad) + 3 * px), 0)
                else
                    extras.reagents:SetPoint("LEFT", player.frame, "RIGHT", ns.Snap(8) + ns.Snap(UF.platePad) + 3 * px, 0)
                end
                extras.reagents:Show()
            end
        end
    end,
}

-- Nameplates ----------------------------------------------------------------------------
-- Mirrors Style() and the name row in MeredanUI_Nameplates/NamePlates/NamePlates.lua: one enemy
-- plate as your target (larger, white arrows, accent glow) with level, elite dragon, cast bar,
-- your debuffs, a purgeable buff and crowd control; beside it two friendly names (companion with
-- its owner, NPC with its title) as mUI names draw them.
local NP = { width = 170, health = 20, cast = 16, aura = 22, cc = 28, gap = 2, nameWidth = 130,
    targetScale = 1.15, hostile = { 0.85, 0.1, 0.1 }, castColor = { 0.99, 0.8, 0 } }
local NP_NAME_SIZE = { small = 12, medium = 14, large = 16 } -- "Name size" (friendly names)
local NP_AURAS = {
    debuffs = { { 132302, "18" }, { 136139, "9", 2 } },
    buffs = { { 136075, "20", nil, "Magic", nil, true } },
    cc = { { 136071, "6" } },
}

-- Row of icons from the anchor corner outward; returns a frame spanning them (hover region)
local function PlateAuraRow(parent, list, size, point, relative, relPoint, x, y, grow)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(#list * (size + 2) - 2, size)
    holder:SetPoint(point, relative, relPoint, x, y)
    for i, data in ipairs(list) do
        local icon = AuraIcon(holder, size, data)
        icon:SetPoint(point, holder, point, (i - 1) * (size + 2) * grow, 0)
    end
    return holder
end

local function PlateSample(stage)
    local p = {}
    local px = ns.PixelSize()
    local plate = CreateFrame("Frame", nil, stage)
    plate:SetSize(NP.width, NP.health)
    plate:SetScale(NP.targetScale) -- your target
    p.plate = plate

    local health = ns.CreateBar(plate, ns.Snap(NP.health))
    health:SetSize(ns.Snap(NP.width), ns.Snap(NP.health))
    health:SetPoint("CENTER")
    health:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    health.muiShaded = true
    health:SetMinMaxValues(0, 1)
    health:SetValue(0.72)
    ns.AddDeepShell(health, 0, { shadow = 4, shadowParent = plate })
    p.health = health
    local arrows = CreateFrame("Frame", nil, health)
    arrows:SetAllPoints()
    for _, side in ipairs({ { "RIGHT", "LEFT", -1, -math.pi / 2 }, { "LEFT", "RIGHT", 1, math.pi / 2 } }) do
        local arrow = UI.Icon(arrows, "ChevronDown", NP.health + 8, { 1, 1, 1 })
        arrow:SetPoint(side[1], health, side[2], side[3], 0)
        arrow:SetRotation(side[4])
    end
    local glow = plate:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(ns.MEDIA .. "Glow")
    glow:SetPoint("TOPLEFT", health, "TOPLEFT", -30, 14)
    glow:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 30, -14)
    glow:SetVertexColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 0.7)
    glow:SetBlendMode("ADD")

    local name = ns.CreateText(health, 12, "LEFT", "OUTLINE")
    name:SetTextColor(1, 1, 1)
    p.name = name
    local percent = ns.CreateText(health, 10, "RIGHT", "OUTLINE")
    percent:SetPoint("RIGHT", -4, 0)
    percent:SetText("72%")
    p.percent = percent
    local level = ns.CreateText(health, 10, "RIGHT", "OUTLINE")
    level:SetPoint("RIGHT", health, "RIGHT", -ns.Snap(34), 0)
    level:SetText(LevelColored(EnemyLevel()))
    p.level = level
    local classIcon = health:CreateTexture(nil, "OVERLAY", nil, 6)
    classIcon:SetSize(16, 16)
    classIcon:SetAtlas(ELITE_ATLAS)
    classIcon:SetPoint("LEFT", health, "LEFT", 2, 0)
    p.classIcon = classIcon

    -- cast bar right below: icon left inside the shell, text in the bar, interrupt tick
    local cast = ns.Snap(NP.cast)
    local castbar = ns.CreateBar(plate, cast)
    local castFrame = CreateFrame("Frame", nil, castbar)
    castFrame:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -NP.gap - 6 * px)
    castFrame:SetPoint("TOPRIGHT", health, "BOTTOMRIGHT", 0, -NP.gap - 6 * px)
    castFrame:SetHeight(cast)
    castFrame:SetFrameLevel(castbar:GetFrameLevel() + 2)
    castbar:SetPoint("TOPLEFT", castFrame, "TOPLEFT", cast + px, 0)
    castbar:SetPoint("BOTTOMRIGHT", castFrame, "BOTTOMRIGHT")
    castbar.PostUpdateColor = nil
    castbar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    castbar.muiShaded = true
    castbar:SetStatusBarColor(NP.castColor[1], NP.castColor[2], NP.castColor[3])
    castbar:SetMinMaxValues(0, 1)
    castbar:SetValue(0.55)
    ns.AddDeepShell(castFrame, 0, { shadow = 4, shadowParent = castbar })
    local icon = castFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT")
    icon:SetSize(cast, cast)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetTexture(SpellIcon(SPELL_FIREBALL, 135812))
    local divider = castFrame:CreateTexture(nil, "OVERLAY")
    divider:SetColorTexture(0, 0, 0, 1)
    divider:SetPoint("TOPLEFT", icon, "TOPRIGHT")
    divider:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT")
    divider:SetWidth(px)
    local castText = ns.CreateText(castFrame, 11, "LEFT", "OUTLINE")
    castText:SetPoint("LEFT", castbar, "LEFT", 4, 0)
    castText:SetPoint("RIGHT", castbar, "RIGHT", -32, 0)
    castText:SetText(SpellName(SPELL_FIREBALL, L["Test Spell"]))
    local castTime = ns.CreateText(castFrame, 10, "RIGHT", "OUTLINE")
    castTime:SetPoint("RIGHT", castbar, "RIGHT", -4, 0)
    castTime:SetText("1.2")
    local tick = castFrame:CreateTexture(nil, "OVERLAY", nil, 2)
    tick:SetColorTexture(1, 1, 1, 1)
    tick:SetWidth(2 * px)
    local tickX = (ns.Snap(NP.width) - cast - px) * 0.8
    tick:SetPoint("TOP", castbar, "TOPLEFT", tickX, 2 * px)
    tick:SetPoint("BOTTOM", castbar, "BOTTOMLEFT", tickX, -2 * px)
    p.castFrame = castFrame

    -- auras: your debuffs top left, purgeable buffs top right, crowd control right of the plate
    local auraY = NP.gap + 2 * px
    p.debuffs = PlateAuraRow(plate, NP_AURAS.debuffs, NP.aura, "BOTTOMLEFT", health, "TOPLEFT", 0, auraY, 1)
    p.buffs = PlateAuraRow(plate, NP_AURAS.buffs, NP.aura, "BOTTOMRIGHT", health, "TOPRIGHT", 0, auraY, -1)
    p.cc = PlateAuraRow(plate, NP_AURAS.cc, NP.cc, "LEFT", health, "RIGHT", NP.gap + 2 * px, 0, 1)
    return p
end

-- German genitive like the plates ("Koratals Begleiter"), else "Koratal's pet"
local function PetTitle(owner)
    if ns.LOCALE == "deDE" then
        local ends = owner:lower():match("[sßxz]$") or owner:lower():match("tz$")
        return (ends and (owner .. "'") or (owner .. "s")) .. " " .. L["Companion"]
    end
    return L["%s's pet"]:format(owner)
end

-- Friendly name with a second line (owner or title), centred like friendly plates
local function FriendlySample(parent)
    local s = {}
    s.name = ns.CreateText(parent, 14, "CENTER", "OUTLINE")
    s.name:SetTextColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3])
    s.sub = ns.CreateText(parent, 10, "CENTER", "OUTLINE")
    s.sub:SetTextColor(0.8, 0.8, 0.8)
    s.sub:SetPoint("TOP", s.name, "BOTTOM", 0, -1)
    -- hover spots: hidden with their text (mUI names off, line switched off)
    s.nameSpot = CreateFrame("Frame", nil, parent)
    s.nameSpot:SetAllPoints(s.name)
    s.subSpot = CreateFrame("Frame", nil, parent)
    s.subSpot:SetAllPoints(s.sub)
    return s
end

local function UpdateFriendly(s, size, subline, mui, y)
    ns.SetFont(s.name, size, "OUTLINE")
    s.name:ClearAllPoints()
    s.name:SetPoint("CENTER", s.name:GetParent(), "CENTER", 0, y + (subline and 6 or 0))
    s.sub:SetText(subline or "")
    s.sub:SetShown(subline ~= nil)
    s.nameSpot:SetShown(mui)
    s.subSpot:SetShown(mui and subline ~= nil)
end

BUILDERS.nameplates = {
    module = "Nameplates", height = 112,
    build = function(stage, Part)
        local p = PlateSample(stage)
        p.plate:SetPoint("CENTER", stage, "CENTER", -130 / NP.targetScale, -2 / NP.targetScale)
        local friends = CreateFrame("Frame", nil, stage)
        friends:SetSize(200, 90)
        friends:SetPoint("CENTER", stage, "CENTER", 220, 0)
        local pet, npc = FriendlySample(friends), FriendlySample(friends)
        pet.name:SetText(L["Test Pet"])
        npc.name:SetText(L["Innkeeper Farley"])

        local plateLabels = { L["mUI nameplates"] }
        Part(p.health, L["Health bar"], { L["Enemies"], L["mUI nameplates"] })
        Part(p.castFrame, L["Cast bar"], plateLabels)
        Part(p.debuffs, L["Debuffs"], { L["Only your debuffs"], L["mUI nameplates"] })
        Part(p.buffs, L["Buffs"], { L["All buffs"], L["mUI nameplates"] })
        Part(p.cc, L["Crowd control"], plateLabels)
        Part(p.name, L["Name"], plateLabels)
        Part(p.level, L["Level"], plateLabels)
        Part(p.classIcon, L["Rare and elite symbol"], L["Rare and elite symbol"])
        Part(friends, L["Friendly names"], L["mUI names instead of Blizzard names"], nil, 0)
        Part(pet.nameSpot, L["Name"], L["Name size"])
        Part(pet.subSpot, L["Owner"], L["Owner below companions"])
        Part(npc.nameSpot, L["Name"], L["Name size"])
        Part(npc.subSpot, L["Title"], L["Title below NPC names"])
        return function()
            PaintBar(p.health, NP.hostile[1], NP.hostile[2], NP.hostile[3]) -- theme: empty part
            -- [elite][name] ... [level] [percent], the name shortened to the rest
            local elite = ns.db.plateClassification ~= false
            p.classIcon:SetShown(elite)
            local offset = elite and 20 or 4
            local levelWidth = p.level:GetUnboundedStringWidth() + 4
            p.name:ClearAllPoints()
            p.name:SetPoint("LEFT", p.health, "LEFT", offset, 0)
            local width = NP.nameWidth - (offset - 4) - levelWidth
            p.name:SetWidth(width)
            p.name:SetText(ns.ShortenName(L["Defias Pillager"], p.name, width))

            local mui = ns.db.npMuiNames ~= false
            friends:SetAlpha(mui and 1 or 0.35) -- off: Blizzard's own names instead
            local size = NP_NAME_SIZE[ns.db.npNameSize or "medium"] or 14
            UpdateFriendly(pet, size, ns.db.npPetOwner ~= false and PetTitle(PlayerName():match("^%S+") or PlayerName()) or nil, mui, 20)
            UpdateFriendly(npc, size, ns.db.npNpcTitle ~= false and L["Innkeeper"] or nil, mui, -22)
        end
    end,
}

-- Tooltip -------------------------------------------------------------------------------
-- Mirrors the unit tooltip of MeredanUI_Tooltip/Tooltip/Tooltip.lua (Skin, AddUnitLines,
-- FinishUnitLines) in own frames, never in GameTooltip: your character with class icon, guild,
-- level line, item level, Mythic+ (Retail) and target, then an enemy NPC with elite dragon, target
-- and IDs. Dark box in a thin deep shell, divider with a gem, health bar in a groove.
local TIP = { pad = 12, icon = 32, indent = 42, bar = 8, nameSize = 15, textSize = 12, gap = 18 }
local TIP_MUTED = { 0.6, 0.59, 0.56 }
local TIP_FACTION = { Horde = { 0.9, 0.18, 0.18 }, Alliance = { 0.25, 0.55, 1 } }
local SAMPLE_NPC_ID = 589

local function Hex(r, g, b, text) return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, text) end

local function TipBox(stage)
    local tip = { items = {} }
    local box = CreateFrame("Frame", nil, stage)
    local bg = box:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetColorTexture(ns.OverlayColor())
    ns.AddDeepShell(box, ns.Snap(1), { shadow = 10 })
    for _, edge in ipairs(ns.AddBorder(box, true)) do edge:SetVertexColor(0, 0, 0, 1) end
    tip.box = box
    return tip
end

-- Lines, gaps, divider and bar stack top to bottom in the order they were added
local function TipLine(tip, size, role, indent)
    local line = CreateFrame("Frame", nil, tip.box)
    line.left = ns.CreateText(line, size, "LEFT", nil, role)
    line.left:SetPoint("LEFT")
    line.right = ns.CreateText(line, size, "RIGHT", nil, role)
    line.right:SetPoint("RIGHT")
    line.tipHeight = function() return ns.FontPx(size) + 3 end
    line.tipIndent = indent or 0
    tip.items[#tip.items + 1] = line
    return line
end
local function TipSpace(tip, height)
    local space = CreateFrame("Frame", nil, tip.box)
    space.tipHeight = function() return height end
    tip.items[#tip.items + 1] = space
    return space
end
local function TipDivider(tip)
    local divider = TipSpace(tip, 14)
    local m = ns.Material()
    local faded, full = CreateColor(m.item[1], m.item[2], m.item[3], 0), CreateColor(m.lit[1], m.lit[2], m.lit[3], 1)
    for i = 1, 2 do
        local t = divider:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetHeight(ns.PixelSize())
        if i == 1 then
            t:SetGradient("HORIZONTAL", faded, full)
            t:SetPoint("LEFT")
            t:SetPoint("RIGHT", divider, "CENTER", -ns.Snap(9), 0)
        else
            t:SetGradient("HORIZONTAL", full, faded)
            t:SetPoint("LEFT", divider, "CENTER", ns.Snap(9), 0)
            t:SetPoint("RIGHT")
        end
    end
    UI.Diamond(divider, 5):SetPoint("CENTER")
    return divider
end
local function TipBar(tip)
    local holder = TipSpace(tip, TIP.bar + 4)
    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetPoint("BOTTOMLEFT")
    bar:SetPoint("BOTTOMRIGHT")
    bar:SetHeight(ns.Snap(TIP.bar))
    bar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    bar:SetMinMaxValues(0, 1)
    UI.Groove(bar)
    holder.bar = bar
    return holder
end

-- Places the shown items and sizes the box around the widest line
local function TipLayout(tip)
    local y, width = TIP.pad, 0
    for _, item in ipairs(tip.items) do
        if item:IsShown() then
            local indent = item.tipIndent or 0
            local height = item.tipHeight()
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", tip.box, "TOPLEFT", TIP.pad + indent, -y)
            item:SetPoint("TOPRIGHT", tip.box, "TOPRIGHT", -TIP.pad, -y)
            item:SetHeight(height)
            if item.left then
                local right = item.right:IsShown() and (item.right:GetText() or "") ~= "" and (item.right:GetUnboundedStringWidth() + 16) or 0
                width = math.max(width, indent + item.left:GetUnboundedStringWidth() + right)
            end
            y = y + height
        end
    end
    tip.box:SetSize(math.floor(math.max(width, 150) + 2 * TIP.pad + 0.5), math.floor(y + TIP.pad + 0.5))
end

local function Row(tip, label)
    local line = TipLine(tip, TIP.textSize, "text")
    line.left:SetText(label)
    line.left:SetTextColor(TIP_MUTED[1], TIP_MUTED[2], TIP_MUTED[3])
    line.right:SetTextColor(1, 1, 1)
    return line
end

local function PlayerTip(stage)
    local tip = TipBox(stage)
    local class = PlayerClass()
    local color = C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(class)
    local cr, cg, cb = 1, 1, 1
    if color then cr, cg, cb = color.r, color.g, color.b end
    tip.name = TipLine(tip, TIP.nameSize, "display", TIP.indent)
    tip.name.left:SetTextColor(cr, cg, cb)
    tip.guild = TipLine(tip, TIP.textSize, "text", TIP.indent)
    tip.iconGap = TipSpace(tip, 6)
    tip.level = TipLine(tip, TIP.textSize, "text")
    tip.level.left:SetTextColor(1, 1, 1)
    local race = UnitRace("player")
    local className = UnitClass("player")
    tip.level.left:SetText(("%s %d %s %s"):format(LEVEL or "Level", PlayerLevel(), ns.Readable(race) and race or "",
        Hex(cr, cg, cb, ns.Readable(className) and className or "")))
    local faction, factionName = UnitFactionGroup("player")
    local fc = ns.Readable(faction) and TIP_FACTION[faction]
    if fc and ns.Readable(factionName) and factionName then
        tip.level.right:SetText(factionName)
        tip.level.right:SetTextColor(fc[1], fc[2], fc[3])
    end
    tip.divider = TipDivider(tip)
    tip.ilvl = Row(tip, L["iLvl"])
    local equipped
    if GetAverageItemLevel then equipped = select(2, GetAverageItemLevel()) end
    tip.ilvl.right:SetText(tostring(ns.Readable(equipped) and equipped and equipped > 0 and math.floor(equipped) or 60))
    tip.mythic = Row(tip, L["M+"])
    local score = 2450
    local scoreColor = C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor and C_ChallengeMode.GetDungeonScoreRarityColor(score)
    tip.mythic.right:SetText(scoreColor and scoreColor.WrapTextInColorCode and scoreColor:WrapTextInColorCode(tostring(score)) or tostring(score))
    tip.target = Row(tip, L["Target"])
    local hr, hg, hb = ns.RepColor(2)
    tip.target.right:SetText(Hex(hr, hg, hb, L["Defias Pillager"]))
    tip.bar = TipBar(tip)
    tip.bar.bar:SetStatusBarColor(cr, cg, cb)
    tip.bar.bar:SetValue(1)

    -- class icon in an item frame left of name and guild
    local icon = CreateFrame("Frame", nil, tip.box)
    icon:SetSize(TIP.icon, TIP.icon)
    icon:SetPoint("TOPLEFT", tip.box, "TOPLEFT", TIP.pad, -TIP.pad + 1)
    ns.AddSlotBackground(icon)
    local edges = ns.AddItemFrame(icon, nil, 2)
    local item = ns.Material().item
    for _, edge in ipairs(edges) do edge:SetVertexColor(item[1], item[2], item[3], 1) end
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(icon, icon.tex, nil, 2)
    local atlas = "classicon-" .. class:lower()
    if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)) then atlas = "groupfinder-icon-class-" .. class:lower() end
    icon.tex:SetAtlas(atlas)
    tip.icon = icon
    return tip
end

local function UpdatePlayerTip(tip)
    local on = function(key) return ns.db[key] ~= false end
    local withIcon = on("tooltipClassIcon")
    tip.icon:SetShown(withIcon)
    tip.name.tipIndent = withIcon and TIP.indent or 0
    tip.guild.tipIndent = tip.name.tipIndent
    tip.iconGap:SetShown(withIcon)
    local first = UnitName("player") -- Blizzard's line, not mUI's name format
    tip.name.left:SetText(ns.Readable(first) and first or PlayerName())
    -- guild + rank in the accent colour; without a guild "No guild" only next to the icon
    local guild, rank = GetGuildInfo("player")
    if ns.Readable(guild) and guild and ns.Readable(rank) then
        tip.guild.left:SetText(("<%s> %s"):format(guild, rank or ""))
        tip.guild.left:SetTextColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3])
        tip.guild:Show()
    else
        tip.guild.left:SetText(L["No guild"])
        tip.guild.left:SetTextColor(TIP_MUTED[1], TIP_MUTED[2], TIP_MUTED[3])
        tip.guild:SetShown(withIcon)
    end
    tip.ilvl:SetShown(on("tooltipItemLevel"))
    tip.mythic:SetShown(not ns.IS_FOREVER and on("tooltipMythic"))
    tip.target:SetShown(on("tooltipTarget"))
    tip.divider:SetShown(tip.ilvl:IsShown() or tip.mythic:IsShown() or tip.target:IsShown())
    TipLayout(tip)
end

local function NpcTip(stage)
    local tip = TipBox(stage)
    local hr, hg, hb = ns.RepColor(2)
    tip.name = TipLine(tip, TIP.nameSize, "display")
    tip.name.left:SetText(L["Defias Pillager"])
    tip.name.left:SetTextColor(hr, hg, hb)
    tip.name.right:SetText(CreateAtlasMarkup and CreateAtlasMarkup(ELITE_ATLAS, 20, 20, 0, 2) or "")
    tip.level = TipLine(tip, TIP.textSize, "text")
    tip.level.left:SetTextColor(1, 1, 1)
    tip.level.left:SetText(("%s %s"):format(LEVEL or "Level", LevelColored(EnemyLevel())))
    tip.divider = TipDivider(tip)
    tip.target = Row(tip, L["Target"])
    tip.target.right:SetText("|cffff4040" .. L["You"] .. "|r")
    tip.bar = TipBar(tip)
    tip.bar.bar:SetStatusBarColor(hr, hg, hb)
    tip.bar.bar:SetValue(0.72)
    -- IDs after mUI's lines: a blank line, then label and number
    tip.idGap = TipSpace(tip, 10)
    tip.id = TipLine(tip, TIP.textSize, "text")
    tip.id.left:SetText(L["NPC ID"])
    tip.id.left:SetTextColor(0.6, 0.6, 0.6)
    tip.id.right:SetText(tostring(SAMPLE_NPC_ID))
    tip.id.right:SetTextColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3])
    return tip
end

local function UpdateNpcTip(tip)
    tip.name.right:SetShown(ns.db.tooltipClassification ~= false)
    tip.target:SetShown(ns.db.tooltipTarget ~= false)
    tip.divider:SetShown(tip.target:IsShown())
    local ids = ns.db.tooltipIDs ~= false
    tip.idGap:SetShown(ids)
    tip.id:SetShown(ids)
    TipLayout(tip)
end

BUILDERS.tooltip = {
    module = "Tooltip", height = 196,
    build = function(stage, Part, boxHeight)
        local player, npc = PlayerTip(stage), NpcTip(stage)
        Part(player.box, L["Tooltip"], L["Position"])
        Part(npc.box, L["Tooltip"], L["Position"])
        Part(player.icon, L["Class icon"], L["Class icon"])
        Part(player.ilvl, L["Item level"], L["Item level"])
        Part(player.mythic, L["Mythic+ rating"], L["Mythic+ rating"])
        Part(player.target, L["Target"], L["Target"])
        Part(npc.name.right, L["Rare and elite behind NPC names"], L["Rare and elite behind NPC names"])
        Part(npc.target, L["Target"], L["Target"])
        Part(npc.id, L["Show IDs"], L["Show IDs"])
        return function()
            UpdatePlayerTip(player)
            UpdateNpcTip(npc)
            -- side by side, centred, tops in line
            local total = player.box:GetWidth() + TIP.gap * 2 + npc.box:GetWidth()
            local top = math.floor((boxHeight - math.max(player.box:GetHeight(), npc.box:GetHeight())) / 2 + 0.5)
            player.box:ClearAllPoints()
            player.box:SetPoint("TOPLEFT", stage, "TOP", -math.floor(total / 2 + 0.5), -top)
            npc.box:ClearAllPoints()
            npc.box:SetPoint("TOPLEFT", player.box, "TOPRIGHT", TIP.gap * 2, 0)
        end
    end,
}
