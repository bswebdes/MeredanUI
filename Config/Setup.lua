-- Setup wizard: intro (logo, version, "Start setup") -> size -> role -> style (Classic/Comfort)
-- -> bars (not for healers) -> damage meter -> chat + nickname -> second chat window -> other addons (only if found,
-- Core/OtherAddons.lua) -> done (reload).
-- On the right a mini screen built from simple rectangles updates with every choice.
-- Shown once per character on first login (ns.char.setupDone); again via /mui setup or the
-- button in settings (Layouts). Style only sets starting values (Core/Presets.lua).
local _, ns = ...
local L = ns.L
local UI = ns.UI

local WIDTH, HEIGHT = 900, 500
local LEFT_W = 330                     -- column with question and choices
local SHOT_W = WIDTH - LEFT_W - 3 * 22 -- mini screen
local SHOT_H = math.floor(SHOT_W * 9 / 16)

local window, st
local stepIndex = 1


local function SizeItems()
    return {
        { value = "small", label = L["Small"], desc = L["Lots of room for the game world"] },
        { value = "medium", label = L["Medium"], desc = L["Right for most people"] },
        { value = "large", label = L["Large"], desc = L["Easy to read, also from a distance"] },
    }
end

local function RoleItems()
    return {
        { value = "melee", label = L["Melee"], desc = L["Warrior, rogue, enhancement …"] },
        { value = "ranged", label = L["Ranged"], desc = L["Hunter, mage, warlock …"] },
        { value = "tank", label = L["Tank"], desc = L["Threat always in view"] },
        { value = "healer", label = L["Healer"], desc = L["Group in the middle, bars stacked"] },
    }
end

