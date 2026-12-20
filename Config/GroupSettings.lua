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
function GS.HotColour(class, index)
    local spells = Get("hotSpells") or {}
    local entry = spells[class .. index]
    if entry and entry.color then return entry.color end
    return index == "marker" and MARKER_COLOUR or HOT_COLOURS[index] or HOT_COLOURS[1]
end
function GS.HotOn(class, index)
    local entry = (Get("hotSpells") or {})[class .. index]
    return not (entry and entry.off)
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

-- Position grid (3 x 3): each spot shows the part on it ("free" if none), the centre is the name.
-- indexLabel: the label search and preview clicks use for this row (the part's name)
local CELL_H, CELL_GAP = 20, 2
local GRID = { { "TL", "T", "TR" }, { "L", "C", "R" }, { "BL", "B", "BR" } }
local function SpotGrid(page, indexLabel, get, set, overlay)
    local row = page:Row(3 * CELL_H + 2 * CELL_GAP)
    local label = UI.Text(row, 12, "LEFT")
    label:SetPoint("TOPLEFT", 0, -4)
    label:SetText(L["Position"])
    local grid = CreateFrame("Frame", nil, row)
    page:ControlLeft(grid, row)
    grid:SetPoint("RIGHT")
    grid:SetHeight(3 * CELL_H + 2 * CELL_GAP)
    local cells = {}
    for r, line in ipairs(GRID) do
        for c, spot in ipairs(line) do
            local b = CreateFrame("Button", nil, grid)
            b.spot = spot
            b.bg = UI.Box(b)
            b.text = UI.Text(b, 10, "CENTER")
            b.text:SetPoint("LEFT", 2, 0)
            b.text:SetPoint("RIGHT", -2, 0)
            b.text:SetWordWrap(false)
            b.r, b.c = r, c
            if spot ~= "C" then
                ns.SetScript(b, "OnClick", "OnClick GroupSettings.lua:Spot", function()
                    set(spot)
                    UI.SettingChanged()
                    page:Refresh()
                end)
            end
            cells[#cells + 1] = b
        end
    end
    ns.HookScript(grid, "OnSizeChanged", "OnSizeChanged GroupSettings.lua:Grid", function(_, width)
        local w = (width - 2 * CELL_GAP) / 3
        for _, b in ipairs(cells) do
            b:ClearAllPoints()
            b:SetSize(w, CELL_H)
            b:SetPoint("TOPLEFT", (b.c - 1) * (w + CELL_GAP), -(b.r - 1) * (CELL_H + CELL_GAP))
        end
    end)
    function row:Refresh()
        local mine = get()
        local overlays = Get("overlays") or {}
        for _, b in ipairs(cells) do
            local spot = b.spot
            local text, color, bg
            if spot == "C" then
                text, color, bg = L["Name"], UI.MUTED, { 0.09, 0.08, 0.07, 1 }
            else
                local part = PartAt(spot)
                if part then
                    text = L[ns.GroupSpots.names[part]]
                elseif not overlay and overlays.crown == spot then text = L["Leader crown"]
                elseif not overlay and overlays.role == spot then text = L["Role"]
                elseif spot == "T" and Get("raidMark") ~= "centre" and Get("raidMarkShow") then text = L["Raid mark"]
                end
                if overlay and (overlay == "crown" and overlays.role == spot or overlay == "role" and overlays.crown == spot) then
                    text = text or L[overlay == "crown" and "Role" or "Leader crown"]
                end
                color = text and UI.TEXT or UI.MUTED
                text = text or L["free"]
                bg = UI.FIELD
            end
            if spot == mine then color, bg = { 0.05, 0.05, 0.04, 1 }, UI.ACCENT end
            b.bg:SetColorTexture(unpack(bg))
            b.text:SetTextColor(unpack(color))
            b.text:SetText(text)
        end
    end
    return page:Indexed(indexLabel, row)
end
GS.SpotGrid = SpotGrid

local function PartSpot(part) return function() return (Get("spots") or {})[part] end end
local function SetPartSpot(part) return function(spot) if ns.SetGroupPartSpot then ns.SetGroupPartSpot(groupKey, part, spot) end end end
local function OverlaySpot(which) return function() return (Get("overlays") or {})[which] end end
local function SetOverlaySpot(which) return function(spot) if ns.SetGroupOverlaySpot then ns.SetGroupOverlaySpot(groupKey, which, spot) end end end
GS.PartSpot, GS.SetPartSpot, GS.OverlaySpot, GS.SetOverlaySpot = PartSpot, SetPartSpot, OverlaySpot, SetOverlaySpot

-- The sections below the page's general rows. helpers: Help(text) from Config/Options.lua
function ns.BuildGroupSettings(page, helpers)
    currentPage = page
    GS.helpers = helpers
    local shown = PartsShown()
    if GS.BuildNameRows then GS.BuildNameRows(page) end
    if shown.hots or shown.marker then
        page:AddHeader(L["HoTs"])
        if shown.hots then SpotGrid(page, L["HoTs"], PartSpot("hots"), SetPartSpot("hots")) end
        if shown.marker then SpotGrid(page, L["Marker"], PartSpot("marker"), SetPartSpot("marker")) end
        if GS.BuildHotRows then GS.BuildHotRows(page) end
    end
    page:AddHeader(L["Debuffs"])
    SpotGrid(page, L["Debuffs"], PartSpot("debuffs"), SetPartSpot("debuffs"))
    if GS.BuildDebuffRows then GS.BuildDebuffRows(page) end
    if GS.BuildSymbolRows then
        GS.BuildSymbolRows(page)
    else
        page:AddHeader(L["Crown & role"])
        SpotGrid(page, L["Leader crown"], OverlaySpot("crown"), SetOverlaySpot("crown"), "crown")
        SpotGrid(page, L["Role"], OverlaySpot("role"), SetOverlaySpot("role"), "role")
        page:AddHeader(L["Missing buff"])
        SpotGrid(page, L["Missing buff"], PartSpot("missing"), SetPartSpot("missing"))
    end
    if GS.BuildBorderRows then GS.BuildBorderRows(page) end
    page:AddHeader(L["Tank cooldowns"])
    SpotGrid(page, L["Tank cooldowns"], PartSpot("tankcd"), SetPartSpot("tankcd"))
    if GS.BuildTankRows then GS.BuildTankRows(page) end
end
