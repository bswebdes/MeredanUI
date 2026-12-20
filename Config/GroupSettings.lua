-- Settings > Group & raid: the group frame sections (positions, name and health, HoTs, debuffs,
-- symbols, borders, tank cooldowns, mana bar) and their preview: one frame at twice the size plus
-- three in real size, with a switch for the group size (5 / 10 / 25 / 40). Every value is stored
-- per group size (ns.GroupSetting, Core/Shared.lua); the switch picks which size the rows edit.
-- Plain frames and textures only (safe in combat), like the other previews.
local _, ns = ...
local L = ns.L
local UI = ns.UI

local GS = {}
ns.GroupSettingsUI = GS

local groupKey = "5" -- the group size the page edits (preview switch)
local currentPage -- the built page (the switch refreshes its rows)
function GS.Key() return groupKey end
local function Get(field) return ns.GroupSetting(groupKey, field) end
local function Put(field, value) ns.SetGroupSetting(groupKey, field, value) end
GS.Get, GS.Put = Get, Put

local SIZES = { "5", "10", "25", "40" }
-- frame size per group size (GroupFrames.lua SIZES: group, raid, raid40)
local FRAME_SIZE = { ["5"] = { 130, 62 }, ["10"] = { 130, 62 }, ["25"] = { 96, 44 }, ["40"] = { 72, 32 } }
-- icon sizes (normal frames, narrow raid frames) and text sizes per size step
local ICON_SIZE = { small = { 12, 10 }, standard = { 16, 12 }, large = { 20, 14 } }
local TEXT_SIZE = { small = 10, standard = 12, large = 14 }
function GS.IconSize(step, narrow) return (ICON_SIZE[step] or ICON_SIZE.standard)[narrow and 2 or 1] end
function GS.TextSize(step) return TEXT_SIZE[step] or TEXT_SIZE.standard end
ns.GroupIconSize, ns.GroupTextSize = GS.IconSize, GS.TextSize

-- HoT colours when a spell has none of its own (spot 1-3, marker)
local HOT_COLOURS = { { 0.36, 0.82, 0.4 }, { 0.95, 0.76, 0.3 }, { 0.45, 0.62, 0.98 } }
local MARKER_COLOUR = { 0.98, 0.94, 0.55 }
function GS.HotColour(class, index, set)
    local spells = (set and set.hotSpells) or Get("hotSpells") or {}
    local entry = spells[class .. index]
    if entry and entry.color then return entry.color end
    return index == "marker" and MARKER_COLOUR or HOT_COLOURS[index] or HOT_COLOURS[1]
end
function GS.HotOn(class, index, set)
    local entry = ((set and set.hotSpells) or Get("hotSpells") or {})[class .. index]
    if entry and entry.off ~= nil then return not entry.off end
    return ns.GroupLayoutDefault("hotsOn") -- untouched: HoTs in the healer layout only, as before

end
ns.GroupHotColour, ns.GroupHotOn = GS.HotColour, GS.HotOn

local function PlayerClass()
    local _, class = UnitClass("player")
    return class or "PRIEST"
end

-- Which part sits on a spot (nil: free); the parts this class has (marker, HoTs) only
local function PartsShown()
    local spells = ns.GroupHealerSpells and ns.GroupHealerSpells[PlayerClass()]
    return {
        missing = true, debuffs = true, tankcd = true,
        hots = spells and spells.hots and #spells.hots > 0 or false,
        marker = spells and spells.marker and true or false,
    }
end
local function PartAt(spot)
    local spots = Get("spots") or {}
    local shown = PartsShown()
    for _, part in ipairs(ns.GroupSpots and ns.GroupSpots.order or {}) do
        if shown[part] and spots[part] == spot then return part end
    end
end

-- Preview ---------------------------------------------------------------------------------------

local SAMPLE = {
    { name = "Brakk", class = "WARRIOR", role = "TANK", hp = 0.92, missing = 416, target = true,
        hots = { 12, 9, 25 }, marker = 24, debuff = { 136071, "Magic" }, tank = 135871, leader = true, mark = 8 },
    { name = "Lunara Sternfall", class = "PRIEST", role = "HEALER", hp = 0.64, missing = 1872, aggro = "red",
        hots = { 8, nil, 21 }, debuff = { 136139, "Curse" }, mana = 0.55, needsBuff = true },
    { name = "Felyra", class = "MAGE", role = "DAMAGER", hp = 1, missing = 0, hots = { 14 }, mana = 0.7,
        boss = { 136113, "Magic" } },
}
local DEBUFF_SAMPLES = { { 136071, "Magic" }, { 136139, "Curse" }, { 136007, "Poison" } }

local function Colour(color)
    if color and color.GetRGB then return color:GetRGB() end
    if type(color) == "table" then return color[1], color[2], color[3] end
    return 1, 1, 1
end

