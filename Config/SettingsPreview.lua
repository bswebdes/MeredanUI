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
local HINT_HEIGHT = 20
local previews = {} -- every preview built so far

-- Is a page row there for this label? Module toggles carry "  <Addon> active" after the label.
local function Matches(itemLabel, label)
    return itemLabel == label or (type(itemLabel) == "string" and itemLabel:sub(1, #label + 2) == label .. "  ")
end
local function FindLabel(page, labels)
    for _, label in ipairs(labels) do
        for _, item in ipairs(page.index or {}) do
            if Matches(item.label, label) then return label end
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
    if window and window.JumpTo then window.JumpTo(hit.pageKey, hit.label) end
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
    local function Part(region, name, labels, pageKey, pad)
        if type(labels) ~= "table" then labels = { labels } end
        local label
        if pageKey and pageKey ~= key then
            label = labels[1]
        else
            label = FindLabel(page, labels)
            if not label then return end
        end
        pad = pad or 2
        local hit = CreateFrame("Button", nil, hits)
        hit:SetPoint("TOPLEFT", region, "TOPLEFT", -pad, pad)
        hit:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", pad, -pad)
        hit:SetFrameLevel(hits:GetFrameLevel() + #preview.parts + 1)
        hit.preview, hit.region, hit.name, hit.label, hit.pageKey = preview, region, name, label, pageKey or key
        ns.SetScript(hit, "OnEnter", "OnEnter SettingsPreview.lua:98", PartEnter)
        ns.SetScript(hit, "OnLeave", "OnLeave SettingsPreview.lua:99", PartLeave)
        ns.SetScript(hit, "OnClick", "OnClick SettingsPreview.lua:100", PartClick)
        preview.parts[#preview.parts + 1] = hit
        return hit
    end

    local update = def.build(stage, Part, def.height)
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
    local row = page:Row(def.height + HINT_HEIGHT)
    row.muiTitle = true -- LayoutColumns keeps title rows full width on top
    local box = CreateFrame("Frame", nil, row)
    box:SetPoint("TOPLEFT")
    box:SetPoint("TOPRIGHT")
    box:SetHeight(def.height)
    UI.Inset(box)
    local hint = UI.Text(row, 11, "LEFT", UI.MUTED)
    hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -6)
    hint:SetText(L["Click any part to jump to its setting."])
    local preview
    local function Draw()
        if not preview then
            preview = Build(page, key, def, box)
            preview.row = row
        end
        preview.Update()
    end
    ns.HookScript(row, "OnShow", "OnShow SettingsPreview.lua:146", Draw)
    -- page:Refresh (page shown again, profile switched)
    function row:Refresh()
        if preview and self:IsVisible() then preview.Update() end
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

local function PlayerName()
    local name = ns.FormatUnitName and ns.FormatUnitName("player") or UnitName("player")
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

-- { texture, time, stacks, dispel type, foreign, band } - like the test mode's samples
local UF_AURAS = {
    player = {
        buffs = { { 132294, "4" }, { 458733, "5" }, { 136114, "7" } },
        debuffs = { { 136139, "12", nil, "Curse", nil, true }, { 136007, "8", 3, "Poison", nil, true } },
    },
    target = {
        buffs = { { 132117, "9", nil, "Enrage", nil, true } },
        debuffs = { { 132302, "18", nil, nil, nil, true }, { 132297, "12", 2, nil, nil, true },
            { 136139, "22", nil, nil, true }, { 136007, "9", 3, nil, true } },
    },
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

    -- texts (Health text, Power text, Power text colour)
    local healthString = ns.FormatHealthText and ns.FormatHealthText(AbbreviateNumbers(math.floor(maxHealth * healthValue)),
        AbbreviateNumbers(maxHealth), math.floor(healthValue * 100 + 0.5)) or nil
    u.healthText:SetText(healthString or "")
    u.healthText:SetShown(healthString ~= nil)
    local powerOn = (ns.db.powerText or "off") ~= "off"
    local maxPower = u.mirrored and 1800 or 3000
    u.powerText:SetText(ns.FormatPowerText and ns.FormatPowerText(AbbreviateNumbers(math.floor(maxPower * powerValue)),
        math.floor(powerValue * 100 + 0.5)) or "")
    u.powerText:SetShown(powerOn)
    if ns.db.powerTextColor == "power" then
        local c = colors.power and colors.power[token]
        u.powerText:SetTextColor(Colour(c))
    else
        u.powerText:SetTextColor(1, 1, 1)
    end

    -- portrait (3D portrait in the health bar)
    u.portraitClip:SetShown(ns.db.barPortrait and true or false)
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
        name:SetText(prefix .. ns.ShortenName(PlayerName():upper(), name))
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

    -- aura rows: count from the Auras tab (or what fits), icons flush with the frame
    local key = u.mirrored and "Target" or "Player"
    local auto = select(2, ns.AuraRowInfo and ns.AuraRowInfo(key)) or 7
    local count = ns.db["auraCount" .. key]
    count = (type(count) == "number" and count >= 1) and math.floor(count) or auto
    local auraSize, inset = FitIcons(count, width)
    local above = out + nameSize + 6 + ns.Snap(UF.auraOffset)
    local below = px + ns.Snap(UF.power) + out + ns.Snap(UF.auraOffset)
    local ownOnly = u.mirrored and ns.db.auraOwnTarget == true
    PlaceAuraRow(u.buffs, u, auraSize, inset, count, true, above)
    PlaceAuraRow(u.debuffs, u, auraSize, inset, count, false, -below, function(data) return ownOnly and data[5] end)
    return above + auraSize, below + auraSize
end

BUILDERS.unitframes = {
    module = "UnitFrames", height = 184,
    build = function(stage, Part, boxHeight)
        local player, target = UnitSample(stage, "player"), UnitSample(stage, "target")
        -- big parts first: the small ones on top of them stay reachable
        for _, u in ipairs({ player, target }) do
            Part(u.health, L["Health bar"], L["Size of player and target"])
            Part(u.power, L["Power bar"], L["Power text"])
            Part(u.portraitSpot, L["Portrait"], L["3D portrait in the health bar"])
            Part(u.healthText, L["Health text"], L["Health text"])
            Part(u.powerText, L["Power text"], L["Power text"])
            Part(u.name, L["Name"], { L["Names"], L["Size of player and target"] })
            Part(u.buffs.holder, L["Buffs"], nil, "unitauras")
            Part(u.debuffs.holder, L["Debuffs"], nil, "unitauras")
        end
        Part(target.castbar, L["Cast bar"], L["Cast bar"])
        Part(target.castbar.Icon, L["Cast bar"], L["Cast bar"])
        Part(target.execute, L["Execute line"], L["Execute line"], nil, 3)
        return function()
            local width = ns.FrameWidth and ns.FrameWidth() or ns.Snap(235)
            local scale = ns.FRAME_SCALES and ns.FRAME_SCALES[ns.db.frameSize] or 1
            local height = ns.Snap(UF.health * scale)
            local above = UpdateUnitSample(player, width, height)
            local _, below = UpdateUnitSample(target, width, height)
            -- the pair centred in the box (buff row on top to debuff row at the bottom)
            local top = math.floor((boxHeight - (above + height + below)) / 2 + above + 0.5)
            player.frame:ClearAllPoints()
            player.frame:SetPoint("TOPRIGHT", stage, "TOP", -UF_GAP / 2, -top)
            target.frame:ClearAllPoints()
            target.frame:SetPoint("TOPLEFT", stage, "TOP", UF_GAP / 2, -top)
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
        Part(p.debuffs, L["Debuffs"], plateLabels)
        Part(p.buffs, L["Buffs"], plateLabels)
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