local function StyleItems()
    local items = {}
    for _, style in ipairs(ns.STYLES) do items[#items + 1] = { value = style.id, label = style.name, desc = style.desc } end
    return items
end

local STEPS = {
    { id = "intro" },
    { id = "size", key = "size", title = L["How big should everything be?"],
        text = L["Applies to the whole interface. On big screens rather medium or large."], items = SizeItems },
    -- only on wide screens (a stage that changes nothing is left out, see ns.InterfaceWidthAvailable)
    { id = "width", key = "width", title = L["Interface width"],
        text = L["How wide mUI spreads across your screen. Only on wide screens."],
        skip = function() return not ns.InterfaceWidthAvailable("narrow") end,
        items = function()
            local items = { { value = "standard", label = L["Standard"], desc = L["Up to the screen edges"] } }
            if ns.InterfaceWidthAvailable("wide") then items[#items + 1] = { value = "wide", label = L["Wide"], desc = "21:9" } end
            items[#items + 1] = { value = "narrow", label = L["Narrow"], desc = "16:9" }
            return items
        end },
    { id = "role", key = "role", title = L["What do you mainly play?"],
        text = L["Decides where player, target, group and bars sit."], items = RoleItems },
    { id = "style", key = "style", title = L["How much mUI do you want?"],
        text = L["Only sets the starting values. You can turn every single feature on or off later."], items = StyleItems },
    { id = "extras", extras = true, title = L["Optional extras"],
        text = L["Off in every tier. Tick what you'd like, everything else stays off."] },
    { id = "bars", key = "bars", title = L["Where should the action bars sit?"],
        text = L["Preselected to match the style."], skip = function() return st.role == "healer" end,
        items = function()
            return {
                { value = "stacked", label = L["Stacked"], desc = L["Three rows of 12 at the bottom, like in the old days"] },
                { value = "center", label = L["Centre 2 × 6"], desc = L["Compact main bar in the middle"] },
            }
        end },
    { id = "meter", key = "meter", title = L["Damage meter?"],
        text = L["Shows damage and healing of your group. Top left."],
        skip = function() return ns.OtherAddonFor and ns.OtherAddonFor("meter") ~= nil end, -- asked in "others"
        items = function()
            return { { value = true, label = L["Yes, show it"] }, { value = false, label = L["No, thanks"] } }
        end },
    { id = "chat", key = "chat", title = L["Set up the chat?"], nickname = true,
        text = L["One chat window plus Combat Log, channels in mUI colours. You leave Trade and General chat; join again anytime."],
        items = function()
            return { { value = true, label = L["Yes, the mUI way"] }, { value = false, label = L["No, leave it"] } }
        end },
    { id = "others", others = true, title = L["Other addons found"],
        text = L["These do the same job as a part of mUI. Pick one per row."],
        skip = function() return not (ns.OtherAddonsFound and #ns.OtherAddonsFound() > 0) end },
    { id = "done" },
}

local function ActiveSteps()
    local list = {}
    for _, step in ipairs(STEPS) do
        if not (step.skip and step.skip()) then list[#list + 1] = step end
    end
    return list
end

-- Mini screen -----------------------------------------------------------------------------------
-- A scaled-down copy of the real layout: positions as in Core/Layouts.lua and ActionBars.lua
-- (2-3 rows of 12 at the bottom, two vertical bars on the right, minimap top right ...), real icons
-- from your action bars and buffs, your name in class color. Everything in image pixels,
-- sizes times scale step (Small/Medium/Large).

local els = {}       -- all parts; hidden on each redraw, then reused
local screen         -- canvas
local METER_CLASSES = { "WARRIOR", "MAGE", "HUNTER", "PRIEST", "ROGUE" }

local function ClassColor(class)
    local color = class and RAID_CLASS_COLORS[class]
    if color then return color.r, color.g, color.b end
    return 0.6, 0.6, 0.6
end

-- Get a part, or build it once
local function El(key, build)
    local el = els[key]
    if not el then
        el = build()
        els[key] = el
    end
    return el
end

local function Panel(alpha)
    local frame = CreateFrame("Frame", nil, screen)
    frame.bg = frame:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetAllPoints()
    frame.bg:SetColorTexture(0.03, 0.035, 0.04, alpha or 0.9)
    for _, edge in ipairs(ns.AddBorder(frame)) do edge:SetVertexColor(0, 0, 0, 1) end
    return frame
end

local function Place(frame, x, y, w, h)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", screen, "TOPLEFT", math.floor(x + 0.5), -math.floor(y + 0.5))
    frame:SetSize(math.max(math.floor(w + 0.5), 1), math.max(math.floor(h + 0.5), 1))
    frame:Show()
    return frame
end

local function Tex(frame, layer, r, g, b, a)
    local tex = frame:CreateTexture(nil, layer or "ARTWORK")
    if r then tex:SetColorTexture(r, g, b, a or 1) end
    return tex
end

-- Bar of cols x rows equal cells (deliberately without icons)
local function ActionBar(key, cols, rows, x, y, size, gap)
    local bar = El(key, function()
        local frame = CreateFrame("Frame", nil, screen)
        frame.cells = {}
        for i = 1, cols * rows do
            local cell = CreateFrame("Frame", nil, frame)
            cell.bg = Tex(cell, "BACKGROUND", 0.03, 0.035, 0.04, 0.95)
            cell.bg:SetAllPoints()
            cell.face = Tex(cell, "ARTWORK", 0.2, 0.23, 0.23, 1)
            cell.face:SetPoint("TOPLEFT", 1, -1)
            cell.face:SetPoint("BOTTOMRIGHT", -1, 1)
            frame.cells[i] = cell
        end
        return frame
    end)
    gap = gap or 1
    Place(bar, x, y, cols * size + (cols - 1) * gap, rows * size + (rows - 1) * gap)
    for i, cell in ipairs(bar.cells) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", bar, "TOPLEFT", col * (size + gap), -row * (size + gap))
        cell:SetSize(size, size)
    end
    return bar
end

-- Unit frame: health bar (fill), resource below, name inside the bar
local function UnitFrame(key, x, y, w, h, color, fill, mirrored)
    local frame = El(key, function()
        local f = Panel(0.95)
        f.hp = Tex(f, "ARTWORK")
        f.pw = Tex(f, "ARTWORK", 0.18, 0.44, 0.82)
        return f
    end)
    Place(frame, x, y, w, h)
    local power = math.max(math.floor(h * 0.22), 2)
    frame.hp:ClearAllPoints()
    frame.hp:SetPoint(mirrored and "TOPRIGHT" or "TOPLEFT")
    frame.hp:SetSize(w * fill, h - power - 1)
    frame.hp:SetColorTexture(color[1], color[2], color[3], 1)
    frame.pw:ClearAllPoints()
    frame.pw:SetPoint("BOTTOMLEFT")
    frame.pw:SetPoint("BOTTOMRIGHT")
    frame.pw:SetHeight(power)
    return frame
end

-- thin bar with fill (threat, swing timer, cast bar)
local function Strip(key, x, y, w, h, r, g, b, fill)
    local frame = El(key, function()
        local f = Panel(0.9)
        f.fill = Tex(f, "ARTWORK")
        f.fill:SetPoint("TOPLEFT")
        f.fill:SetPoint("BOTTOMLEFT")
        return f
    end)
    Place(frame, x, y, w, h)
    frame.fill:SetWidth(math.max(w * fill, 1))
    frame.fill:SetColorTexture(r, g, b, 1)
    return frame
end

local function DrawScreen(target)
    screen = target
    for _, el in pairs(els) do el:Hide() end
    -- Dimensions as in game (UIParent ~1920 x 1080 units), scaled down to the image
    local W, H = SHOT_W, SHOT_H
    local k = H / 1080
    local function U(v) return v * k end
    local s = ({ small = 0.85, medium = 1, large = 1.15 })[st.size] or 1
    local comfort = st.style ~= "essentials"
    local healer = st.role == "healer"
    local stacked = healer or st.bars == "stacked"
    local cx, cy = W / 2, H / 2
    local margin = U(25)
    local _, myClass = UnitClass("player")
    local hpColor = comfort and { ClassColor(myClass) } or { 0.25, 0.64, 0.3 }

    -- Bottom bars (ActionBars.lua): extra bars 36, main bar 42, spacing 4
    local b, gap = U(36 * s), math.max(U(4), 1)
    local rowW = 12 * b + 11 * gap
    local shiftY = H - margin - b
    ActionBar("shift", 12, 1, cx - rowW / 2, shiftY, b, gap)
    ActionBar("alt", 12, 1, cx - rowW / 2, shiftY - b - gap, b, gap)
    local bottomTop = shiftY - b - gap
    if stacked then
        ActionBar("main12", 12, 1, cx - rowW / 2, bottomTop - b - gap, b, gap)
        bottomTop = bottomTop - b - gap
    end
    -- right: two vertical bars at the edge, vertically centered
    local colH = 12 * b + 11 * gap
    ActionBar("right", 1, 12, W - margin - b, cy - colH / 2, b, gap)
    ActionBar("inner", 1, 12, W - margin - 2 * b - gap, cy - colH / 2, b, gap)
    -- large cast bar above the bottom bars (ranged, healer)
    if st.role == "ranged" or healer then
        local castH = U(32 * s)
        Strip("cast", cx - rowW / 2, bottomTop - U(6) - castH, rowW, castH, 0.85, 0.7, 0.3, 0.55)
        bottomTop = bottomTop - U(6) - castH
    end

    -- Player / target (UnitFrames.lua): inner edge 260 from center, top edge 200 below center
    local uw, uh = U(270 * s), U(40 * s)
    local inner, unitTop = U(260), cy + U(200)
    if healer then
        -- Healer (Core/Layouts.lua HealerGeometry): group centered above the cast bar,
        -- player and target top-aligned beside it
        local cols, rows = 5, 4
        local fw, fh, fgap = U(107), U(61), U(4)
        local gridW, gridH = cols * fw + (cols - 1) * fgap, rows * fh + (rows - 1) * fgap
        local gy = bottomTop - U(10) - gridH
        for i = 1, cols * rows do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            local class = METER_CLASSES[(i - 1) % #METER_CLASSES + 1]
            UnitFrame("hgroup" .. i, cx - gridW / 2 + col * (fw + fgap), gy + row * (fh + fgap), fw, fh,
                { ClassColor(class) }, 0.55 + ((i * 37) % 45) / 100)
        end
        inner, unitTop = gridW / 2 + U(32), gy
    end
    UnitFrame("player", cx - inner - uw, unitTop, uw, uh, hpColor, 0.82)
    UnitFrame("target", cx + inner, unitTop, uw, uh, { 0.8, 0.25, 0.2 }, 0.64, true)

    -- Center: main bar 2 x 6 at player height; threat and swing timer below
    local mb = U(42 * s)
    local mainW = 6 * mb + 5 * gap
    local belowY = unitTop
    if not stacked then
        ActionBar("main", 6, 2, cx - mainW / 2, unitTop, mb, gap)
        belowY = unitTop + 2 * mb + gap + U(6)
    end
    if healer then belowY = unitTop - U(30) end
    if st.role == "tank" or comfort then
        Strip("threat", cx - mainW / 2, belowY, mainW, U(10), 0.79, 0.63, 0.23, 0.6)
        belowY = belowY + U(14)
    end
    if comfort and not healer then Strip("swing", cx - mainW / 2, belowY, mainW, U(6), 0.85, 0.85, 0.85, 0.4) end

    -- Party (GroupFrames.lua): left of the player, top edge 300 ABOVE center
    if not healer then
        local gw, gh, ggap = U(130), U(62), U(4)
        local gx = cx - inner - uw - U(68) - gw
        for i = 1, 5 do
            local class = i == 1 and myClass or METER_CLASSES[i]
            UnitFrame("group" .. i, gx, cy - U(300) + (i - 1) * (gh + ggap), gw, gh, { ClassColor(class) },
                0.5 + ((i * 29) % 50) / 100)
        end
    end

    -- Minimap top right, buffs to its left, quest log below
    local mm = U(200 * s)
    local minimap = El("minimap", function()
        local f = Panel(1)
        f.map = Tex(f, "ARTWORK", 0.2, 0.26, 0.2)
        f.map:SetPoint("TOPLEFT", 1, -1)
        f.map:SetPoint("BOTTOMRIGHT", -1, 1)
        f.water = Tex(f, "ARTWORK", 0.16, 0.24, 0.3)
        f.arrow = f:CreateTexture(nil, "OVERLAY")
        f.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
        f.arrow:SetPoint("CENTER")
        return f
    end)
    Place(minimap, W - margin - mm, margin, mm, mm)
    minimap.water:ClearAllPoints()
    minimap.water:SetPoint("BOTTOMLEFT", 1, 1)
    minimap.water:SetSize(mm * 0.45, mm * 0.35)
    minimap.arrow:SetSize(U(30), U(30))

    local icon, count = U(36 * s), 6
    local buffs = El("buffs", function()
        local f = CreateFrame("Frame", nil, screen)
        f.icons = {}
        for i = 1, 8 do f.icons[i] = Tex(f, "ARTWORK", 0.2, 0.23, 0.23, 1) end
        return f
    end)
    Place(buffs, W - margin - mm - U(16) - count * (icon + gap), margin, count * (icon + gap), icon)
    for i, tex in ipairs(buffs.icons) do
        tex:SetShown(i <= count)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", (i - 1) * (icon + gap), 0)
        tex:SetSize(icon, icon)
    end

    local quest = El("quest", function()
        local f = CreateFrame("Frame", nil, screen)
        f.lines = {}
        for i = 1, 12 do
            local isTitle = (i - 1) % 3 == 0
            f.lines[i] = Tex(f, "ARTWORK", isTitle and 1 or 0.8, isTitle and 0.82 or 0.8, isTitle and 0.2 or 0.78,
                isTitle and 0.9 or 0.45)
        end
        return f
    end)
    local questW, questTop = U(240), margin + mm + U(30)
    local questBottom = cy - colH / 2 - U(20)
    Place(quest, W - margin - questW, questTop, questW, math.max(questBottom - questTop, 10))
    local ly, lineH = 0, math.max(U(5), 2)
    for i, line in ipairs(quest.lines) do
        local isTitle = (i - 1) % 3 == 0
        line:ClearAllPoints()
        line:SetPoint("TOPRIGHT", 0, -ly)
        line:SetSize(questW * (isTitle and 0.75 or (0.5 + (i % 3) * 0.2)), lineH)
        line:SetShown(ly + lineH <= quest:GetHeight())
        ly = ly + lineH + U(isTitle and 10 or 8) + (i % 3 == 0 and U(10) or 0)
    end

    -- Chat bottom left (ChatStyle.lua 440 x 160)
    local chatW, chatH = U(440), U(160)
    local chat = El("chat", function()
        local f = Panel(0.55)
        f.lines = {}
        local colors = { { 0.25, 1, 0.25 }, { 1, 1, 1 }, { 0.56, 0.8, 0.71 }, { 1, 1, 1 }, { 0.25, 1, 0.25 }, { 1, 0.62, 0.36 }, { 1, 1, 1 } }
        for i, c in ipairs(colors) do f.lines[i] = Tex(f, "ARTWORK", c[1], c[2], c[3], 0.7) end
        return f
    end)
    Place(chat, margin, H - margin - chatH, chatW, chatH)
    -- Second chat window bottom right (Chat/SecondChat.lua), Trade colour
    if st.chat2 then
        local chat2 = El("chat2", function()
            local f = Panel(0.55)
            f.lines = {}
            local colors = { { 1, 0.62, 0.36 }, { 1, 0.62, 0.36 }, { 1, 0.62, 0.36 }, { 1, 0.62, 0.36 }, { 1, 0.62, 0.36 }, { 1, 0.62, 0.36 }, { 1, 0.62, 0.36 } }
            for i, c in ipairs(colors) do f.lines[i] = Tex(f, "ARTWORK", c[1], c[2], c[3], 0.7) end
            return f
        end)
        Place(chat2, W - margin - chatW, H - margin - chatH, chatW, chatH)
        for i, line in ipairs(chat2.lines) do
            line:ClearAllPoints()
            line:SetPoint("BOTTOMLEFT", U(12), U(12) + (i - 1) * U(20))
            line:SetSize((chatW - U(24)) * (0.35 + ((i * 37) % 60) / 100), math.max(U(5), 2))
            line:SetShown(U(12) + (i - 1) * U(20) + U(5) <= chatH - U(8))
        end
    end
    for i, line in ipairs(chat.lines) do
        line:ClearAllPoints()
        line:SetPoint("BOTTOMLEFT", U(12), U(12) + (i - 1) * U(20))
        line:SetSize((chatW - U(24)) * (0.35 + ((i * 41) % 60) / 100), math.max(U(5), 2))
        line:SetShown(U(12) + (i - 1) * U(20) + U(5) <= chatH - U(8))
    end

    -- Damage meter top left; another meter addon kept in the setup: same spot, gold dashed outline
    local otherMeter = st.others and ns.OtherAddonFor and ns.OtherAddonFor("meter") and (st.others.meter or "addon") == "addon"
    if st.meter or otherMeter then
        local meter = El("meter", function()
            local f = Panel(0.85)
            f.head = Tex(f, "ARTWORK", 0.56, 0.8, 0.71, 0.9)
            f.head:SetPoint("TOPLEFT", 1, -1)
            f.head:SetPoint("TOPRIGHT", -1, -1)
            f.head:SetHeight(2)
            f.bars = {}
            for i, class in ipairs(METER_CLASSES) do f.bars[i] = Tex(f, "ARTWORK", ClassColor(class)) end
            return f
        end)
        local mw, mh = U(260), U(150)
        Place(meter, margin, margin, mw, mh)
        local barH = math.max(math.floor((mh - U(16)) / #METER_CLASSES) - 1, 2)
        for i, bar in ipairs(meter.bars) do
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", 2, -U(12) - (i - 1) * (barH + 1))
            bar:SetSize((mw - 4) * (1 - (i - 1) * 0.17), barH)
        end
        if otherMeter then
            local dash = El("meterDash", function()
                local f = CreateFrame("Frame", nil, screen)
                f.segs = {}
                return f
            end)
            Place(dash, margin - 2, margin - 2, mw + 4, mh + 4)
            dash:SetFrameLevel(meter:GetFrameLevel() + 5)
            -- dashes along all four edges
            local n, len = 0, 6
            local function Seg(x, y, w, h)
                n = n + 1
                local t = dash.segs[n] or dash:CreateTexture(nil, "OVERLAY")
                dash.segs[n] = t
                t:SetColorTexture(0.85, 0.71, 0.42, 1)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", x, -y)
                t:SetSize(w, h)
                t:Show()
            end
            local w, h = mw + 4, mh + 4
            for x = 0, w - len, len * 2 do Seg(x, 0, len, 1); Seg(x, h - 1, len, 1) end
            for y = 0, h - len, len * 2 do Seg(0, y, 1, len); Seg(w - 1, y, 1, len) end
            for i = n + 1, #dash.segs do dash.segs[i]:Hide() end
        end
    end

    -- Flight time top center (Comfort)
    if comfort then Strip("flight", cx - U(160), margin, U(320), U(14), 0.56, 0.8, 0.71, 0.45) end
end

-- What each tier brings (tier step, below the mini screen): one sentence, then what it adds to the
-- tier below. Keep it in step with Core/Presets.lua when a new feature gets a tier (Benny 06.12.2026).
local TIER_TEXT = {
    essentials = { intro = L["mUI's frames, bars, bags, map and chat in the vanilla style. No helpers."], items = {} },
    comfort = { intro = L["Everything from Essentials, plus:"], items = {
        L["Info bar and flight time"], L["Swing timer and full cast bar"], L["Health bars in class colour"],
        L["Buff time in the icon"], L["Trainer, profession and buff reminders"], L["Item levels and missing enchants"],
        L["Sell junk, repair, fast loot"], L["Levels and reputation bar in chat"],
    } },
    complete = { intro = L["Everything from Comfort, plus:"], items = {
        L["Roles highlighted in chat"], L["Stat gains in tooltips"], L["All fine-tuning in the settings"],
    } },
}
local TIER_ITEMS = 8 -- 4 rows of 2 below the mini screen: page 408 high, screen ends at 305, text at ~394
local EXTRA_COLUMN_W = math.floor((WIDTH - 3 * 22) / 2) -- extras step: two columns, no mini screen

-- Window --------------------------------------------------------------------------------------

local Render

local function OptionButton(parent)
    local button = CreateFrame("Button", nil, parent)
    UI.Card(button)
    button.hover = button:CreateTexture(nil, "BACKGROUND", nil, 2)
    button.hover:SetAllPoints()
    button.hover:SetColorTexture(1, 1, 1, 0.04)
    button.hover:Hide()
    button.edges = ns.AddBorder(button, true)
    button.bar = button:CreateTexture(nil, "ARTWORK")
    button.bar:SetPoint("TOPLEFT")
    button.bar:SetPoint("BOTTOMLEFT")
    button.bar:SetWidth(3)
    button.bar:SetColorTexture(unpack(UI.ACCENT))
    button.title = UI.Text(button, 13, "LEFT")
    button.title:SetPoint("TOPLEFT", 12, -8)
    button.desc = UI.Text(button, 11, "LEFT", UI.MUTED)
    button.desc:SetPoint("TOPLEFT", button.title, "BOTTOMLEFT", 0, -3)
    button.desc:SetPoint("RIGHT", -10, 0)
    ns.SetScript(button, "OnEnter", "OnEnter Setup.lua:474", function(self) self.hover:SetShown(not self.selected) end)
    ns.SetScript(button, "OnLeave", "OnLeave Setup.lua:475", function(self) self.hover:Hide() end)
    function button:SetSelected(selected)
        self.selected = selected
        self.bar:SetShown(selected)
        -- accent edge shown or hidden; never tinted to alpha 0, which stayed after a later pick
        -- (SetVertexColor without alpha keeps it), so a picked option had no edge
        for _, edge in ipairs(self.edges) do
            edge:SetVertexColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 1)
            edge:SetShown(selected)
        end
    end
    return button
end

local function Finish(useDefaults)
    ns.char.setupDone = true
    if useDefaults then
        window:Hide()
        return
    end
    ns.ApplyStylePreset(st.style)
    ns.root.uiSize = st.size ~= "medium" and st.size or nil
    if ns.InterfaceWidthAvailable("narrow") then
        ns.root.interfaceWidth = st.width ~= "standard" and st.width or nil
    end
    ns.SetLayout(st.role)
    if st.role ~= "healer" then ns.db.barVariant = st.bars end
    ns.db.damageMeter = st.meter
    if st.nick and st.nick ~= "" then ns.root.nickname = st.nick end
    if ns.SyncDamageMeterCVar then ns.SyncDamageMeterCVar() end
    if ns.ApplyMouseoverCast then ns.ApplyMouseoverCast() end
    for _, extra in ipairs(ns.SetupExtras()) do -- optional extras: what was ticked, the rest off
        local on = st.extras[extra.key] == true
        if extra.value then ns.db[extra.key] = on and extra.value or 0 else ns.db[extra.key] = on end
    end
    ns.db.chatSecond = st.chat2 and true or false
    if ns.ApplyMouseoverCast then ns.ApplyMouseoverCast() end
    if st.chat and ns.SetupChat then ns.SetupChat() end
    for areaID, choice in pairs(st.others or {}) do ns.ChooseOtherAddon(areaID, choice) end
    ns.SyncIntegrationModules()
    -- a reload right after the addon list changed is blocked (ADDON_ACTION_BLOCKED Reload): a fresh
    -- click in the dialog does it (Core/SharedFeatures.lua)
    StaticPopup_Show("MEREDANUI_SHARED_RELOAD")
end

local function CreateWindow()
    window = CreateFrame("Frame", "MeredanUISetup", UIParent)
    window:SetSize(WIDTH, HEIGHT)
    window:SetPoint("CENTER", 0, 40)
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    ns.SetScript(window, "OnDragStart", "OnDragStart Setup.lua:529", window.StartMoving)
    ns.SetScript(window, "OnDragStop", "OnDragStop Setup.lua:530", window.StopMovingOrSizing)
    UI.Box(window, ns.RuneBackground(0.98), true)
    tinsert(UISpecialFrames, "MeredanUISetup") -- Esc closes (like "Later")
    ns.RuneFrame(window)

    -- Header: title, progress, "Later"
    local title = UI.Text(window, 15, "LEFT")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Meredan|cff8ecbb4UI|r  ·  " .. L["Setup"])
    window.dots = {}
    for i = 1, 7 do
        local dot = window:CreateTexture(nil, "ARTWORK")
        dot:SetSize(7, 7)
        dot:SetPoint("LEFT", title, "RIGHT", 14 + (i - 1) * 13, 0)
        window.dots[i] = dot
    end
    local later = UI.Button(window, L["Set up later"], function() window:Hide() end, 140)
    later:SetPoint("TOPRIGHT", -10, -10)
    local headLine = window:CreateTexture(nil, "ARTWORK")
    headLine:SetColorTexture(1, 1, 1, 0.08)
    headLine:SetPoint("TOPLEFT", 0, -44)
    headLine:SetPoint("TOPRIGHT", 0, -44)
    headLine:SetHeight(1)

    -- Footer: Back / Next
    local footLine = window:CreateTexture(nil, "ARTWORK")
    footLine:SetColorTexture(1, 1, 1, 0.08)
    footLine:SetPoint("BOTTOMLEFT", 0, 48)
    footLine:SetPoint("BOTTOMRIGHT", 0, 48)
    footLine:SetHeight(1)
    window.back = UI.Button(window, L["Back"], function()
        stepIndex = math.max(1, stepIndex - 1)
        Render()
    end, 110)
    window.back:SetPoint("BOTTOMLEFT", 12, 12)
    window.next = UI.Button(window, L["Next"], function() end, 200)
    window.next:SetPoint("BOTTOMRIGHT", -12, 12)
    window.next.Text:SetTextColor(unpack(UI.ACCENT))

    -- Intro
    local intro = CreateFrame("Frame", nil, window)
    intro:SetPoint("TOPLEFT", 0, -44)
    intro:SetPoint("BOTTOMRIGHT", 0, 48)
    local logo = intro:CreateFontString(nil, "OVERLAY")
    logo:SetFont(ns.DISPLAY_FONT, 96, "")
    logo:SetPoint("TOP", 0, -40)
    logo:SetText("m|cff8ecbb4UI|r")
    local sub = intro:CreateFontString(nil, "OVERLAY")
    sub:SetFont(ns.DISPLAY_FONT, 22, "")
    sub:SetPoint("TOP", logo, "BOTTOM", 0, -6)
    sub:SetText("MEREDAN|cff8ecbb4UI|r")
    local version = UI.Text(intro, 11, "CENTER", UI.MUTED)
    version:SetPoint("TOP", sub, "BOTTOM", 0, -6)
    version:SetText(ns.VERSION)
    local introText = UI.Text(intro, 13, "CENTER", UI.MUTED)
    introText:SetWordWrap(true)
    introText:SetWidth(420)
    introText:SetPoint("TOP", version, "BOTTOM", 0, -20)
    introText:SetText(L["A few short questions and everything is in place. Takes less than a minute and can be repeated anytime."])
    local start = UI.Button(intro, L["Start setup"], function()
        stepIndex = 2
        Render()
    end, 200)
    start:SetPoint("TOP", introText, "BOTTOM", 0, -22)
    start.Text:SetTextColor(unpack(UI.ACCENT))
    window.intro = intro

    -- Question steps: text + choices on the left, mini screen on the right
    local page = CreateFrame("Frame", nil, window)
    page:SetPoint("TOPLEFT", 0, -44)
    page:SetPoint("BOTTOMRIGHT", 0, 48)
    page.kicker = UI.Heading(page, 10, "LEFT")
    page.kicker:SetPoint("TOPLEFT", 22, -22)
    page.title = page:CreateFontString(nil, "OVERLAY")
    page.title:SetFont(ns.DISPLAY_FONT, 20, "")
    page.title:SetTextColor(unpack(UI.TEXT))
    page.title:SetJustifyH("LEFT")
    page.title:SetWordWrap(true)
    page.title:SetWidth(LEFT_W)
    page.title:SetPoint("TOPLEFT", page.kicker, "BOTTOMLEFT", 0, -6)
    page.text = UI.Text(page, 12, "LEFT", UI.MUTED)
    page.text:SetWordWrap(true)
    page.text:SetWidth(LEFT_W)
    page.text:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
    page.options = {}
    page.nickLabel = UI.Text(page, 12, "LEFT", UI.MUTED)
    page.nickLabel:SetText(L["Nickname in guild chat (optional)"])
    page.nick = UI.EditBox(page, 26)
    page.nick:SetWidth(LEFT_W)
    page.nick:SetMaxLetters(24)
    ns.SetScript(page.nick, "OnTextChanged", "OnTextChanged Setup.lua:620", function(self) st.nick = strtrim(self:GetText() or "") end)
    ns.SetScript(page.nick, "OnEnterPressed", "OnEnterPressed Setup.lua:621", page.nick.ClearFocus)
    -- Summary (done)
    page.summary = {}
    for i = 1, 10 do
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(LEFT_W, 22)
        row:SetPoint("TOPLEFT", page.text, "BOTTOMLEFT", 0, -16 - (i - 1) * 26)
        row.key = UI.Text(row, 12, "LEFT")
        row.key:SetPoint("LEFT")
        row.value = UI.Text(row, 12, "RIGHT", UI.MUTED)
        row.value:SetPoint("RIGHT")
        local line = row:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 1, 1, 0.08)
        line:SetPoint("BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT")
        line:SetHeight(1)
        page.summary[i] = row
    end

    -- Other addons: one row per area, label + [mUI] [Addon]
    page.others = {}
    for i = 1, #ns.OTHER_ADDON_AREAS do
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(LEFT_W, 32)
        row.label = UI.Text(row, 12, "LEFT", UI.MUTED)
        row.label:SetPoint("LEFT")
        row.mui = OptionButton(row)
        row.addon = OptionButton(row)
        for _, b in ipairs({ row.mui, row.addon }) do
            b:SetSize(96, 28)
            b.title:ClearAllPoints()
            b.title:SetPoint("CENTER")
        end
        row.addon:SetPoint("RIGHT")
        row.mui:SetPoint("RIGHT", row.addon, "LEFT", -6, 0)
        page.others[i] = row
    end

    local screen = CreateFrame("Frame", nil, page)
    screen:SetSize(SHOT_W, SHOT_H)
    screen:SetPoint("TOPRIGHT", -22, -22)
    -- Hint of a game world: sky lighter at the top, ground darker at the bottom
    local world = screen:CreateTexture(nil, "BACKGROUND")
    world:SetAllPoints()
    world:SetColorTexture(1, 1, 1, 1)
    world:SetGradient("VERTICAL", CreateColor(0.09, 0.12, 0.10, 1), CreateColor(0.24, 0.30, 0.31, 1))
    ns.AddBorder(screen)
    page.screen = screen
    page.caption = UI.Text(page, 11, "LEFT", UI.MUTED)
    page.caption:SetPoint("TOPLEFT", screen, "BOTTOMLEFT", 0, -8)
    -- tier step: one sentence and up to 4 rows of 2 below the mini screen
    page.tierIntro = UI.Text(page, 12, "LEFT")
    page.tierIntro:SetPoint("TOPLEFT", screen, "BOTTOMLEFT", 0, -8)
    page.tierIntro:SetWidth(SHOT_W)
    page.tierIntro:SetWordWrap(false)
    page.diff = {}
    for i = 1, TIER_ITEMS do
        local text = UI.Text(page, 11, "LEFT")
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        text:SetPoint("TOPLEFT", page.tierIntro, "BOTTOMLEFT", col * (SHOT_W / 2), -6 - row * 16)
        text:SetWidth(SHOT_W / 2 - 8)
        text:SetWordWrap(false)
        page.diff[i] = text
    end
    window.page = page
    window:Hide()
end

local SIZE_NAMES = { small = "Small", medium = "Medium", large = "Large" }
local WIDTH_NAMES = { standard = "Standard", wide = "Wide", narrow = "Narrow" }
local ROLE_NAMES = { melee = "Melee", ranged = "Ranged", tank = "Tank", healer = "Healer" }

local function ExtrasSummary()
    local count = 0
    for _, extra in ipairs(ns.SetupExtras()) do if st.extras[extra.key] then count = count + 1 end end
    return count == 0 and L["None"] or L["%d on"]:format(count)
end

local function StyleName(id)
    for _, style in ipairs(ns.STYLES) do if style.id == id then return style.name end end
    return id
end

Render = function()
    local steps = ActiveSteps()
    stepIndex = math.min(stepIndex, #steps)
    local step = steps[stepIndex]
    local page = window.page
    -- Progress: questions only
    local questions = #steps - 2
    for i, dot in ipairs(window.dots) do
        dot:SetShown(i <= questions)
        if i < stepIndex then dot:SetColorTexture(unpack(UI.ACCENT)) else dot:SetColorTexture(1, 1, 1, 0.15) end
    end

    window.intro:SetShown(step.id == "intro")
    page:SetShown(step.id ~= "intro")
    if step.id == "intro" then
        window.back.Text:SetText(L["Start without setup"])
        window.back:SetWidth(240)
        ns.SetScript(window.back, "OnClick", "OnClick Setup.lua:721", function() Finish(true) end)
        window.next:Hide()
        return
    end
    window.back.Text:SetText(L["Back"])
    window.back:SetWidth(110)
    ns.SetScript(window.back, "OnClick", "OnClick Setup.lua:727", function()
        stepIndex = math.max(1, stepIndex - 1)
        Render()
    end)
    window.next:Show()

    local options = step.items and step.items() or {}
    page.kicker:SetText(step.id == "done" and L["Done"]:upper() or L["Step %d"]:format(stepIndex - 1):upper())
    page.title:SetText(step.id == "done" and L["All set"] or step.title)
    page.text:SetText(step.id == "done"
        and L["After the reload everything sits like this. You can change anything anytime with /mui, and restart the setup there."]
        or step.text)

    -- Choices
    local anchor, y = page.text, -16
    for i, item in ipairs(options) do
        local button = page.options[i] or OptionButton(page)
        page.options[i] = button
        button:SetSize(LEFT_W, item.desc and 46 or 32)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
        button.title:SetText(item.label)
        button.desc:SetText(item.desc or "")
        button.title:ClearAllPoints()
        if item.desc then button.title:SetPoint("TOPLEFT", 12, -8) else button.title:SetPoint("LEFT", 12, 0) end
        button:SetSelected(st[step.key] == item.value)
        ns.SetScript(button, "OnClick", "OnClick Setup.lua:753", function()
            st[step.key] = item.value
            if step.key == "style" then -- preselect bars and damage meter to match the style
                st.bars = ns.StyleDefault(item.value, "barVariant")
                st.meter = ns.StyleDefault(item.value, "damageMeter")
            end
            Render()
        end)
        button:Show()
        anchor, y = button, -8
    end
    for i = #options + 1, #page.options do page.options[i]:Hide() end

    -- Optional extras: one checkbox each, all off at first
    local extras = step.extras and ns.SetupExtras() or {}
    page.extraChecks = page.extraChecks or {}
    for i, extra in ipairs(extras) do
        local check = page.extraChecks[i]
        if not check then
            check = UI.LabelCheck(page, "", function(self, on)
                st.extras[self.extra.key] = on
                if self.extra.key == "chatSecond" then st.chat2 = on end
                Render()
            end)
            page.extraChecks[i] = check
        end
        -- two columns over the whole width: this step has no mini screen
        local perColumn = math.ceil(#extras / 2)
        local column, row = math.floor((i - 1) / perColumn), (i - 1) % perColumn
        check.extra = extra
        check.Text:SetText(extra.label)
        check:SetWidth(EXTRA_COLUMN_W - 10)
        check:ClearAllPoints()
        check:SetPoint("TOPLEFT", page.text, "BOTTOMLEFT", column * EXTRA_COLUMN_W, -16 - row * 26)
        check:SetChecked(st.extras[extra.key] == true)
        check:Show()
    end
    for i = #extras + 1, #page.extraChecks do page.extraChecks[i]:Hide() end

    -- Other addons
    local found = step.others and ns.OtherAddonsFound() or {}
    for i, row in ipairs(page.others) do
        local entry = found[i]
        row:SetShown(entry ~= nil)
        if entry then
            local id = entry.area.id
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, i == 1 and -16 or -8)
            row.label:SetText(entry.area.label)
            row.mui.title:SetText("mUI")
            row.addon.title:SetText(ns.OtherAddonTitle(entry.addon))
            local choice = st.others[id] or "addon"
            row.mui:SetSelected(choice == "mui")
            row.addon:SetSelected(choice == "addon")
            ns.SetScript(row.mui, "OnClick", "OnClick Setup.lua:807", function() st.others[id] = "mui"; Render() end)
            ns.SetScript(row.addon, "OnClick", "OnClick Setup.lua:808", function() st.others[id] = "addon"; Render() end)
            anchor = row
        end
    end

    page.nickLabel:SetShown(step.nickname == true)
    page.nick:SetShown(step.nickname == true)
    if step.nickname then
        page.nickLabel:ClearAllPoints()
        page.nickLabel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)
        page.nick:ClearAllPoints()
        page.nick:SetPoint("TOPLEFT", page.nickLabel, "BOTTOMLEFT", 0, -6)
        page.nick:SetText(st.nick or "")
    end

    -- Summary
    local done = step.id == "done"
    local rows = {
        { L["Size"], L[SIZE_NAMES[st.size]] },
        { L["Screen layout"], L[ROLE_NAMES[st.role]] },
        { L["Tier"], StyleName(st.style) },
        { L["Action bars"], (st.role == "healer" or st.bars == "stacked") and L["Stacked"] or L["Centre 2 × 6"] },
        { L["Damage meter"], st.meter and L["Yes"] or L["No"] },
        { L["Chat"], (st.chat and L["mUI style"] or L["unchanged"]) .. (st.chat2 and (" · " .. L["Two windows"]) or "") },
        { L["Optional extras"], ExtrasSummary() },
        (st.nick and st.nick ~= "") and { L["Nickname"], st.nick } or nil,
    }
    if ns.InterfaceWidthAvailable("narrow") then
        table.insert(rows, 2, { L["Interface width"], L[WIDTH_NAMES[st.width] or "Standard"] })
    end
    local kept = {}
    for _, entry in ipairs(ns.OtherAddonsFound()) do
        if (st.others[entry.area.id] or "addon") == "addon" then kept[#kept + 1] = ns.OtherAddonTitle(entry.addon) end
    end
    if #kept > 0 then table.insert(rows, #rows + 1, { L["Other addons"], table.concat(kept, ", ") }) end
    for i, row in ipairs(page.summary) do
        local entry = rows[i]
        row:SetShown(done and entry ~= nil)
        if entry then
            row.key:SetText(entry[1])
            row.value:SetText(entry[2])
        end
    end

    -- Mini screen + differences for the style step; the extras step uses the whole width instead
    DrawScreen(page.screen)
    local isStyle = step.id == "style"
    page.screen:SetShown(not step.extras)
    page.caption:SetShown(not isStyle and not step.extras)
    page.caption:SetText(done and L["This is how your screen will look."] or L["Preview of your choice"])
    local tierText = TIER_TEXT[st.style] or TIER_TEXT.comfort
    page.tierIntro:SetShown(isStyle)
    page.tierIntro:SetText(tierText.intro)
    for i, text in ipairs(page.diff) do
        local item = tierText.items[i]
        text:SetShown(isStyle and item ~= nil)
        text:SetText(item and ("|cff8ecbb4•|r  " .. item) or "")
    end

    if done then
        window.next.Text:SetText(L["Done"]) -- the reload dialog follows (Finish)
        ns.SetScript(window.next, "OnClick", "OnClick Setup.lua:869", function() Finish(false) end)
    else
        window.next.Text:SetText(L["Next"])
        ns.SetScript(window.next, "OnClick", "OnClick Setup.lua:872", function()
            stepIndex = stepIndex + 1
            Render()
        end)
    end
end

-- Open the wizard (prefilled with the current settings)
function ns.OpenSetup()
    if InCombatLockdown() then return ns.Print(L["Not possible in combat."]) end
    if not window then CreateWindow() end
    if ns.HideSettings then ns.HideSettings() end
    local style = ns.ProfileTier()
    st = {
        size = ns.root.uiSize or "medium",
        width = ns.InterfaceWidthStage(),
        role = ns.CurrentLayout().id,
        style = style,
        bars = ns.db.barVariant or ns.StyleDefault(style, "barVariant"),
        meter = ns.db.damageMeter ~= false,
        chat = true,
        chat2 = ns.db.chatSecond == true,
        extras = {},
        nick = ns.root.nickname or "",
        others = {},
    }
    -- optional extras start off; when the setup runs again they show what this profile has
    if ns.char.setupDone then
        for _, extra in ipairs(ns.SetupExtras()) do st.extras[extra.key] = ns.ExtraOn(extra) end
    end
    st.extras.chatSecond = st.chat2
    stepIndex = 1
    window:Show()
    Render()
end

ns.AddCommand("setup", nil, function() ns.OpenSetup() end)

-- Once on first login by itself (after the loading screen). A new character starts with the intro
-- cinematic, which can begin a few seconds after login: wait until it is over. Starting it is a
-- full-screen panel, so Blizzard runs CloseAllWindows and closes the wizard too; then open it again.
local function Busy()
    return InCombatLockdown() or not UIParent:IsShown()
        or (CinematicFrame and CinematicFrame:IsShown()) or (MovieFrame and MovieFrame:IsShown())
end

local OpenWhenFree
local hooked

local function ReopenIfClosedByGame()
    if hooked then return end
    hooked = true
    ns.HookScript(window, "OnHide", "OnHide Setup.lua:924", function(self)
        -- also fires when UIParent hides; the wizard is then still "shown" and comes back by itself
        if self:IsShown() or ns.char.setupDone then return end
        ns.After("Timer Setup.lua:927", 0.5, function()
            -- closed by the game (cinematic, loss of control), not by the player
            if Busy() then OpenWhenFree(2) end
        end)
    end)
end

function OpenWhenFree(delay)
    ns.After("Timer Setup.lua:935", delay, function()
        if ns.char.setupDone or (window and window:IsShown()) then return end
        if Busy() then return OpenWhenFree(2) end
        ns.OpenSetup()
        if window then ReopenIfClosedByGame() end
    end)
end

ns:On("PLAYER_LOGIN", "Setup.lua:943", function()
    if ns.char.setupDone then return end
    OpenWhenFree(3)
end)

-- "New addons found": one window for everything found at login (Core/OtherAddons.lua), in the
-- setup's look: a row per area with mUI or the addon (the addon picked first), the integration
-- modules mUI switched on, and one button. A reload only when something needs it; it has to be the
-- player's click (blocked from a timer).
local found
local function FoundWindow()
    if found then return found end
    found = CreateFrame("Frame", "MeredanUIFoundAddons", UIParent)
    found:SetWidth(420)
    found:SetPoint("CENTER", 0, 80)
    found:SetFrameStrata("DIALOG")
    found:SetClampedToScreen(true)
    found:EnableMouse(true)
    found:SetMovable(true)
    found:RegisterForDrag("LeftButton")
    ns.SetScript(found, "OnDragStart", "OnDragStart Setup.lua:found", found.StartMoving)
    ns.SetScript(found, "OnDragStop", "OnDragStop Setup.lua:found", found.StopMovingOrSizing)
    UI.Box(found, ns.RuneBackground(0.98), true)
    tinsert(UISpecialFrames, "MeredanUIFoundAddons")
    ns.RuneFrame(found)
    found.title = UI.Text(found, 15, "LEFT")
    found.title:SetPoint("TOPLEFT", 16, -16)
    found.title:SetText("Meredan|cff8ecbb4UI|r  ·  " .. L["New addons found"])
    local headLine = found:CreateTexture(nil, "ARTWORK")
    headLine:SetColorTexture(1, 1, 1, 0.08)
    headLine:SetPoint("TOPLEFT", 0, -44)
    headLine:SetPoint("TOPRIGHT", 0, -44)
    headLine:SetHeight(1)
    found.rows = {}
    found.modules = UI.Text(found, 12, "LEFT", UI.MUTED)
    found.modules:SetWidth(388)
    found.button = UI.Button(found, L["Done"], function() found:Apply() end, 200)
    found.button:SetPoint("BOTTOM", 0, 14)
    return found
end

local function FoundRow(window, i)
    local row = window.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, window)
    row:SetSize(388, 32)
    row.label = UI.Text(row, 12, "LEFT", UI.MUTED)
    row.label:SetPoint("LEFT")
    row.mui = OptionButton(row)
    row.addon = OptionButton(row)
    for _, b in ipairs({ row.mui, row.addon }) do
        b:SetSize(110, 28)
        b.title:ClearAllPoints()
        b.title:SetPoint("CENTER")
    end
    row.addon:SetPoint("RIGHT")
    row.mui:SetPoint("RIGHT", row.addon, "LEFT", -6, 0)
    window.rows[i] = row
    return row
end

-- entries: { { area, addon } } from ns.OtherAddonsFound; modules: names of integrations switched on
function ns.ShowFoundAddons(entries, modules)
    entries, modules = entries or {}, modules or {}
    if #entries == 0 and #modules == 0 then return end
    if InCombatLockdown() then return ns.AfterCombat(function() ns.ShowFoundAddons(entries, modules) end) end
    local window = FoundWindow()
    local choices = {}
    local function NeedsReload()
        if #modules > 0 then return true end
        for _, entry in ipairs(entries) do
            if choices[entry.area.id] == "mui" then return true end
        end
        return false
    end
    local function Render()
        local y = -56
        for i, entry in ipairs(entries) do
            local row, id = FoundRow(window, i), entry.area.id
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 16, y)
            row.label:SetText(entry.area.label)
            row.mui.title:SetText("mUI")
            row.addon.title:SetText(ns.OtherAddonTitle(entry.addon))
            row.mui:SetSelected(choices[id] == "mui")
            row.addon:SetSelected(choices[id] ~= "mui")
            ns.SetScript(row.mui, "OnClick", "OnClick Setup.lua:found mui", function() choices[id] = "mui" Render() end)
            ns.SetScript(row.addon, "OnClick", "OnClick Setup.lua:found addon", function() choices[id] = "addon" Render() end)
            row:Show()
            y = y - 40
        end
        for i = #entries + 1, #window.rows do window.rows[i]:Hide() end
        window.modules:ClearAllPoints()
        window.modules:SetPoint("TOPLEFT", 16, y - 4)
        window.modules:SetShown(#modules > 0)
        window.modules:SetText(#modules > 0 and L["mUI modules for %s are switched on."]:format(table.concat(modules, ", ")) or "")
        local textH = #modules > 0 and (window.modules:GetStringHeight() + 12) or 0
        window:SetHeight(-y + textH + 60)
        window.button:SetText(NeedsReload() and L["Apply & reload"] or L["Done"])
    end
    function window:Apply()
        for _, entry in ipairs(entries) do ns.ChooseOtherAddon(entry.area.id, choices[entry.area.id] or "addon") end
        local reload = NeedsReload()
        self:Hide()
        if reload then StaticPopup_Show("MEREDANUI_SHARED_RELOAD") end -- (see the setup's finish)
    end
    Render()
    window:Show()
end