local function IconFrame(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetAllPoints()
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.colour = f:CreateTexture(nil, "OVERLAY")
    f.colour:SetAllPoints()
    f.colour:Hide()
    f.edges = ns.AddBorder(f, true, 1)
    for _, edge in ipairs(f.edges) do edge:SetVertexColor(0, 0, 0, 1) end
    f.time = ns.CreateText(f, 9, "CENTER", "OUTLINE")
    f.time:SetPoint("CENTER", 1, 0)
    return f
end

local function Sample(parent)
    local s = { icons = {} }
    local f = CreateFrame("Frame", nil, parent)
    s.frame = f
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(Colour(ns.STYLE.panelColor))
    ns.AddThinShell(f)
    s.health = ns.CreateBar(f, 10)
    s.health:SetAllPoints()
    s.health:SetMinMaxValues(0, 1)
    s.health.isHealth = true
    if ns.ShadeBar then ns.ShadeBar(s.health, false) end
    s.power = ns.CreateBar(f, ns.Snap(4))
    s.power:SetPoint("BOTTOMLEFT", ns.PixelSize(), ns.PixelSize())
    s.power:SetPoint("BOTTOMRIGHT", -ns.PixelSize(), ns.PixelSize())
    s.power:SetMinMaxValues(0, 1)
    s.power:SetFrameLevel(s.health:GetFrameLevel() + 2)
    local over = CreateFrame("Frame", nil, f)
    over:SetAllPoints()
    over:SetFrameLevel(s.health:GetFrameLevel() + 5)
    s.over = over
    -- overlays below the parts
    s.crown = ns.CreateStatusIcon(over, "Leader", 13, ns.STYLE.leaderColor)
    s.role = over:CreateTexture(nil, "OVERLAY")
    s.role:SetSize(12, 12)
    local parts = CreateFrame("Frame", nil, f)
    parts:SetAllPoints()
    parts:SetFrameLevel(over:GetFrameLevel() + 2)
    s.parts = parts
    s.name = ns.CreateText(over, 12, "CENTER", "OUTLINE")
    s.name:SetWordWrap(false)
    s.healthText = ns.CreateText(over, 12, "CENTER", "OUTLINE")
    s.missingBuff = IconFrame(parts)
    s.missingBuff.tex:SetTexture(C_Spell.GetSpellTexture(1459) or 135932)
    s.marker = IconFrame(parts)
    s.tank = IconFrame(parts)
    s.boss = IconFrame(parts)
    s.mark = parts:CreateTexture(nil, "OVERLAY", nil, 7)
    s.mark:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    s.mark:SetTexCoord(0.75, 1, 0.25, 0.5) -- skull (8)
    -- click areas of whole parts (their icons are placed inside)
    s.areas = {}
    for _, key in ipairs({ "debuffs", "hots", "missing", "marker", "tankcd", "crown", "role", "mark", "name", "health" }) do
        s.areas[key] = CreateFrame("Frame", nil, parts)
    end
    s.border = CreateFrame("Frame", nil, f)
    s.border:SetAllPoints()
    s.border:SetFrameLevel(parts:GetFrameLevel() + 3)
    s.thin = ns.AddBorder(s.border, true, 1)
    s.thick = ns.AddBorder(s.border, true, 2)
    return s
end

local function Icon(s, i)
    s.icons[i] = s.icons[i] or IconFrame(s.parts)
    return s.icons[i]
end

-- place a block of n icons (size, step) at a spot like GroupFrames.lua Layout/PlaceAt
local function SpotPoint(geo, inset, bottomY)
    local dx = (geo[2] == 1 and inset) or (geo[2] == -1 and -inset) or 0
    local dy = (geo[3] == "top" and -inset) or (geo[3] == "bottom" and bottomY) or 0
    return geo[1], dx, dy
end

local function DrawSample(s, data, w, h)
    local G = ns.GroupSpots
    if not G then return end
    local px = ns.PixelSize()
    local f = s.frame
    f:SetSize(w, h)
    local narrow = w < 80
    local colors = ns.oUF and ns.oUF.colors or {}
    local class = RAID_CLASS_COLORS[data.class]
    s.health:SetValue(data.hp)
    local r, g, b = Colour(ns.HEALTH_COLOR)
    if ns.STYLE.classHealth and class then r, g, b = class.r, class.g, class.b end
    s.health:SetStatusBarColor(r, g, b)
    if ns.ColorBarBackground then ns.ColorBarBackground(s.health) end
    -- mana bar: healers, all mana users or off
    local mana = Get("mana")
    local showMana = data.mana and (mana == "all" or (mana == "healers" and data.role == "HEALER"))
    s.power:SetShown(showMana and true or false)
    if showMana then
        s.power:SetValue(data.mana)
        s.power:SetStatusBarColor(Colour(colors.power and colors.power.MANA or ns.POWER_COLORS.MANA))
    end
    local inset = 3
    local bottomY = ns.Snap(4) + 3
    -- name and health text (one line: health replaces the name when hurt; else two lines)
    local format = Get("nameFormat")
    local name = data.name
    local first, last = name:match("^(%S+)%s+(%S+)$")
    if first then
        if format == "first" then name = first
        elseif format == "last" then name = last
        elseif format == "initials" then name = first .. " " .. last:sub(1, 1) .. "." end
    end
    s.name:SetShown(format ~= "off")
    ns.SetFont(s.name, GS.TextSize(Get("nameSize")), "OUTLINE")
    s.name:SetText(name)
    s.name:SetWidth(w - 8)
    if Get("nameColor") == "class" and class then s.name:SetTextColor(class.r, class.g, class.b) else s.name:SetTextColor(1, 1, 1) end
    local mode = Get("healthText")
    local hurt = data.missing > 0
    local text = ""
    if hurt then
        local max = 5200
        local cur = math.floor(max * data.hp)
        if mode == "missing" then text = "-" .. data.missing
        elseif mode == "percent" then text = math.floor(data.hp * 100 + 0.5) .. " %"
        elseif mode == "current" then text = AbbreviateNumbers(cur)
        elseif mode == "currentmax" then text = AbbreviateNumbers(cur) .. " / " .. AbbreviateNumbers(max) end
    end
    ns.SetFont(s.healthText, GS.TextSize(Get("healthSize")), "OUTLINE")
    s.healthText:SetText(text)
    local showHealth = mode ~= "off" and hurt
    s.healthText:SetShown(showHealth)
    s.name:ClearAllPoints()
    s.healthText:ClearAllPoints()
    if Get("healthReplaces") or format == "off" then
        s.name:SetPoint("CENTER", 0, 2)
        s.healthText:SetPoint("CENTER", 0, 2)
        if showHealth then s.name:Hide() end
    elseif showHealth then
        s.name:SetPoint("BOTTOM", f, "CENTER", 0, 3)
        s.healthText:SetPoint("TOP", f, "CENTER", 0, 1)
    else
        s.name:SetPoint("CENTER", 0, 2)
    end
    s.areas.name:SetAllPoints(s.name)
    s.areas.health:SetAllPoints(s.healthText)

    -- parts at their spots
    local spots = Get("spots") or {}
    local shown = PartsShown()
    local spells = ns.GroupHealerSpells and ns.GroupHealerSpells[PlayerClass()]
    local hotSize = GS.IconSize(Get("hotSize"), narrow)
    local debuffSize = GS.IconSize(Get("debuffSize"), narrow)
    local tankSize = GS.IconSize(Get("tankSize"), narrow)
    local step = 2 * px
    local hotCount = 0
    if spells and spells.hots then
        for i = 1, math.min(#spells.hots, 3) do if GS.HotOn(PlayerClass(), i) then hotCount = hotCount + 1 end end
    end
    local debuffCount = Get("debuffCount") or 3
    local isTank = data.role == "TANK"
    local want = {
        missing = (Get("missingBuff") and data.needsBuff) and { 1, 14 } or nil,
        debuffs = { debuffCount, debuffSize },
        hots = shown.hots and hotCount > 0 and { hotCount, hotSize } or nil,
        marker = shown.marker and GS.HotOn(PlayerClass(), "marker") and { 1, hotSize } or nil,
        tankcd = (Get("tankShow") and isTank) and { 1, tankSize } or nil,
    }
    local demand, at = {}, {}
    for _, part in ipairs(G.order) do
        local wv, spot = want[part], spots[part]
        if wv and spot and G.geo[spot] then
            demand[spot] = wv[1] * (wv[2] + step) - step
            at[part] = spot
        end
    end
    local inner = w - 2 * inset
    local widths = {}
    for _, row in pairs(G.rows) do
        for spot, width in pairs(G.RowWidths(row, demand, inner, step)) do widths[spot] = width end
    end
    for _, icon in ipairs(s.icons) do icon:Hide() end
    local used = 0
    local function Block(part, list, size, colourFor)
        local spot = at[part]
        local area = s.areas[part]
        if not spot then area:Hide(); return end
        local geo = G.geo[spot]
        local n = math.max(1, math.min(#list, math.floor(((widths[spot] or 0) + step) / (size + step))))
        local point, dx, dy = SpotPoint(geo, inset, bottomY)
        local total = n * (size + step) - step
        for k = 1, n do
            used = used + 1
            local icon = Icon(s, used)
            icon:SetSize(size, size)
            icon:ClearAllPoints()
            local x = (geo[2] == 1 and (k - 1) * (size + step)) or (geo[2] == -1 and -(k - 1) * (size + step))
                or ((k - 1) * (size + step) - (total - size) / 2)
            icon:SetPoint(point, s.frame, point, dx + x, dy)
            local item = list[k]
            icon.tex:SetTexture(item.icon)
            local c = colourFor and colourFor(k)
            icon.colour:SetShown(c ~= nil)
            if c then icon.colour:SetColorTexture(c[1], c[2], c[3], 1) end
            icon.time:SetText(item.time or "")
            ns.SetFont(icon.time, math.max(8, math.floor(size * 0.6)), "OUTLINE")
            for _, edge in ipairs(icon.edges) do
                local dc = item.dispel and Get("debuffColour") and colors.dispel and colors.dispel[item.dispel]
                if dc then edge:SetVertexColor(dc:GetRGB()) else edge:SetVertexColor(0, 0, 0, 1) end
            end
            icon:Show()
        end
        -- click area over the whole block (icons grow left from a right spot)
        area:Show()
        area:ClearAllPoints()
        local first, lastIcon = s.icons[used - n + 1], s.icons[used]
        area:SetPoint("TOPLEFT", geo[2] == -1 and lastIcon or first, "TOPLEFT")
        area:SetPoint("BOTTOMRIGHT", geo[2] == -1 and first or lastIcon, "BOTTOMRIGHT")
    end
    -- debuffs
    local debuffs = {}
    for k = 1, debuffCount do
        local d = DEBUFF_SAMPLES[k]
        if k == 1 and data.debuff then d = data.debuff end
        debuffs[k] = { icon = d[1], dispel = d[2] }
    end
    Block("debuffs", debuffs, debuffSize)
    -- HoTs (icon or colour) and the marker
    local cls = PlayerClass()
    local hotList, hotColours = {}, {}
    if spells and spells.hots then
        for i = 1, math.min(#spells.hots, 3) do
            if GS.HotOn(cls, i) then
                hotList[#hotList + 1] = { icon = C_Spell.GetSpellTexture(spells.hots[i][1]) or 136081, time = data.hots[i] and tostring(data.hots[i]) }
                hotColours[#hotList] = GS.HotColour(cls, i)
            end
        end
    end
    local colourMode = Get("hotStyle") == "colour"
    Block("hots", hotList, hotSize, colourMode and function(k) return hotColours[k] end or nil)
    if spells and spells.marker then
        Block("marker", { { icon = C_Spell.GetSpellTexture(spells.marker[1]) or 135940, time = data.marker and tostring(data.marker) } },
            hotSize, colourMode and function() return GS.HotColour(cls, "marker") end or nil)
    else
        s.areas.marker:Hide()
    end
    Block("missing", { { icon = C_Spell.GetSpellTexture(1459) or 135932 } }, 14)
    Block("tankcd", { { icon = data.tank or 135871, time = "8" } }, tankSize)
    s.missingBuff:Hide()
    s.marker:Hide()
    s.tank:Hide()

    -- boss debuff: centre or next to the debuffs
    local bossSize = math.min(30, ns.Snap(math.floor(h * 0.5)))
    s.boss:SetShown(Get("bossShow") and data.boss ~= nil)
    if data.boss then
        s.boss.tex:SetTexture(data.boss[1])
        for _, edge in ipairs(s.boss.edges) do
            local dc = colors.dispel and colors.dispel[data.boss[2]]
            if dc then edge:SetVertexColor(dc:GetRGB()) end
        end
        s.boss:ClearAllPoints()
        if Get("bossPlace") == "debuffs" and at.debuffs then
            s.boss:SetSize(debuffSize, debuffSize)
            local point, dx, dy = SpotPoint(G.geo[at.debuffs], inset, bottomY)
            s.boss:SetPoint(point, f, point, dx, dy)
        else
            s.boss:SetSize(bossSize, bossSize)
            s.boss:SetPoint("CENTER", f, "CENTER", 0, 0)
        end
    end

    -- overlays (below the parts): crown and role; raid mark on top
    local overlays = Get("overlays") or {}
    s.crown:SetShown(Get("crown") and data.leader or false)
    local point, dx, dy = SpotPoint(G.geo[overlays.crown or "TL"] or G.geo.TL, 2, bottomY)
    s.crown:ClearAllPoints()
    s.crown:SetPoint(point, f, point, dx, dy)
    s.areas.crown:SetAllPoints(s.crown)
    local roleOn = data.role and ns.db[({ TANK = "roleIconTank", HEALER = "roleIconHealer", DAMAGER = "roleIconDamager" })[data.role]]
    if data.role == "DAMAGER" then roleOn = roleOn == true else roleOn = roleOn ~= false end
    s.role:SetShown(roleOn)
    if roleOn then ns.SetIcon(s.role, ({ TANK = "RoleTank", HEALER = "RoleHeal", DAMAGER = "RoleDamage" })[data.role] .. (ns.Icons3D() and "3D" or "")) end
    point, dx, dy = SpotPoint(G.geo[overlays.role or "TR"] or G.geo.TR, 3, bottomY)
    s.role:ClearAllPoints()
    s.role:SetPoint(point, f, point, dx, dy)
    s.areas.role:SetAllPoints(s.role)
    s.mark:SetShown(Get("raidMarkShow") and data.mark ~= nil)
    s.mark:SetSize(16, 16)
    s.mark:ClearAllPoints()
    if Get("raidMark") == "centre" then s.mark:SetPoint("CENTER", f, "CENTER") else s.mark:SetPoint("CENTER", f, "TOP") end
    s.areas.mark:SetAllPoints(s.mark)

    -- borders: target, aggro (red, orange before), else none
    local edges, colour
    if data.target and Get("targetBorder") then
        edges, colour = Get("targetThick") and s.thick or s.thin, Get("targetColor")
    elseif data.aggro and Get("aggro") ~= "off" and (Get("aggro") == "everyone" or data.role ~= "TANK") then
        edges, colour = Get("aggroThick") and s.thick or s.thin, { 0.85, 0.12, 0.12 }
    end
    for _, list in ipairs({ s.thin, s.thick }) do
        for _, edge in ipairs(list) do
            if list == edges then edge:SetVertexColor(colour[1], colour[2], colour[3], 1); edge:Show() else edge:Hide() end
        end
    end
end

local PREVIEW_HEIGHT = 196
ns.SettingsPreview.Register("groupframes", {
    module = "UnitFrames", height = PREVIEW_HEIGHT,
    build = function(stage, Part)
        local big = Sample(stage)
        big.frame:SetScale(2)
        local small = { Sample(stage), Sample(stage), Sample(stage) }
        local caption = UI.Text(stage, 11, "LEFT", UI.MUTED)
        caption:SetPoint("TOPLEFT", 12, -10)
        caption:SetText(L["Preview · 2×"])
        -- group size switch (top right part)
        local switch = CreateFrame("Frame", nil, stage)
        switch:SetFrameLevel(stage:GetFrameLevel() + 120)
        switch:SetSize(1, 22)
        local sizeCaption = UI.Text(stage, 11, "LEFT", UI.MUTED)
        sizeCaption:SetText(L["Group size"])
        local buttons, previous = {}, nil
        for _, key in ipairs(SIZES) do
            local b = CreateFrame("Button", nil, switch)
            b:SetSize(40, 22)
            b.bg = UI.Box(b)
            b.text = UI.Text(b, 11, "CENTER")
            b.text:SetPoint("CENTER", 0, -1)
            b.text:SetText(key)
            if previous then b:SetPoint("LEFT", previous, "RIGHT", 4, 0) else b:SetPoint("LEFT") end
            b.key = key
            ns.SetScript(b, "OnClick", "OnClick GroupSettings.lua:GroupSize", function()
                if groupKey == key then return end
                groupKey = key
                if currentPage and currentPage:IsVisible() then currentPage:Refresh() end
                if stage.muiUpdate then stage.muiUpdate() end
            end)
            buttons[#buttons + 1] = b
            previous = b
        end
        local realCaption = UI.Text(stage, 11, "LEFT", UI.MUTED)
        realCaption:SetText(L["Real size"])
        -- clickable parts on the big frame (labels = the rows they lead to)
        local a = big.areas
        Part(a.name, L["Name"], L["Name"])
        Part(a.health, L["Health text"], L["Health text"])
        Part(a.debuffs, L["Debuffs"], L["Debuffs"])
        Part(a.hots, L["HoTs"], L["HoTs"])
        Part(a.marker, L["Marker"], L["Marker"])
        Part(a.missing, L["Missing buff"], L["Missing buff"])
        Part(a.tankcd, L["Tank cooldowns"], L["Tank cooldowns"])
        Part(big.boss, L["Boss debuff"], L["Boss debuff"])
        Part(a.crown, L["Leader crown"], L["Leader crown"])
        Part(a.role, L["Role"], L["Role"])
        Part(a.mark, L["Raid mark"], L["Raid mark"])
        return function()
            for _, b in ipairs(buttons) do
                local on = b.key == groupKey
                b.bg:SetColorTexture(unpack(on and UI.HOVER or UI.FIELD))
                b.text:SetTextColor(unpack(on and UI.ACCENT or UI.TEXT))
            end
            local size = FRAME_SIZE[groupKey]
            local w, h = ns.Snap(size[1]), ns.Snap(size[2])
            DrawSample(big, SAMPLE[1], w, h)
            big.frame:ClearAllPoints()
            -- big frame left, vertically centred below the caption (scale 2: offsets in its own units)
            big.frame:SetPoint("TOPLEFT", stage, "TOPLEFT", 16 / 2, -(30 + (PREVIEW_HEIGHT - 40 - 2 * h) / 2) / 2)
            local left = 16 + 2 * w + 40
            sizeCaption:ClearAllPoints()
            sizeCaption:SetPoint("TOPLEFT", stage, "TOPLEFT", left, -14)
            switch:ClearAllPoints()
            switch:SetPoint("LEFT", sizeCaption, "RIGHT", 10, 0)
            realCaption:ClearAllPoints()
            realCaption:SetPoint("TOPLEFT", stage, "TOPLEFT", left, -52)
            for i, s in ipairs(small) do
                DrawSample(s, SAMPLE[i], w, h)
                s.frame:ClearAllPoints()
                s.frame:SetPoint("TOPLEFT", stage, "TOPLEFT", left + (i - 1) * (w + 6), -72)
            end
        end
    end,
})

-- Page rows -------------------------------------------------------------------------------------


local function PartSpot(part) return function() return (Get("spots") or {})[part] end end
local function SetPartSpot(part) return function(spot) if ns.SetGroupPartSpot then ns.SetGroupPartSpot(groupKey, part, spot) end end end
local function OverlaySpot(which) return function() return (Get("overlays") or {})[which] end end
local function SetOverlaySpot(which) return function(spot) if ns.SetGroupOverlaySpot then ns.SetGroupOverlaySpot(groupKey, which, spot) end end end
GS.PartSpot, GS.SetPartSpot, GS.OverlaySpot, GS.SetOverlaySpot = PartSpot, SetPartSpot, OverlaySpot, SetOverlaySpot

-- Colour picker (Blizzard's): onChange({ r, g, b }) while picking, the old colour on cancel
local function PickColour(c, onChange)
    local ColorPickerFrame = _G.ColorPickerFrame
    local function Apply()
        local r, g, b = ColorPickerFrame:GetColorRGB()
        onChange({ r, g, b })
    end
    ColorPickerFrame:SetupColorPickerAndShow({
        r = c[1], g = c[2], b = c[3], swatchFunc = Apply,
        cancelFunc = function()
            local r, g, b = ColorPickerFrame:GetPreviousValues()
            onChange({ r, g, b })
        end,
    })
end
GS.PickColour = PickColour

-- A small colour square that opens the picker
local function Swatch(parent, get, set)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    UI.Box(b)
    local fill = b:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    function b:Refresh()
        local c = get()
        fill:SetColorTexture(c[1], c[2], c[3], 1)
    end
    ns.SetScript(b, "OnClick", "OnClick GroupSettings.lua:Swatch", function()
        PickColour(get(), function(c)
            set(c)
            b:Refresh()
            UI.SettingChanged()
        end)
    end)
    return b
end
GS.Swatch = Swatch

-- Sections (as drafted on the canvas): one box per part below the preview. A box holds lines of
-- "label | controls"; choices are switch rows (Thin | Thick), on/off are checkboxes in the line,
-- parts with a spot have the position grid on the left and their lines on the right.
local BOX_BG = { 0.114, 0.106, 0.09, 1 }
local SEG_ON = { 0.227, 0.204, 0.165, 1 }
local PAD_X, PAD_Y, TITLE_H, LINE_H, LINE_GAP = 16, 12, 13, 24, 8
local GRID_W, GRID_CELL_H, GRID_GAP = 220, 24, 2

local function Apply()
    if ns.ApplyGroupSettings then ns.ApplyGroupSettings() end
    UI.SettingChanged()
    if currentPage then currentPage:Refresh() end
end

-- Switch row: items = { { value, label }, ... }
local function Seg(parent, get, set, items)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(LINE_H)
    ns.AddBorder(f)
    local x, buttons = 0, {}
    for _, item in ipairs(items) do
        local b = CreateFrame("Button", nil, f)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        b.text = UI.Text(b, 11, "CENTER")
        b.text:SetPoint("CENTER", 0, 0)
        b.text:SetText(L[item[2]])
        local w = math.ceil(b.text:GetUnboundedStringWidth()) + 24
        b:SetSize(w, LINE_H)
        b:SetPoint("LEFT", x, 0)
        x = x + w
        b.value = item[1]
        ns.SetScript(b, "OnClick", "OnClick GroupSettings.lua:Seg", function()
            set(item[1])
            Apply()
        end)
        buttons[#buttons + 1] = b
    end
    f:SetWidth(x)
    function f:Refresh()
        local current = get()
        for _, b in ipairs(buttons) do
            local on = b.value == current
            b.bg:SetColorTexture(unpack(on and SEG_ON or { 0, 0, 0, 0 }))
            b.text:SetTextColor(unpack(on and UI.TEXT or UI.MUTED))
        end
    end
    return f
end

-- Checkbox with its text, in a line
local function Check(parent, text, get, set)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(LINE_H)
    local box = CreateFrame("Frame", nil, b)
    box:SetSize(14, 14)
    box:SetPoint("LEFT")
    UI.CheckBg(box)
    local fill = UI.CheckFill(box)
    local label = UI.Text(b, 12, "LEFT")
    label:SetPoint("LEFT", box, "RIGHT", 6, 0)
    label:SetText(text)
    b:SetWidth(20 + math.ceil(label:GetUnboundedStringWidth()))
    ns.SetScript(b, "OnClick", "OnClick GroupSettings.lua:Check", function()
        set(not get())
        Apply()
    end)
    function b:Refresh() fill:SetShown(get() and true or false) end
    return b
end

local function Word(parent, text, muted)
    local t = UI.Text(parent, 12, "LEFT", muted and UI.MUTED or nil)
    t:SetText(text)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(math.ceil(t:GetUnboundedStringWidth()), LINE_H)
    t:SetParent(f)
    t:SetPoint("LEFT")
    return f
end

-- Position grid: the part on each spot ("free" if none, the centre is the name; overlay grids
-- show only the parts, free spots stay empty). The chosen spot is filled with the accent.
local GRID = { { "TL", "T", "TR" }, { "L", "C", "R" }, { "BL", "B", "BR" } }
local function Grid(parent, get, set, overlay, width)
    width = width or GRID_W
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 3 * GRID_CELL_H + 2 * GRID_GAP + 6)
    UI.Box(f)
    local w = (width - 6 - 2 * GRID_GAP) / 3
    local cells = {}
    for r, line in ipairs(GRID) do
        for c, spot in ipairs(line) do
            local b = CreateFrame("Button", nil, f)
            b:SetSize(w, GRID_CELL_H)
            b:SetPoint("TOPLEFT", 3 + (c - 1) * (w + GRID_GAP), -3 - (r - 1) * (GRID_CELL_H + GRID_GAP))
            b.bg = b:CreateTexture(nil, "BACKGROUND")
            b.bg:SetAllPoints()
            b.text = UI.Text(b, 10, "CENTER")
            b.text:SetPoint("LEFT", 2, 0)
            b.text:SetPoint("RIGHT", -2, 0)
            b.text:SetWordWrap(false)
            b.spot = spot
            if spot ~= "C" then
                ns.SetScript(b, "OnClick", "OnClick GroupSettings.lua:Grid", function()
                    set(spot)
                    Apply()
                end)
            end
            cells[#cells + 1] = b
        end
    end
    function f:Refresh()
        local mine = get()
        for _, b in ipairs(cells) do
            local spot, text, color, bg = b.spot, nil, UI.TEXT, { 0.227, 0.204, 0.165, 1 }
            if spot == "C" then
                text, color, bg = L["Name"], UI.MUTED, { 0.129, 0.122, 0.102, 1 }
            else
                local part = PartAt(spot)
                if part then text = L[ns.GroupSpots.names[part]] end
                if not text then
                    color, bg = UI.MUTED, { 0.102, 0.094, 0.078, 1 }
                    text = overlay and "" or L["free"]
                end
            end
            if spot == mine then color, bg = { 0.05, 0.05, 0.04, 1 }, UI.ACCENT end
            b.bg:SetColorTexture(unpack(bg))
            b.text:SetTextColor(unpack(color))
            b.text:SetText(text)
        end
    end
    return f
end

-- One box. spec = { title, sub, grid = { get, set, overlay }, lines = { { label, control, ... } } }
-- Controls are functions(parent) -> frame (made below). labelW: width of the line labels.
local function Box(parent, spec, width)
    local box = CreateFrame("Frame", nil, parent)
    box:SetWidth(width)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(BOX_BG))
    local refresh = {}
    local title = UI.Text(box, 13, "LEFT")
    title:SetPoint("TOPLEFT", PAD_X, -PAD_Y)
    title:SetText(spec.title)
    if spec.sub then
        local sub = UI.Text(box, 11, "LEFT", UI.MUTED)
        sub:SetPoint("LEFT", title, "RIGHT", 12, 0)
        sub:SetText(spec.sub)
    end
    local top = PAD_Y + TITLE_H + 10
    local left, height = PAD_X, 0
    if spec.grid then
        local x = PAD_X
        if not spec.grid.noLabel then
            local label = UI.Text(box, 12, "LEFT")
            label:SetPoint("TOPLEFT", PAD_X, -top - 5)
            label:SetWidth(spec.labelW or 70)
            label:SetText(L["Position"])
            x = x + (spec.labelW or 70) + 10
        end
        local grid = Grid(box, spec.grid[1], spec.grid[2], spec.grid.overlay, spec.grid.width)
        grid:SetPoint("TOPLEFT", x, -top)
        refresh[#refresh + 1] = grid
        height = grid:GetHeight()
        if spec.grid.below then left = PAD_X else left = x + grid:GetWidth() + 16 end
        if spec.grid.below then top = top + height + LINE_GAP; height = 0 end
    end
    local y = 0
    for _, line in ipairs(spec.lines or {}) do
        local x = left
        if line.label ~= nil then
            local label = UI.Text(box, 12, "LEFT")
            label:SetPoint("LEFT", box, "TOPLEFT", x, -top - y - LINE_H / 2)
            label:SetWidth(spec.labelW or 70)
            label:SetWordWrap(false)
            label:SetText(line.label)
            x = x + (spec.labelW or 70) + 10
        end
        for _, make in ipairs(line) do
            local control = make(box)
            control:SetPoint("LEFT", box, "TOPLEFT", x, -top - y - LINE_H / 2)
            x = x + control:GetWidth() + (line.gap or 10)
            if control.Refresh then refresh[#refresh + 1] = control end
        end
        y = y + LINE_H + LINE_GAP
    end
    height = math.max(height, y - LINE_GAP)
    box:SetHeight(top + height + PAD_Y)
    function box:Refresh() for _, c in ipairs(refresh) do c:Refresh() end end
    return box
end

-- Control makers
local function S(field, items, set)
    return function(p) return Seg(p, function() return Get(field) end, set or function(v) Put(field, v) end, items) end
end
local function C(text, field)
    return function(p) return Check(p, text, function() return Get(field) end, function(on) Put(field, on) end) end
end
local function W(text, muted) return function(p) return Word(p, text, muted) end end
local SIZES3 = { { "small", "Small" }, { "standard", "Standard" }, { "large", "Large" } }

-- A page row holding one box (or two side by side); indexed under every label in it
local function Section(page, specs, labels)
    local row = page:Row(10)
    row.muiTitle = true -- full width, in page order (LayoutColumns)
    local boxes = {}
    local function Build(width)
        for _, b in ipairs(boxes) do b:Hide() end
        wipe(boxes)
        local gap = 10
        local w = #specs > 1 and math.floor((width - gap * (#specs - 1)) / #specs) or width
        local h = 0
        for i, spec in ipairs(specs) do
            local box = Box(row, spec, w)
            box:SetPoint("TOPLEFT", (i - 1) * (w + gap), 0)
            box:Refresh()
            boxes[i] = box
            h = math.max(h, box:GetHeight())
        end
        for _, box in ipairs(boxes) do box:SetHeight(h) end
        return h
    end
    local h = Build(page:GetWidth() > 1 and page:GetWidth() or 760)
    page.y = page.y - 10 + h
    row:SetHeight(h)
    function row:Refresh() for _, b in ipairs(boxes) do b:Refresh() end end
    for _, label in ipairs(labels) do page:Indexed(label, row) end
    return row
end

-- HoT entries of your class
local function SpellEntry(index)
    local set = ns.GroupLayoutSet(groupKey)
    set.hotSpells = set.hotSpells or {}
    local key = PlayerClass() .. index
    set.hotSpells[key] = set.hotSpells[key] or {}
    return set.hotSpells[key]
end
-- "Spot 1" ... or the marker's spot name
local function HotSpot(index)
    if index == "marker" then
        local at = (Get("spots") or {}).marker
        return L[ns.GroupSpots and ns.GroupSpots.spotNames[at or ""] or ""] or ""
    end
    if not GS.HotOn(PlayerClass(), index) then return "" end
    local k = 0
    for i = 1, index do if GS.HotOn(PlayerClass(), i) then k = k + 1 end end
    return L["Spot %d"]:format(k)
end
-- one HoT line: spot | colour square | spell name | Colour (picker) | on/off
local function HotLine(index, spellID)
    local name = C_Spell.GetSpellName(spellID) or "?"
    local line = { label = "" }
    line[1] = function(p)
        local f = Word(p, "", true)
        local t = f:GetRegions() and select(1, f:GetRegions())
        f:SetWidth(70)
        function f:Refresh() if t then t:SetText(HotSpot(index)) end end
        return f
    end
    line[2] = function(p)
        local sq = CreateFrame("Frame", nil, p)
        sq:SetSize(16, 16)
        local fill = sq:CreateTexture(nil, "ARTWORK")
        fill:SetAllPoints()
        function sq:Refresh()
            local c = GS.HotColour(PlayerClass(), index)
            fill:SetColorTexture(c[1], c[2], c[3], 1)
        end
        return sq
    end
    line[3] = function(p)
        local f = Word(p, name)
        f:SetWidth(math.max(f:GetWidth(), 150))
        return f
    end
    line[4] = function(p)
        local b = UI.Button(p, L["Colour"], function()
            PickColour(GS.HotColour(PlayerClass(), index), function(c)
                SpellEntry(index).color = c
                Apply()
            end)
        end, 70)
        b:SetHeight(LINE_H)
        return b
    end
    line[5] = function(p)
        return Check(p, "", function() return GS.HotOn(PlayerClass(), index) end, function(on)
            SpellEntry(index).off = not on -- stored either way: untouched follows the layout
        end)
    end
    line.label = nil
    return line
end

local TANK_SPELL_IDS = {
    shieldWall = 871, lastStand = 12975, barkskin = 22812, frenziedRegeneration = 22842,
    divineProtection = 498, divineShield = 642,
}
local function RoleCheck(role, text, setting)
    return function(p)
        return Check(p, L[text], function()
            local v = ns.db[setting]
            if role == "DAMAGER" then return v == true end
            return v ~= false
        end, function(on)
            ns.db[setting] = on and true or false
            if ns.RefreshRoleIcons then ns.RefreshRoleIcons() end
        end)
    end
end

-- The sections below the preview. helpers: Help(text) from Config/Options.lua
function ns.BuildGroupSettings(page, helpers)
    currentPage = page
    GS.helpers = helpers
    local shown = PartsShown()

    -- Name, health text (S3)
    Section(page, { {
        title = L["Name"], labelW = 130,
        lines = {
            { label = L["Show"], S("nameFormat", { { "off", "Off" }, { "first", "First name" }, { "last", "Last name" },
                { "initials", "Initials" }, { "full", "Full name" } }) },
            { label = L["Size"], S("nameSize", SIZES3), W(L["Colour"]), S("nameColor", { { "class", "Class" }, { "white", "White" } }) },
        },
    } }, { L["Name"] })
    Section(page, { {
        title = L["Health text"], labelW = 130,
        lines = {
            { label = L["Show"], S("healthText", { { "missing", "Missing (-820)" }, { "percent", "Percent" }, { "current", "Current" },
                { "currentmax", "Current / max" }, { "off", "Off" } }) },
            { label = L["Size"], S("healthSize", SIZES3) },
            { label = L["When hurt"], C(L["Health text replaces the name"], "healthReplaces") },
        },
    } }, { L["Health text"] })

    -- HoTs (H3): position, show as, size, one line per spell
    if shown.hots or shown.marker then
        local lines = {
            { label = L["Show as"], S("hotStyle", { { "icon", "Icon" }, { "colour", "Colour" } }) },
            { label = L["Size"], S("hotSize", SIZES3) },
        }
        local spells = ns.GroupHealerSpells and ns.GroupHealerSpells[PlayerClass()]
        if spells and spells.marker then lines[#lines + 1] = HotLine("marker", spells.marker[1]) end
        for i, ids in ipairs(spells and spells.hots or {}) do
            if i > 3 then break end
            lines[#lines + 1] = HotLine(i, ids[1])
        end
        Section(page, { {
            title = L["HoTs"], labelW = 70,
            grid = { PartSpot(shown.hots and "hots" or "marker"), SetPartSpot(shown.hots and "hots" or "marker") },
            lines = lines,
        } }, { L["HoTs"], L["Marker"] })
    end

    -- Debuffs and boss debuff (S4)
    local function TypeCheck(t)
        return function(p)
            return Check(p, L[t], function() return (Get("debuffTypes") or {})[t] and true or false end, function(on)
                local set = ns.GroupLayoutSet(groupKey)
                set.debuffTypes = set.debuffTypes or {}
                set.debuffTypes[t] = on or nil
            end)
        end
    end
    Section(page, { {
        title = L["Debuffs"], labelW = 70,
        grid = { PartSpot("debuffs"), SetPartSpot("debuffs") },
        lines = {
            { label = L["Show"], S("debuffShow", { { "dispellable", "Only what I can remove" }, { "all", "All debuffs" } }) },
            { label = L["Types"], TypeCheck("Magic"), TypeCheck("Curse"), TypeCheck("Poison"), TypeCheck("Disease") },
            { label = L["Hide long"], C(L["Over 5 minutes (Deserter …)"], "debuffHideLong") },
            { label = L["How many"], S("debuffCount", { { 1, "1" }, { 2, "2" }, { 3, "3" } }), W(L["Size"]), S("debuffSize", SIZES3) },
            { label = L["Border"], function(p)
                return Seg(p, function() return Get("debuffThick") and "thick" or "thin" end,
                    function(v) Put("debuffThick", v == "thick") end, { { "thin", "Thin" }, { "thick", "Thick" } })
            end, C(L["In debuff colour"], "debuffColour") },
        },
    } }, { L["Debuffs"] })
    Section(page, { {
        title = L["Boss debuff"], labelW = 70,
        lines = { { label = L["Show"], S("bossPlace", { { "centre", "In the centre" }, { "debuffs", "With the debuffs" } }) } },
    } }, { L["Boss debuff"] })

    -- Crown & role (S5): two grids side by side; then missing buff and raid mark side by side
    Section(page, { {
        title = L["Crown & role"], sub = L["Can share a spot. Hidden while another part shows there."],
        lines = {
            { function(p)
                local f = CreateFrame("Frame", nil, p)
                f:SetSize(250, 3 * GRID_CELL_H + 2 * GRID_GAP + 6 + 20 + LINE_H + 6)
                local t = UI.Text(f, 12, "LEFT")
                t:SetPoint("TOPLEFT")
                t:SetText(L["Leader crown"])
                local g = Grid(f, OverlaySpot("crown"), SetOverlaySpot("crown"), "crown", 200)
                g:SetPoint("TOPLEFT", 0, -18)
                local c = Check(f, L["Show"], function() return Get("crown") ~= false end, function(on) Put("crown", on) end)
                c:SetPoint("TOPLEFT", g, "BOTTOMLEFT", 0, -4)
                function f:Refresh() g:Refresh() c:Refresh() end
                return f
            end, function(p)
                local f = CreateFrame("Frame", nil, p)
                f:SetSize(250, 3 * GRID_CELL_H + 2 * GRID_GAP + 6 + 20 + LINE_H + 6)
                local t = UI.Text(f, 12, "LEFT")
                t:SetPoint("TOPLEFT")
                t:SetText(L["Role"])
                local g = Grid(f, OverlaySpot("role"), SetOverlaySpot("role"), "role", 200)
                g:SetPoint("TOPLEFT", 0, -18)
                local checks = {}
                local prev
                for _, r in ipairs({ { "TANK", "Tank", "roleIconTank" }, { "HEALER", "Healer", "roleIconHealer" }, { "DAMAGER", "Damage", "roleIconDamager" } }) do
                    local c = RoleCheck(r[1], r[2], r[3])(f)
                    if prev then c:SetPoint("LEFT", prev, "RIGHT", 10, 0) else c:SetPoint("TOPLEFT", g, "BOTTOMLEFT", 0, -4) end
                    prev = c
                    checks[#checks + 1] = c
                end
                function f:Refresh() g:Refresh() for _, c in ipairs(checks) do c:Refresh() end end
                return f
            end, gap = 30 },
        },
    } }, { L["Crown & role"], L["Leader crown"], L["Role"] })
    Section(page, { {
        title = L["Missing buff"], labelW = 70,
        grid = { PartSpot("missing"), SetPartSpot("missing") },
        lines = { { C(L["Show"], "missingBuff") } },
    }, {
        title = L["Raid mark"],
        lines = {
            { C(L["Show"], "raidMarkShow") },
            { W(L["Place"]), S("raidMark", { { "edge", "Top edge" }, { "centre", "Centre" } }) },
        },
    } }, { L["Missing buff"], L["Raid mark"] })

    -- Borders (S6)
    Section(page, { {
        title = L["Borders"], labelW = 70,
        lines = {
            { label = L["Target"], C(L["Show"], "targetBorder"), function(p)
                return Seg(p, function() return Get("targetThick") == false and "thin" or "thick" end,
                    function(v) Put("targetThick", v == "thick") end, { { "thin", "Thin" }, { "thick", "Thick" } })
            end, function(p)
                local sw = Swatch(p, function() return Get("targetColor") or UI.ACCENT end, function(c) Put("targetColor", c) end)
                sw:SetSize(16, 16)
                return sw
            end },
            { label = L["Aggro"], S("aggro", { { "off", "Off" }, { "notTanks", "Not on tanks" }, { "everyone", "Everyone" } }), function(p)
                return Seg(p, function() return Get("aggroThick") == false and "thin" or "thick" end,
                    function(v) Put("aggroThick", v == "thick") end, { { "thin", "Thin" }, { "thick", "Thick" } })
            end },
            { label = "", C(L["Warn before aggro (orange)"], "aggroWarn") },
            { label = L["Mouse over"], C(L["Lighter"], "hoverLighter") },
        },
    } }, { L["Borders"] })

    -- Tank cooldowns and mana bar (S7)
    local spellChecks = {}
    for _, spell in ipairs(ns.GroupTankSpells or {}) do
        spellChecks[#spellChecks + 1] = function(p)
            return Check(p, C_Spell.GetSpellName(TANK_SPELL_IDS[spell.key] or spell.ids[1]) or spell.key,
                function() return (Get("tankSpells") or {})[spell.key] ~= false end,
                function(on)
                    local set = ns.GroupLayoutSet(groupKey)
                    set.tankSpells = set.tankSpells or {}
                    if on then set.tankSpells[spell.key] = nil else set.tankSpells[spell.key] = false end
                end)
        end
    end
    local tankLines = {
        { label = L["Show"], C(L["On"], "tankShow") },
        { label = L["Tank is"], S("tankIs", { { "auto", "Auto" }, { "role", "Role only" } }) },
        { label = L["Size"], S("tankSize", SIZES3) },
    }
    -- spells: three per line
    for i = 1, #spellChecks, 3 do
        local line = { label = i == 1 and L["Spells"] or "" }
        for k = i, math.min(i + 2, #spellChecks) do line[#line + 1] = spellChecks[k] end
        tankLines[#tankLines + 1] = line
    end
    Section(page, { {
        title = L["Tank cooldowns"], labelW = 70,
        grid = { PartSpot("tankcd"), SetPartSpot("tankcd") },
        lines = tankLines,
    } }, { L["Tank cooldowns"] })
    Section(page, { {
        title = L["Mana bar"], labelW = 70,
        lines = { { label = L["Show for"], S("mana", { { "healers", "Healers" }, { "all", "All mana users" }, { "off", "Off" } }) } },
    } }, { L["Mana bar"] })
end
