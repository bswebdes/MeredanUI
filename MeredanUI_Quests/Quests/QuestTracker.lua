-- Retail only (Forever has its own tracker: Quests/Tracker.lua).
-- Blizzard's objective tracker in mUI style, right of the inner action bar below buffs/debuffs.
--
--   ALL OBJECTIVES             -   <- header without gold art, flat - (collapsed: +)
--   -----------------------------   <- thin Surf Green line
--   CAMPAIGN                   v
--  |? Quest name                    <- left stripe = quest type (campaign gold, important purple,
--  |  - 0/1 objective                  legendary orange, daily blue); glyph gray, tracked Surf Green
--     - 0/1 objective       [Item]  <- quest item flat with border; objective nubs/checks flat
--     [######----- 60 %]            <- flat progress bar, mUI texture
--
-- Hidden during boss fights and in arenas (not in Mythic+).
-- Visuals and position only, never Blizzard's data or flow: the quest item button calls a protected
-- function. If mUI made the tracker rebuild itself (or changed Blizzard's color tables), the button
-- would be tainted and quest items would stop working. So: only hooksecurefunc after Blizzard's own
-- calls, change textures/fonts on widgets, position via SetPointBase (no Edit Mode side effects).
-- Modeled after ElvUI.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local GAP = 10        -- gap to the buffs
local SIDE_GAP = 60   -- gap to the right action bar (Blizzard's tracker has almost no right margin)
local ICON_SIZE = 14  -- + / - expand/collapse
local MODULES = {
    "ScenarioObjectiveTracker", "UIWidgetObjectiveTracker", "CampaignQuestObjectiveTracker",
    "QuestObjectiveTracker", "AdventureObjectiveTracker", "AchievementObjectiveTracker",
    "MonthlyActivitiesObjectiveTracker", "InitiativeTasksObjectiveTracker", "ProfessionsRecipeTracker",
    "BonusObjectiveTracker", "WorldQuestObjectiveTracker",
}

-- Font: Blizzard resets the font objects on every text size change (Edit Mode); afterwards swap only
-- the font face, the size stays Blizzard's.
local function KeepFont(fontObject, color)
    if not fontObject then return end
    local function Apply()
        local _, size = fontObject:GetFont()
        fontObject:SetFont((ns.DEFAULT_FONT or ns.STYLE.font), size or 12, "")
        fontObject:SetShadowOffset(1, -1)
        if color then fontObject:SetTextColor(unpack(color)) end
    end
    ns.Hook("Hook QuestTracker.lua:42", fontObject, "SetFontObject", Apply)
    Apply()
end

-- Collapse button: hide Blizzard's art, own flat - / +.
-- Blizzard keeps resetting the art's alpha to full, so hide it via vertex color alpha 0 instead,
-- which Blizzard leaves alone.
local function HideButtonArt(button)
    for _, texture in ipairs({ button:GetNormalTexture(), button:GetPushedTexture(), button:GetHighlightTexture() }) do
        if texture then texture:SetVertexColor(1, 1, 1, 0) end
    end
end

local function SkinMinimizeButton(button)
    if not button or button.muiIcon then return end
    HideButtonArt(button)
    local icon = button:CreateTexture(nil, "OVERLAY")
    ns.SetIcon(icon, "Minus")
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetPoint("CENTER")
    icon:SetVertexColor(unpack(ns.UI.ACCENT))
    button.muiIcon = icon
    ns.HookScript(button, "OnEnter", "OnEnter QuestTracker.lua:64", function() icon:SetVertexColor(1, 1, 1) end)
    ns.HookScript(button, "OnLeave", "OnLeave QuestTracker.lua:65", function() icon:SetVertexColor(unpack(ns.UI.ACCENT)) end)
end

-- - = expanded, + = collapsed (after Blizzard's SetCollapsed)
local function UpdateCollapsedIcon(header, collapsed)
    local button = header.MinimizeButton
    local icon = button and button.muiIcon
    if icon then ns.SetIcon(icon, collapsed and "Plus" or "Minus") end
    if button then HideButtonArt(button) end -- Blizzard swaps the textures on toggle
end

-- Header: remove gold art, shine and glow (clear textures - Blizzard's fade-in animation only sets
-- alpha), thin line below, flat arrow
local function SkinHeader(header, textColor)
    if not header or header.muiSkinned then return end
    header.muiSkinned = true
    for _, key in ipairs({ "Background", "Shine", "Glow" }) do
        if header[key] then header[key]:SetTexture(nil) end
    end
    if header.Text and textColor then header.Text:SetTextColor(unpack(textColor)) end
    local line = header:CreateTexture(nil, "ARTWORK")
    line:SetHeight(ns.PixelSize())
    line:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, ns.Snap(2))
    line:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, ns.Snap(2))
    local r, g, b = unpack(ns.UI.ACCENT)
    line:SetColorTexture(r, g, b, 0.5)
    SkinMinimizeButton(header.MinimizeButton)
    UpdateCollapsedIcon(header, header.isCollapsed)
    ns.Hook("Hook QuestTracker.lua:93", header, "SetCollapsed", UpdateCollapsedIcon)
end

-- Quest item button, visuals only: slightly larger, cropped edge, 1 px border, flat cooldown (dark
-- swipe, mUI font), count and range dot in mUI font. Click, fields and attributes stay Blizzard's
-- (protected function, see above). mUI sets the size once on creation; Blizzard re-measures on rebuild.
local ITEM_SIZE = 32

local function SkinItemButton(button)
    if not button or button.muiSkinned then return end
    button.muiSkinned = true
    button:SetSize(ns.Snap(ITEM_SIZE), ns.Snap(ITEM_SIZE))
    for _, texture in ipairs({ button:GetNormalTexture(), button:GetPushedTexture() }) do
        if texture then texture:SetAlpha(0) end
    end
    local highlight = button:GetHighlightTexture()
    if highlight then highlight:SetColorTexture(1, 1, 1, 0.2) end
    if button.icon then
        button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        button.icon:ClearAllPoints()
        button.icon:SetAllPoints()
    end
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.AddBorder(button, true)
    local cooldown = button.Cooldown
    if cooldown then
        cooldown:ClearAllPoints()
        cooldown:SetAllPoints(button.icon or button)
        cooldown:SetDrawEdge(false)
        cooldown:SetSwipeColor(0, 0, 0, 0.7)
        local text = cooldown.GetCountdownFontString and cooldown:GetCountdownFontString()
        if text then text:SetFont((ns.DEFAULT_FONT or ns.STYLE.font), ns.FontPx(14), "OUTLINE") end
    end
    if button.Count then
        button.Count:SetFont((ns.DEFAULT_FONT or ns.STYLE.font), ns.FontPx(12), "OUTLINE")
        button.Count:ClearAllPoints()
        button.Count:SetPoint("BOTTOMRIGHT", -ns.Snap(2), ns.Snap(2))
    end
    if button.HotKey then
        button.HotKey:SetFont((ns.DEFAULT_FONT or ns.STYLE.font), ns.FontPx(10), "OUTLINE")
        button.HotKey:ClearAllPoints()
        button.HotKey:SetPoint("TOPRIGHT", -ns.Snap(2), -ns.Snap(2))
        button.HotKey:SetJustifyH("RIGHT")
    end
end

-- Does the color match a Blizzard color from OBJECTIVE_TRACKER_COLOR? (read only)
local function Same(r, g, b, color)
    return color and math.abs(r - color.r) + math.abs(g - color.g) + math.abs(b - color.b) < 0.01
end

-- Objective icons: gold nub -> small square, check -> mUI check in Surf Green, fail -> red cross.
-- Blizzard sets the art via SetAtlas; we swap it afterwards.
local OBJECTIVE_ICONS = {
    ["ui-questtracker-objective-nub"] = { "Square", "MUTED" },
    ["ui-questtracker-tracker-check"] = { "Check", "ACCENT" },
    ["ui-questtracker-objective-fail"] = { "Close", { 0.9, 0.25, 0.25 } },
}

local function FlatObjectiveIcon(icon, atlas)
    local flat = OBJECTIVE_ICONS[atlas and atlas:lower() or ""]
    if not flat then return icon:SetVertexColor(1, 1, 1) end
    ns.SetIcon(icon, flat[1])
    local color = type(flat[2]) == "table" and flat[2] or ns.UI[flat[2]]
    icon:SetVertexColor(unpack(color))
end

local function RecolorObjective(text, r, g, b)
    if text.muiRecoloring then return end
    local color
    if Same(r, g, b, OBJECTIVE_TRACKER_COLOR["Normal"]) then
        color = ns.UI.MUTED
    elseif Same(r, g, b, OBJECTIVE_TRACKER_COLOR["NormalHighlight"]) then
        color = ns.UI.TEXT
    end
    if not color then return end
    text.muiRecoloring = true
    text:SetTextColor(unpack(color))
    text.muiRecoloring = false
end

local function SkinLine(line)
    if not line or line.muiSkinned then return end
    line.muiSkinned = true
    for _, text in ipairs({ line.Text, line.Dash }) do
        if text then
            ns.Hook("Hook QuestTracker.lua:181", text, "SetTextColor", RecolorObjective)
            RecolorObjective(text, text:GetTextColor())
        end
    end
    if line.Icon then
        ns.Hook("Hook QuestTracker.lua:186", line.Icon, "SetAtlas", FlatObjectiveIcon)
        FlatObjectiveIcon(line.Icon, line.Icon:GetAtlas())
        -- Blizzard: TOPLEFT -10 (ObjectiveTrackerAnimLineTemplate); the text starts after the hidden dash,
        -- which is narrower in the mUI font - the check touched the text
        line.Icon:ClearAllPoints()
        line.Icon:SetPoint("TOPLEFT", line, "TOPLEFT", -13, 2)
    end
    if line.CheckGlow then line.CheckGlow:SetTexture(nil) end -- glow on completion
end

-- Quest POI button before the title: glyph only (..., ?, !), slightly larger, desaturated gray; the
-- tracked quest in Surf Green. World quest icons stay colored. Shield/circle/glow removed.
local POI_SCALE = 1.3
local POI_DROP = 3 -- glyph down to the title's middle (the button sits higher than the title)
local STRIPE_WIDTH = 2
local QUEST_TYPE_COLORS = { -- left stripe per quest type; none for normal and world quests
    [Enum.QuestClassification.Campaign] = { 1, 0.78, 0.2 },
    [Enum.QuestClassification.Important] = { 0.7, 0.4, 1 },
    [Enum.QuestClassification.Legendary] = { 1, 0.5, 0.1 },
    [Enum.QuestClassification.Recurring] = { 0.3, 0.6, 1 },
    [Enum.QuestClassification.Calling] = { 0.3, 0.6, 1 },
    [Enum.QuestClassification.Meta] = { 0.4, 0.85, 0.85 },
}

-- stripe spans the whole quest (title + objectives), left of the glyph
local function UpdateStripe(button)
    local stripe = button.muiStripe
    if not stripe then
        stripe = button:CreateTexture(nil, "BACKGROUND")
        stripe:SetWidth(ns.Snap(STRIPE_WIDTH))
        stripe:SetPoint("TOPRIGHT", button, "TOPLEFT", -ns.Snap(3), -5) -- top edge = title (button sits 5 px higher)
        button.muiStripe = stripe
    end
    local color = QUEST_TYPE_COLORS[button.GetQuestClassification and button:GetQuestClassification() or -1]
    local block = button:GetParent()
    local height = block and tonumber(block.height)
    if not color or not height or height <= 0 then return stripe:Hide() end
    stripe:SetHeight(height)
    stripe:SetColorTexture(color[1], color[2], color[3], 1)
    stripe:Show()
end
local function FlattenPOI(button)
    for _, key in ipairs({ "NormalTexture", "PushedTexture", "HighlightTexture", "Glow" }) do
        if button[key] then button[key]:SetAlpha(0) end
    end
    UpdateStripe(button)
    local icon = button.Display and button.Display.Icon
    if not icon then return end
    button.Display:SetScale(POI_SCALE)
    if not button.muiDropped then -- Display is centered on the button (POIButton.xml); offset in its own scale
        button.muiDropped = true
        button.Display:ClearAllPoints()
        button.Display:SetPoint("CENTER", button, "CENTER", 0, -POI_DROP / POI_SCALE)
    end
    -- tracked quest: Blizzard uses smaller brown dots - always use the normal ones
    if icon:GetAtlas() == "Quest-In-Progress-Icon-Brown" then icon:SetAtlas("Quest-In-Progress-Icon-yellow", true) end
    local style = button.GetStyle and button:GetStyle()
    if style == POIButtonUtil.Style.WorldQuest then
        icon:SetDesaturated(false)
        icon:SetVertexColor(1, 1, 1)
    else
        icon:SetDesaturated(true)
        icon:SetVertexColor(unpack(button:IsSelected() and ns.UI.ACCENT or ns.UI.MUTED))
    end
end

local function SkinPOIButton(button)
    if not button then return end
    if not button.muiHooked then
        button.muiHooked = true
        ns.Hook("Hook QuestTracker.lua:256", button, "UpdateButtonStyle", FlattenPOI)
    end
    FlattenPOI(button)
end

-- Texts: Blizzard colors -> mUI. Title light (tracked quest Surf Green), on hover Surf Green or white;
-- objectives gray, light on hover. Other colors (complete, failed) stay. Blizzard recolors on every
-- rebuild and hover, so recolor afterwards.
local function RecolorTitle(text, r, g, b)
    if text.muiRecoloring then return end
    local tracked = text:GetParent() and text:GetParent().poiIsSuperTracked
    local color
    if Same(r, g, b, OBJECTIVE_TRACKER_COLOR["Header"]) then
        color = tracked and ns.UI.ACCENT or ns.UI.TEXT
    elseif Same(r, g, b, OBJECTIVE_TRACKER_COLOR["HeaderHighlight"]) then
        color = tracked and { 1, 1, 1 } or ns.UI.ACCENT
    end
    if not color then return end
    text.muiRecoloring = true
    text:SetTextColor(unpack(color))
    text.muiRecoloring = false
end

-- Quest title 2 pt larger than the lines (follows Blizzard's Edit Mode text size). Set before the next
-- rebuild - Blizzard measures the height when the text is set.
local TITLE_EXTRA = 2
local titleTexts = setmetatable({}, { __mode = "k" })

local function ApplyTitleFont(text)
    local _, size = ObjectiveTrackerLineFont:GetFont()
    text:SetFont((ns.DEFAULT_FONT or ns.STYLE.font), (size or 12) + TITLE_EXTRA, "")
    text:SetShadowOffset(1, -1)
end

local function OnAddObjective(block, objectiveKey)
    SkinLine(block.usedLines and block.usedLines[objectiveKey])
end

-- hover: highlight the whole block (glyph, title, objectives)
local function AddBlockHover(block)
    if not (block.OnHeaderEnter and block.OnHeaderLeave) then return end
    local hover = block:CreateTexture(nil, "BACKGROUND")
    hover:SetPoint("TOPLEFT", block, "TOPLEFT", -ns.Snap(30), ns.Snap(3))
    hover:SetPoint("BOTTOMRIGHT", block, "BOTTOMRIGHT", 0, -ns.Snap(3))
    hover:SetColorTexture(1, 1, 1, 0.06)
    hover:Hide()
    ns.Hook("Hook QuestTracker.lua:302", block, "OnHeaderEnter", function() hover:Show() end)
    ns.Hook("Hook QuestTracker.lua:303", block, "OnHeaderLeave", function() hover:Hide() end)
end

local function OnAddBlock(_, block)
    if not block then return end
    SkinItemButton(block.ItemButton)
    if block.muiHooked then return end
    block.muiHooked = true
    AddBlockHover(block)
    if block.HeaderText then
        titleTexts[block.HeaderText] = true
        ApplyTitleFont(block.HeaderText)
        ns.Hook("Hook QuestTracker.lua:315", block.HeaderText, "SetTextColor", RecolorTitle)
        RecolorTitle(block.HeaderText, block.HeaderText:GetTextColor())
    end
    if block.AddObjective then ns.Hook("Hook QuestTracker.lua:318", block, "AddObjective", OnAddObjective) end
    for _, line in pairs(block.usedLines or {}) do SkinLine(line) end
    if block.AddPOIButton then
        ns.Hook("Hook QuestTracker.lua:321", block, "AddPOIButton", function(self) SkinPOIButton(self.poiButton) end)
        SkinPOIButton(block.poiButton)
    end
end

-- Title font before Blizzard measures: GetBlock hands out the block, SetHeader measures the title right
-- after. Skinning only in AddBlock (after the layout) left new titles one line too short (overlap).
local function OnGetBlock(module, id, template)
    local blocks = module.usedBlocks and module.usedBlocks[template or module.blockTemplate]
    local block = blocks and blocks[id]
    if block and block.HeaderText and not titleTexts[block.HeaderText] then
        titleTexts[block.HeaderText] = true
        ApplyTitleFont(block.HeaderText)
    end
end

-- Fonts and title hooks right at load: the tracker is built on login, before Setup runs (fonts swapped
-- afterwards wrap differently than Blizzard measured).
local earlyDone
local function EarlyFonts()
    if earlyDone or ns.IS_FOREVER or not (ObjectiveTrackerLineFont and ObjectiveTrackerHeaderFont) then return end
    earlyDone = true
    KeepFont(ObjectiveTrackerLineFont)
    ns.Hook("Hook QuestTracker.lua:EarlyFonts", ObjectiveTrackerLineFont, "SetFontObject", function()
        for text in pairs(titleTexts) do ApplyTitleFont(text) end
    end)
    KeepFont(ObjectiveTrackerHeaderFont, ns.UI.TEXT)
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        if module and module.GetBlock then ns.Hook("Hook QuestTracker.lua:GetBlock", module, "GetBlock", OnGetBlock) end
    end
end
EarlyFonts()

-- Flat progress/timer bars: remove border, rings, shine and flashes; mUI texture and border
local function FlattenBar(bar)
    if not bar or bar.muiSkinned then return end
    bar.muiSkinned = true
    local fill = bar:GetStatusBarTexture()
    for _, region in ipairs({ bar:GetRegions() }) do
        if region:IsObjectType("Texture") and region ~= fill and region ~= bar.Icon then
            region:SetTexture(nil)
        end
    end
    -- flash/shine animations live on child frames
    for _, child in ipairs({ bar:GetChildren() }) do child:SetAlpha(0) end
    bar:SetStatusBarTexture(ns.STYLE.barTexture)
    bar:SetStatusBarColor(unpack(ns.UI.ACCENT))
    ns.CreateBackground(bar)
    if bar.Icon then
        -- bonus objectives/world quests: icon right of the bar, square with 1 px border instead of a ring
        local icon = bar.Icon
        -- scenario bars: icon uses Blizzard's round mask, cropping fails there (then keep it round; an error
        -- must not abort the tracker build)
        pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92)
        icon:SetSize(bar:GetHeight() + ns.Snap(6), bar:GetHeight() + ns.Snap(6))
        icon:ClearAllPoints()
        icon:SetPoint("LEFT", bar, "RIGHT", ns.Snap(6), 0)
        local frame = CreateFrame("Frame", nil, bar)
        frame:SetAllPoints(icon)
        ns.AddBorder(frame, true)
        frame:SetShown(icon:IsShown())
        ns.Hook("Hook QuestTracker.lua:383", icon, "Show", function() frame:Show() end)
        ns.Hook("Hook QuestTracker.lua:384", icon, "Hide", function() frame:Hide() end)
    end
    if bar.Label then
        ns.SetFont(bar.Label, 11, "OUTLINE")
        bar.Label:ClearAllPoints()
        bar.Label:SetPoint("CENTER", bar, "CENTER")
    end
end

local function InChallengeMode()
    return select(10, C_Scenario.GetInfo()) == LE_SCENARIO_TYPE_CHALLENGE_MODE
end

-- Enemy forces in Mythic+ more precise: "62.47% - 287/460" instead of Blizzard's integer.
-- The absolute count is only in the text (quantityString); quantity is already the percentage.
local function ForcesText()
    local numCriteria = select(3, C_Scenario.GetStepInfo()) or 0
    for i = 1, numCriteria do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if info and info.isWeightedProgress and ns.Readable(info.quantityString) and info.quantityString then
            local current = tonumber(info.quantityString:match("%d+"))
            local total = info.totalQuantity
            if current and ns.Readable(total) and total and total > 0 then
                return ("%.2f%% · %d/%d"):format(current / total * 100, current, total)
            end
        end
    end
end

local function OnForcesValue(progress)
    if not InChallengeMode() or ns.db.mplusForces == "percent" then return end
    local text = ForcesText()
    if text then progress.Bar.Label:SetText(text) end
end

local function OnProgressBar(module, key)
    local progress = module.usedProgressBars and module.usedProgressBars[key]
    if not progress then return end
    FlattenBar(progress.Bar)
    if module == ScenarioObjectiveTracker and not progress.muiForces and progress.SetValue then
        progress.muiForces = true
        ns.Hook("Hook QuestTracker.lua:425", progress, "SetValue", OnForcesValue)
    end
end

local function OnTimerBar(module, key)
    local timer = module.usedTimerBars and module.usedTimerBars[key]
    if timer then FlattenBar(timer.Bar) end
end

-- small texture helpers (Mythic+, dungeon and delve headers)
local function Line(parent, layer, sub, r, g, b, a)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

-- 1 px rings for the tier plate: black outside, bronze inside
local function PlateRing(frame, inset, r, g, b)
    local px = ns.Snap(1)
    local top, bottom = Line(frame, "BORDER", 1, r, g, b), Line(frame, "BORDER", 1, r, g, b)
    local left, right = Line(frame, "BORDER", 1, r, g, b), Line(frame, "BORDER", 1, r, g, b)
    top:SetPoint("TOPLEFT", inset, -inset) top:SetPoint("TOPRIGHT", -inset, -inset) top:SetHeight(px)
    bottom:SetPoint("BOTTOMLEFT", inset, inset) bottom:SetPoint("BOTTOMRIGHT", -inset, inset) bottom:SetHeight(px)
    left:SetPoint("TOPLEFT", inset, -inset) left:SetPoint("BOTTOMLEFT", inset, inset) left:SetWidth(px)
    right:SetPoint("TOPRIGHT", -inset, -inset) right:SetPoint("BOTTOMRIGHT", -inset, inset) right:SetWidth(px)
end

-- Mythic+ header ------------------------------------------------------------------------------
--
-- Canvas draft "M1 neu" (13.12.). Blizzard reserves three parts for a key: the section header (the
-- dungeon name), the timer block (fixed 87 high - its height is a Lua field the layout reads, so
-- changing it would taint the tracker and lock quest items) and the objectives (bosses, enemy forces).
-- In a key these three are only made invisible - their space stays - and our own panel lies on top,
-- from the header's top to the objectives' bottom:
--   +----------------------------------+
--   | Nalorakk's Den             [+12] |  <- name, key level on a square bronze plate
--   | 24:13  of 33:00                  |  <- elapsed (large), limit
--   |        +2 2:11 left              |     next chest still reachable
--   | [##########|#####|------]        |  <- elapsed; marks where +3 / +2 run out
--   |            +3    +2              |
--   | Enemies                   64 %   |
--   | [#############--------]          |
--   | [#][#][#]       Deaths 3 (-15s)  |
--   | -------------------------------- |
--   | [x] Boss one             8:42    |  <- one row per boss, kill time
--   +----------------------------------+
-- The demo (settings preview) uses the same panel with fixed values.
local MPLUS_TIERS = { -- share of time left -> color
    { 0.4, { 0.557, 0.796, 0.706 } }, -- +3: Surf Green
    { 0.2, { 0.95, 0.8, 0.3 } },      -- +2
    { 0.001, { 1, 0.55, 0.2 } },      -- +1
    { 0, { 0.9, 0.25, 0.25 } },       -- out of time
}
local CHESTS = { { 3, 0.4 }, { 2, 0.2 } } -- chest, share of the time that must be left
local PLATE_TEXT = { 0.91, 0.83, 0.66 }
local FORCES_COLOR = { 0.70, 0.60, 0.45 }
local function Hex(color) return ("|cff%02x%02x%02x"):format(color[1] * 255, color[2] * 255, color[3] * 255) end
local function Display() return ns.DisplayFont and ns.DisplayFont() or (ns.DEFAULT_FONT or ns.STYLE.font) end

local function Text(parent, size, display, justify)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFont(display and Display() or (ns.DEFAULT_FONT or ns.STYLE.font), size, "")
    text:SetShadowOffset(1, -1)
    text:SetJustifyH(justify or "LEFT")
    text:SetTextColor(unpack(ns.UI.TEXT))
    return text
end

local function FlatBar(parent, color)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetHeight(ns.Snap(7))
    bar:SetStatusBarTexture(ns.STYLE.barTexture)
    bar:SetStatusBarColor(unpack(color))
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.04, 0.042, 0.046, 1)
    ns.AddBorder(bar)
    return bar
end

-- measures from the canvas draft "M1 neu" (drawn at double size, halved here)
local MP_PAD_X, MP_PAD_TOP = 12, 10
local MP_HEIGHT = 181         -- name 10-38, groove 45, time 54-86, bar 89-97, marks to 111, enemies 118-141, affixes 148-166
local MP_BOSS_ROW, MP_BOSS_GAP = 15, 8

local function BuildMplusPanel(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetHeight(ns.Snap(MP_HEIGHT))
    local fill = Line(p, "BACKGROUND", 1, 0.086, 0.075, 0.059, 1)
    fill:SetAllPoints()
    ns.AddDeepShell(p, ns.Snap(2))
    local padX = ns.Snap(MP_PAD_X)

    -- row 1: name left, key level on the bronze plate right (as high as the row)
    local plate = CreateFrame("Frame", nil, p)
    plate:SetSize(ns.Snap(30), ns.Snap(30)) -- square (Benny)
    plate:SetPoint("TOPRIGHT", p, "TOPRIGHT", -padX, -ns.Snap(MP_PAD_TOP))
    local plateFill = plate:CreateTexture(nil, "BACKGROUND")
    plateFill:SetAllPoints()
    plateFill:SetColorTexture(1, 1, 1, 1)
    plateFill:SetGradient("VERTICAL", CreateColor(0.08, 0.07, 0.06, 1), CreateColor(0.16, 0.14, 0.12, 1))
    PlateRing(plate, 0, 0, 0, 0)
    PlateRing(plate, ns.Snap(1), 0.38, 0.29, 0.18)
    PlateRing(plate, ns.Snap(2), 0.54, 0.42, 0.27)
    p.level = Text(plate, 13, true, "CENTER")
    p.level:SetTextColor(unpack(PLATE_TEXT))
    p.level:SetPoint("CENTER", plate, "CENTER", 0, 0)
    p.name = Text(p, 17, true)
    p.name:SetPoint("LEFT", p, "TOPLEFT", padX, -ns.Snap(MP_PAD_TOP + 14))
    p.name:SetPoint("RIGHT", plate, "LEFT", -ns.Snap(8), 0)
    p.name:SetWordWrap(false)
    local dark = Line(p, "ARTWORK", 1, 0, 0, 0, 0.9)
    dark:SetPoint("TOPLEFT", p, "TOPLEFT", padX, -ns.Snap(45))
    dark:SetPoint("TOPRIGHT", p, "TOPRIGHT", -padX, -ns.Snap(45))
    dark:SetHeight(ns.Snap(1))
    local lit = Line(p, "ARTWORK", 1, 0.23, 0.23, 0.24, 1)
    lit:SetPoint("TOPLEFT", dark, "BOTTOMLEFT")
    lit:SetPoint("TOPRIGHT", dark, "BOTTOMRIGHT")
    lit:SetHeight(ns.Snap(1))

    -- row 2: elapsed large left; limit and next chest right-aligned at the right edge
    p.time = Text(p, 32, true)
    p.time:SetPoint("TOPLEFT", p, "TOPLEFT", padX, -ns.Snap(54))
    p.limit = Text(p, 10, false, "RIGHT")
    p.limit:SetTextColor(unpack(ns.UI.MUTED))
    p.limit:SetPoint("TOPRIGHT", p, "TOPRIGHT", -padX, -ns.Snap(57))
    p.chest = Text(p, 10, false, "RIGHT")
    p.chest:SetPoint("TOPRIGHT", p.limit, "BOTTOMRIGHT", 0, -ns.Snap(3))

    -- row 3: timer bar, marks where +3 / +2 run out, labels below
    p.bar = FlatBar(p, ns.UI.ACCENT)
    p.bar:SetHeight(ns.Snap(8))
    p.bar:SetPoint("TOPLEFT", p, "TOPLEFT", padX, -ns.Snap(95))
    p.bar:SetPoint("TOPRIGHT", p, "TOPRIGHT", -padX, -ns.Snap(95))
    for _, c in ipairs(CHESTS) do
        local share = 1 - c[2]
        local mark = p.bar:CreateTexture(nil, "OVERLAY")
        mark:SetColorTexture(unpack(PLATE_TEXT))
        mark:SetWidth(ns.Snap(1))
        mark:SetPoint("TOP", p.bar, "TOP", 0, ns.Snap(3))
        mark:SetPoint("BOTTOM", p.bar, "BOTTOM", 0, -ns.Snap(3))
        local label = Text(p, 9, false, "CENTER")
        label:SetTextColor(unpack(FORCES_COLOR))
        label:SetText("+" .. c[1])
        local function Place(bar)
            mark:SetPoint("LEFT", bar, "LEFT", bar:GetWidth() * share, 0)
            label:SetPoint("TOP", bar, "BOTTOMLEFT", bar:GetWidth() * share, -ns.Snap(3))
        end
        Place(p.bar)
        ns.HookScript(p.bar, "OnSizeChanged", "OnSizeChanged QuestTracker.lua:mplusMark", Place)
    end

    -- row 4: enemies label + value, bar
    p.forcesLabel = Text(p, 11)
    p.forcesLabel:SetTextColor(unpack(ns.UI.MUTED))
    p.forcesLabel:SetText(L["Enemies"])
    p.forcesLabel:SetPoint("TOPLEFT", p, "TOPLEFT", padX, -ns.Snap(124))
    p.forcesValue = Text(p, 11, false, "RIGHT")
    p.forcesValue:SetFont(ns.BOLD_FONT or (ns.DEFAULT_FONT or ns.STYLE.font), 11, "")
    p.forcesValue:SetPoint("TOPRIGHT", p, "TOPRIGHT", -padX, -ns.Snap(124))
    p.forces = FlatBar(p, FORCES_COLOR)
    p.forces:SetHeight(ns.Snap(6))
    p.forces:SetMinMaxValues(0, 100)
    p.forces:SetPoint("TOPLEFT", p, "TOPLEFT", padX, -ns.Snap(141))
    p.forces:SetPoint("TOPRIGHT", p, "TOPRIGHT", -padX, -ns.Snap(141))

    -- row 5: affixes left, deaths right
    p.affixes = {}
    p.deaths = Text(p, 11, false, "RIGHT")
    p.deaths:SetPoint("RIGHT", p, "TOPRIGHT", -padX, -ns.Snap(163))

    p.bosses = {}
    return p
end

local function AffixIcon(p, i)
    local icon = p.affixes[i]
    if icon then return icon end
    icon = CreateFrame("Frame", nil, p)
    icon:SetSize(ns.Snap(18), ns.Snap(18))
    icon:SetPoint("TOPLEFT", p, "TOPLEFT", ns.Snap(MP_PAD_X) + (i - 1) * ns.Snap(22), -ns.Snap(154))
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ns.AddBorder(icon, true)
    icon:EnableMouse(true)
    ns.SetScript(icon, "OnEnter", "OnEnter QuestTracker.lua:mplusAffix", function(self)
        if not self.affixID then return end
        local name, description = C_ChallengeMode.GetAffixInfo(self.affixID)
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetText(name or "")
        if description then GameTooltip:AddLine(description, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    ns.SetScript(icon, "OnLeave", "OnLeave QuestTracker.lua:mplusAffix", GameTooltip_Hide)
    p.affixes[i] = icon
    return icon
end

-- bosses below the plate as plain objective rows (like the draft): check or square, name, kill time
local function BossRow(p, i)
    local row = p.bosses[i]
    if row then return row end
    row = CreateFrame("Frame", nil, p:GetParent())
    row:SetHeight(ns.Snap(MP_BOSS_ROW))
    row:SetPoint("TOPLEFT", p, "BOTTOMLEFT", ns.Snap(6), -ns.Snap(MP_BOSS_GAP) - (i - 1) * ns.Snap(MP_BOSS_ROW))
    row:SetPoint("RIGHT", p, "RIGHT", -ns.Snap(4), 0)
    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetPoint("LEFT")
    row.time = Text(row, 11, false, "RIGHT")
    row.time:SetPoint("RIGHT")
    row.name = Text(row, 11)
    row.name:SetPoint("LEFT", row, "LEFT", ns.Snap(16), 0)
    row.name:SetPoint("RIGHT", row.time, "LEFT", -ns.Snap(6), 0)
    row.name:SetWordWrap(false)
    p.bosses[i] = row
    return row
end

-- data = { name, level, elapsed, limit, deaths, lost, forces (percent), forcesText, affixes = { ids },
--          bosses = { { name, done, time } } }
local function UpdateMplusPanel(p, d)
    p.name:SetText(d.name or "")
    p.level:SetText(d.level and ("+" .. d.level) or "")
    local elapsed, limit = d.elapsed or 0, d.limit or 0
    if limit > 0 then
        local timeLeft = math.max(0, limit - elapsed)
        local share = timeLeft / limit
        local color = MPLUS_TIERS[#MPLUS_TIERS][2]
        for _, tier in ipairs(MPLUS_TIERS) do
            if share >= tier[1] then color = tier[2] break end
        end
        p.bar:SetMinMaxValues(0, limit)
        p.bar:SetValue(math.min(elapsed, limit))
        p.bar:SetStatusBarColor(unpack(color))
        p.time:SetText(SecondsToClock(elapsed))
        p.time:SetTextColor(unpack(timeLeft > 0 and ns.UI.TEXT or MPLUS_TIERS[#MPLUS_TIERS][2]))
        p.limit:SetText(L["of %s"]:format(SecondsToClock(limit)))
        local chest = ""
        if ns.db.mplusChests ~= false then
            for i, c in ipairs(CHESTS) do
                local left = timeLeft - c[2] * limit
                if left > 0 then
                    chest = Hex(MPLUS_TIERS[i][2]) .. L["+%d: %s left"]:format(c[1], SecondsToClock(left)) .. "|r"
                    break
                end
            end
        end
        p.chest:SetText(chest)
    end
    p.forces:SetValue(math.min(d.forces or 0, 100))
    p.forcesValue:SetText(("%.0f %%"):format(d.forces or 0)) -- like the draft: percent only
    for i, id in ipairs(d.affixes or {}) do
        local icon = AffixIcon(p, i)
        local _, _, fileID = C_ChallengeMode.GetAffixInfo(id)
        icon.affixID = id
        icon.tex:SetTexture(fileID)
        icon:Show()
    end
    for i = #(d.affixes or {}) + 1, #p.affixes do p.affixes[i]:Hide() end
    if d.deaths and d.deaths > 0 then
        local text = ("|cff999890%s|r %d"):format(L["Deaths"], d.deaths)
        if d.lost and d.lost > 0 then text = text .. (" |cff999890(-%d s)|r"):format(d.lost) end
        p.deaths:SetText(text)
    else
        p.deaths:SetText("")
    end
    local showTimes = ns.db.mplusSplits ~= false
    if p.noBosses then return end -- real key: Blizzard's own objective list stays below the plate
    for i, boss in ipairs(d.bosses or {}) do
        local row = BossRow(p, i)
        row.name:SetText(boss.name or "")
        row.name:SetTextColor(unpack(boss.done and ns.UI.ACCENT or ns.UI.MUTED))
        row.time:SetText(showTimes and boss.time and SecondsToClock(boss.time) or "")
        row.time:SetTextColor(unpack(ns.UI.ACCENT))
        if boss.done then -- the tracker's own check (flat, Surf Green)
            ns.SetIcon(row.mark, "Check")
            row.mark:SetSize(ns.Snap(11), ns.Snap(11))
            row.mark:SetVertexColor(unpack(ns.UI.ACCENT))
        else -- the tracker's square objective nub
            row.mark:SetColorTexture(1, 1, 1, 1)
            row.mark:SetSize(ns.Snap(6), ns.Snap(6))
            row.mark:SetVertexColor(unpack(ns.UI.MUTED))
        end
        row:SetShown(p:IsShown())
    end
    for i = #(d.bosses or {}) + 1, #p.bosses do p.bosses[i]:Hide() end
end

-- the panel's natural height for n bosses (demo; in the tracker it spans Blizzard's reserved space)
local function MplusPanelHeight(bosses)
    return ns.Snap(MP_HEIGHT + MP_BOSS_GAP + bosses * MP_BOSS_ROW)
end

-- Boss splits: when each objective (boss) was completed, right in its line. The lines are Blizzard's
-- (shared pool) - mUI only adds its own font string and hides it when the line returns to the pool,
-- so it doesn't show up in quest lines.
local splits = {} -- objective index -> seconds since start (true = completed before load)

local function ChallengeElapsed()
    for i = 1, select("#", GetWorldElapsedTimers()) do
        local timerID = select(i, GetWorldElapsedTimers())
        local _, elapsed, kind = GetWorldElapsedTime(timerID)
        if kind == Enum.WorldElapsedTimerTypes.ChallengeMode and ns.Readable(elapsed) then return elapsed end
    end
end

local function SplitText(line)
    if not line.muiSplit then
        line.muiSplit = ns.CreateText(line, 11, "RIGHT", "OUTLINE")
        line.muiSplit:SetPoint("RIGHT", line, "RIGHT", 0, 0)
        line.muiSplit:SetTextColor(unpack(ns.UI.ACCENT))
    end
    return line.muiSplit
end

local function UpdateSplits(module, numCriteria)
    if not InChallengeMode() or not numCriteria then return end
    local show = ns.db.mplusSplits ~= false
    local elapsed = ChallengeElapsed()
    for i = 1, numCriteria do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if info and not info.isWeightedProgress then
            if info.completed and splits[i] == nil then splits[i] = elapsed or true end
            local line = module.ObjectivesBlock:GetExistingLine(i)
            if line then
                local time = splits[i]
                local text = SplitText(line)
                text:SetText(type(time) == "number" and SecondsToClock(time) or "")
                text:SetShown(show)
            end
        end
    end
end

-- Scenario and delve header ------------------------------------------------------------------
--
-- Normal scenarios: Blizzard's StageBlock ("Stage 2/3" + name) - gold art removed, mUI panel as wide
-- as the header. Delves etc.: own header widgets (tier, affixes, reward), all of which go through
-- UIWidgetBaseScenarioHeaderTemplateMixin.Setup - same treatment after it.
-- Visuals only: hide textures, font/color, own background behind.
local function AddPanel(frame, header)
    if frame.muiPanel then return frame.muiPanel end
    local panel = CreateFrame("Frame", nil, frame)
    panel:SetPoint("TOP", frame, "TOP", 0, -ns.Snap(2))
    panel:SetPoint("BOTTOM", frame, "BOTTOM", 0, ns.Snap(2))
    panel:SetPoint("LEFT", header or frame, "LEFT")
    panel:SetPoint("RIGHT", header or frame, "RIGHT")
    panel:SetFrameLevel(math.max(frame:GetFrameLevel() - 1, 0))
    ns.CreateBackground(panel)
    frame.muiPanel = panel
    return panel
end

local function KeepFace(text, color)
    if not text then return end
    local _, size = text:GetFont()
    text:SetFont((ns.DEFAULT_FONT or ns.STYLE.font), size or 14, "")
    text:SetShadowOffset(1, -1)
    if color then text:SetTextColor(unpack(color)) end
end

local SkinDungeonStage -- dungeon header (draft D1), defined below with the delve header parts

local function SkinStageBlock()
    local block = ScenarioObjectiveTracker.StageBlock
    if not block then return end
    for _, key in ipairs({ "NormalBG", "FinalBG", "GlowTexture", "ThemeOverlay" }) do
        if block[key] then block[key]:SetAlpha(0) end
    end
    AddPanel(block, ScenarioObjectiveTracker.Header)
    -- Blizzard resets text and color on every stage
    local function Restyle(self)
        KeepFace(self.Stage, ns.UI.ACCENT)
        KeepFace(self.Name, ns.UI.TEXT)
        if SkinDungeonStage then SkinDungeonStage(self) end
    end
    ns.Hook("Hook QuestTracker.lua:802", block, "UpdateStageBlock", Restyle)
    -- boss pips follow the criteria (kills)
    if ScenarioObjectiveTracker.UpdateCriteria then
        ns.Hook("Hook QuestTracker.lua:dungeonCriteria", ScenarioObjectiveTracker, "UpdateCriteria", function()
            if SkinDungeonStage then SkinDungeonStage(block) end
        end)
    end
    Restyle(block) -- already built (e.g. /reload inside a scenario)
end

-- Affix icons and currencies (lives) in the header: square, cropped, 1 px border instead of ring and
-- round mask; numbers in mUI font. Blizzard creates them from a pool on every Setup.
local skinnedParts = setmetatable({}, { __mode = "k" })

local function SkinHeaderParts(widget)
    for spell in (widget.spellPool and widget.spellPool:EnumerateActive() or nop) do
        if not skinnedParts[spell] and spell.Icon then
            skinnedParts[spell] = true
            for _, mask in ipairs({ spell.IconMask, spell.CircleMask }) do
                if mask then spell.Icon:RemoveMaskTexture(mask) end
            end
            pcall(spell.Icon.SetTexCoord, spell.Icon, 0.08, 0.92, 0.08, 0.92) -- in case it is still masked
            local border = CreateFrame("Frame", nil, spell)
            border:SetAllPoints(spell.Icon)
            ns.AddBorder(border, true)
        end
        if spell.Border then spell.Border:SetAlpha(0) end -- Blizzard resets the ring on every Setup
        if spell.DebuffBorder then spell.DebuffBorder:SetAlpha(0) end
        KeepFace(spell.StackCount)
    end
    for currency in (widget.currencyPool and widget.currencyPool:EnumerateActive() or nop) do
        KeepFace(currency.Text)
    end
    if widget.muiDelve and widget.muiUpdateHearts then widget.muiUpdateHearts(widget, widget.muiDelve) end
end

-- Delve header (canvas draft A, 13.12.): Blizzard's delve art zoomed past its painted border under a
-- dark veil, iron shell; small "DELVE" over the name in the display font, tier on a bronze-rimmed
-- plate on the right, groove, affixes left and lives as single hearts right (draft C). Only visuals:
-- Blizzard's own frames are re-anchored after its Setup, never rebuilt.
local DELVE_ART = "delves-scenario-frame"
local ART_CROP_X, ART_CROP_Y = 0.1, 0.2   -- share cut off each side (the painted frame)
local MAX_HEARTS = 10                     -- more lives: Blizzard's icon + number stays


local function DelvePanel(widget)
    if widget.muiDelve then return widget.muiDelve end
    local header = ScenarioObjectiveTracker.Header
    local panel = CreateFrame("Frame", nil, widget)
    panel:SetPoint("TOP", widget, "TOP", 0, -ns.Snap(2))
    panel:SetPoint("BOTTOM", widget, "BOTTOM", 0, ns.Snap(2))
    panel:SetPoint("LEFT", header or widget, "LEFT", ns.Snap(4), 0)
    panel:SetPoint("RIGHT", header or widget, "RIGHT", -ns.Snap(4), 0)
    panel:SetFrameLevel(math.max(widget:GetFrameLevel() - 1, 0))

    local art = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
    art:SetAllPoints()
    local info = C_Texture.GetAtlasInfo(DELVE_ART)
    if info then
        art:SetAtlas(DELVE_ART)
        local l, r = info.leftTexCoord, info.rightTexCoord
        local t, b = info.topTexCoord, info.bottomTexCoord
        art:SetTexCoord(l + (r - l) * ART_CROP_X, r - (r - l) * ART_CROP_X, t + (b - t) * ART_CROP_Y, b - (b - t) * ART_CROP_Y)
    else
        art:SetColorTexture(unpack(ns.STYLE.panelColor))
    end
    local veil = Line(panel, "BACKGROUND", 2, 0.04, 0.035, 0.03, 0.62)
    veil:SetAllPoints()
    ns.AddDeepShell(panel, ns.Snap(2))

    -- groove between name and the affix row
    local dark = Line(panel, "ARTWORK", 1, 0, 0, 0, 0.9)
    dark:SetPoint("TOPLEFT", panel, "TOPLEFT", ns.Snap(10), -ns.Snap(46))
    dark:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -ns.Snap(10), -ns.Snap(46))
    dark:SetHeight(ns.Snap(1))
    local lit = Line(panel, "ARTWORK", 1, 0.23, 0.23, 0.24, 1)
    lit:SetPoint("TOPLEFT", dark, "BOTTOMLEFT")
    lit:SetPoint("TOPRIGHT", dark, "BOTTOMRIGHT")
    lit:SetHeight(ns.Snap(1))

    local kind = panel:CreateFontString(nil, "OVERLAY")
    kind:SetFont(ns.DEFAULT_FONT or ns.STYLE.font, 9, "")
    kind:SetTextColor(unpack(ns.UI.MUTED))
    kind:SetShadowOffset(1, -1)
    kind:SetText(L["Delve"]:upper())
    kind:SetPoint("TOPLEFT", panel, "TOPLEFT", ns.Snap(12), -ns.Snap(7))

    -- tier plate
    local plate = CreateFrame("Frame", nil, widget)
    plate:SetSize(ns.Snap(38), ns.Snap(38))
    plate:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -ns.Snap(8), -ns.Snap(4))
    local fill = plate:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(1, 1, 1, 1)
    fill:SetGradient("VERTICAL", CreateColor(0.08, 0.07, 0.06, 1), CreateColor(0.16, 0.14, 0.12, 1))
    PlateRing(plate, 0, 0, 0, 0)
    PlateRing(plate, ns.Snap(1), 0.38, 0.29, 0.18)
    PlateRing(plate, ns.Snap(2), 0.54, 0.42, 0.27)
    local plateLabel = plate:CreateFontString(nil, "OVERLAY")
    plateLabel:SetFont(ns.DEFAULT_FONT or ns.STYLE.font, 8, "")
    plateLabel:SetTextColor(0.70, 0.60, 0.45)
    plateLabel:SetText((L["Tier"]):upper())
    plateLabel:SetPoint("TOP", plate, "TOP", 0, -ns.Snap(5))

    widget.muiDelve = { panel = panel, plate = plate, hearts = {} }
    return widget.muiDelve
end

-- lives as single hearts when there is exactly one currency (the lives) with a readable count
local function UpdateHearts(widget, delve)
    for _, heart in ipairs(delve.hearts) do heart:Hide() end
    local only, count
    for currency in (widget.currencyPool and widget.currencyPool:EnumerateActive() or nop) do
        if only then only = nil count = nil break end
        only = currency
        local text = currency.Text and currency.Text:GetText()
        count = not issecretvalue(text) and tonumber(text) or nil
    end
    local show = only and count and count >= 0 and count <= MAX_HEARTS
    if only then
        if only.Icon then only.Icon:SetAlpha(show and 0 or 1) end
        if only.Text then only.Text:SetAlpha(show and 0 or 1) end
    end
    if not show then return end
    local size, gap = ns.Snap(13), ns.Snap(2)
    for i = 1, count do
        local heart = delve.hearts[i]
        if not heart then
            heart = delve.panel:CreateTexture(nil, "OVERLAY")
            heart:SetAtlas("delves-scenario-heart-icon")
            heart:SetSize(size, size)
            delve.hearts[i] = heart
        end
        heart:ClearAllPoints()
        heart:SetPoint("RIGHT", delve.panel, "BOTTOMRIGHT", -ns.Snap(10) - (i - 1) * (size + gap), ns.Snap(17))
        heart:Show()
    end
end

local function SkinDelveHeader(widget)
    local delve = DelvePanel(widget)
    local text = widget.HeaderText
    if text then
        local _, size = text:GetFont()
        text:SetFont(ns.DisplayFont and ns.DisplayFont() or (ns.DEFAULT_FONT or ns.STYLE.font), math.max(size or 15, 15), "")
        text:SetTextColor(unpack(ns.UI.TEXT))
        text:SetShadowOffset(1, -1)
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", delve.panel, "TOPLEFT", ns.Snap(12), -ns.Snap(17))
        text:SetPoint("RIGHT", delve.plate, "LEFT", -ns.Snap(8), 0)
        text:SetHeight(ns.Snap(24))
    end
    local tier = widget.TierFrame
    if tier then
        if tier.Flag then tier.Flag:SetAlpha(0) end
        tier:ClearAllPoints()
        tier:SetPoint("CENTER", delve.plate, "CENTER")
        if tier.Text then
            tier.Text:SetFont(ns.DisplayFont and ns.DisplayFont() or (ns.DEFAULT_FONT or ns.STYLE.font), 17, "")
            tier.Text:SetTextColor(0.91, 0.83, 0.66)
            tier.Text:SetShadowOffset(1, -1)
            tier.Text:ClearAllPoints()
            tier.Text:SetPoint("CENTER", delve.plate, "CENTER", 0, -ns.Snap(5))
        end
    end
    if widget.SpellContainer then
        widget.SpellContainer:ClearAllPoints()
        widget.SpellContainer:SetPoint("LEFT", delve.panel, "BOTTOMLEFT", ns.Snap(12), ns.Snap(17))
    end
    widget.muiUpdateHearts = UpdateHearts -- the delve Setup adds the lives after this hook
    UpdateHearts(widget, delve)
end

-- Dungeon header (canvas draft D1, 13.12.): same iron plate as the delve header, small "DUNGEON" over the
-- name, difficulty as one letter on the bronze plate (Benny: "H", not "Heroic"), groove, one pip per boss
-- (Surf Green = killed) and "Bosses 1/3". Only in normal/heroic/mythic 0 dungeons; Mythic+ and other
-- scenarios keep their own look. Data: GetInstanceInfo and the scenario criteria (bosses = criteria
-- without weighted progress).
local DIFFICULTY_LETTER = { [1] = "N", [2] = "H", [23] = "M", [24] = "TW", [33] = "TW", [150] = "N", [173] = "N", [174] = "H" }
local MAX_PIPS = 8

local function InDungeon()
    local _, instanceType, difficultyID = GetInstanceInfo()
    if instanceType ~= "party" or difficultyID == 8 then return false end
    if C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive and C_ChallengeMode.IsChallengeModeActive() then return false end
    return true, difficultyID
end

local function Bosses()
    -- same call as Blizzard's scenario tracker (UpdateCriteria): third value = number of criteria
    local numCriteria = C_Scenario and C_Scenario.GetStepInfo and select(3, C_Scenario.GetStepInfo())
    if issecretvalue(numCriteria) or type(numCriteria) ~= "number" then numCriteria = 0 end
    local total, done = 0, 0
    for i = 1, numCriteria do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if info and not issecretvalue(info.isWeightedProgress) and not info.isWeightedProgress then
            total = total + 1
            if not issecretvalue(info.completed) and info.completed then done = done + 1 end
        end
    end
    return done, total
end

local function DungeonParts(block)
    if block.muiDungeon then return block.muiDungeon end
    local d = {}
    local panel = CreateFrame("Frame", nil, block)
    panel:SetPoint("TOP", block, "TOP", 0, -ns.Snap(2))
    panel:SetPoint("BOTTOM", block, "BOTTOM", 0, ns.Snap(2))
    local header = ScenarioObjectiveTracker.Header
    panel:SetPoint("LEFT", header or block, "LEFT", ns.Snap(4), 0)
    panel:SetPoint("RIGHT", header or block, "RIGHT", -ns.Snap(4), 0)
    panel:SetFrameLevel(math.max(block:GetFrameLevel() - 1, 0))
    local fill = Line(panel, "BACKGROUND", 1, 0.086, 0.075, 0.059, 1)
    fill:SetAllPoints()
    ns.AddDeepShell(panel, ns.Snap(2))
    local dark = Line(panel, "ARTWORK", 1, 0, 0, 0, 0.9)
    dark:SetPoint("TOPLEFT", panel, "TOPLEFT", ns.Snap(10), -ns.Snap(46))
    dark:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -ns.Snap(10), -ns.Snap(46))
    dark:SetHeight(ns.Snap(1))
    local lit = Line(panel, "ARTWORK", 1, 0.23, 0.23, 0.24, 1)
    lit:SetPoint("TOPLEFT", dark, "BOTTOMLEFT")
    lit:SetPoint("TOPRIGHT", dark, "BOTTOMRIGHT")
    lit:SetHeight(ns.Snap(1))

    local kind = panel:CreateFontString(nil, "OVERLAY")
    kind:SetFont(ns.DEFAULT_FONT or ns.STYLE.font, 9, "")
    kind:SetTextColor(unpack(ns.UI.MUTED))
    kind:SetShadowOffset(1, -1)
    kind:SetText((L["Dungeon"]):upper())
    kind:SetPoint("TOPLEFT", panel, "TOPLEFT", ns.Snap(12), -ns.Snap(7))

    local plate = CreateFrame("Frame", nil, panel)
    plate:SetSize(ns.Snap(32), ns.Snap(32))
    plate:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -ns.Snap(8), -ns.Snap(7))
    local plateFill = plate:CreateTexture(nil, "BACKGROUND")
    plateFill:SetAllPoints()
    plateFill:SetColorTexture(1, 1, 1, 1)
    plateFill:SetGradient("VERTICAL", CreateColor(0.08, 0.07, 0.06, 1), CreateColor(0.16, 0.14, 0.12, 1))
    PlateRing(plate, 0, 0, 0, 0)
    PlateRing(plate, ns.Snap(1), 0.38, 0.29, 0.18)
    PlateRing(plate, ns.Snap(2), 0.54, 0.42, 0.27)
    local letter = plate:CreateFontString(nil, "OVERLAY")
    letter:SetFont(ns.DisplayFont and ns.DisplayFont() or (ns.DEFAULT_FONT or ns.STYLE.font), 16, "")
    letter:SetTextColor(0.91, 0.83, 0.66)
    letter:SetShadowOffset(1, -1)
    letter:SetPoint("CENTER", plate, "CENTER", 0, 0)

    local count = panel:CreateFontString(nil, "OVERLAY")
    count:SetFont(ns.DEFAULT_FONT or ns.STYLE.font, 12, "")
    count:SetShadowOffset(1, -1)
    count:SetPoint("RIGHT", panel, "BOTTOMRIGHT", -ns.Snap(10), ns.Snap(17))

    d.pips = {}
    for i = 1, MAX_PIPS do
        local pip = CreateFrame("Frame", nil, panel)
        pip:SetSize(ns.Snap(11), ns.Snap(11))
        pip:SetPoint("LEFT", panel, "BOTTOMLEFT", ns.Snap(12) + (i - 1) * ns.Snap(16), ns.Snap(17))
        pip.fill = pip:CreateTexture(nil, "ARTWORK")
        pip.fill:SetAllPoints()
        for _, edge in ipairs(ns.AddBorder(pip, true)) do edge:SetVertexColor(unpack(ns.Material().item)) end
        d.pips[i] = pip
    end
    d.panel, d.plate, d.letter, d.count = panel, plate, letter, count
    block.muiDungeon = d
    return d
end

SkinDungeonStage = function(block)
    local inDungeon, difficultyID = InDungeon()
    local d = block.muiDungeon
    if not inDungeon then
        if d then d.panel:Hide() end
        if block.muiPanel then block.muiPanel:Show() end
        if block.Stage then block.Stage:SetAlpha(1) end -- Blizzard re-anchors both on its next update
        if block.Name then block.Name:SetAlpha(1) end
        return
    end
    d = DungeonParts(block)
    d.panel:Show()
    if block.muiPanel then block.muiPanel:Hide() end
    -- the dungeon name: Blizzard puts it into Stage (stage text suppressed) or into Name
    local nameText = block.Name and block.Name:GetText()
    local target = (nameText and nameText ~= "") and block.Name or block.Stage
    local other = target == block.Name and block.Stage or block.Name
    if other then other:SetAlpha(0) end
    if target then
        target:SetAlpha(1)
        target:SetFont(ns.DisplayFont and ns.DisplayFont() or (ns.DEFAULT_FONT or ns.STYLE.font), 15, "")
        target:SetTextColor(unpack(ns.UI.TEXT))
        target:SetShadowOffset(1, -1)
        target:ClearAllPoints()
        target:SetPoint("TOPLEFT", d.panel, "TOPLEFT", ns.Snap(12), -ns.Snap(17))
        target:SetPoint("RIGHT", d.plate, "LEFT", -ns.Snap(8), 0)
        target:SetHeight(ns.Snap(24))
        target:SetJustifyV("MIDDLE")
    end
    local _, _, _, difficultyName = GetInstanceInfo()
    d.letter:SetText(DIFFICULTY_LETTER[difficultyID] or (difficultyName and difficultyName:sub(1, 1)) or "")
    local done, total = Bosses()
    for i, pip in ipairs(d.pips) do
        pip:SetShown(i <= total)
        if i <= done then pip.fill:SetColorTexture(unpack(ns.UI.ACCENT)) else pip.fill:SetColorTexture(0.04, 0.042, 0.046, 1) end
    end
    d.count:SetShown(total > 0)
    d.count:SetText(("|cff999890%s|r %d/%d"):format(L["Bosses"], done, total))
end

local function SkinScenarioHeaderWidget(widget)
    if not widget or not widget.Frame then return end
    -- parts (affixes, lives) are created in Setup after this hook: own hook per widget
    if not skinnedParts[widget] and widget.Setup then
        skinnedParts[widget] = true
        ns.Hook("Hook QuestTracker.lua:1115", widget, "Setup", SkinHeaderParts)
    end
    SkinHeaderParts(widget)
    widget.Frame:SetAlpha(0)
    if widget.DecorationBottomLeft then widget.DecorationBottomLeft:SetAlpha(0) end
    if widget.ThemeOverlay then widget.ThemeOverlay:SetAlpha(0) end
    if widget.TierFrame then return SkinDelveHeader(widget) end -- delves: own look
    AddPanel(widget, ScenarioObjectiveTracker.Header)
    KeepFace(widget.HeaderText, ns.UI.ACCENT)
end

local function SetupScenarioHeader()
    if ScenarioObjectiveTracker then SkinStageBlock() end
    if UIWidgetBaseScenarioHeaderTemplateMixin and UIWidgetBaseScenarioHeaderTemplateMixin.Setup then
        ns.Hook("Hook QuestTracker.lua:1129", UIWidgetBaseScenarioHeaderTemplateMixin, "Setup", SkinScenarioHeaderWidget)
    end
    -- existing header widgets (e.g. /reload inside a delve: Blizzard builds them before our hook and
    -- only rebuilds on the next change)
    local container = ScenarioObjectiveTracker and ScenarioObjectiveTracker.StageBlock
        and ScenarioObjectiveTracker.StageBlock.WidgetContainer
    for _, widget in pairs(container and container.widgetFrames or {}) do
        if widget.Frame and widget.HeaderText then SkinScenarioHeaderWidget(widget) end
    end
end

local function SetupSplits()
    if not (ScenarioObjectiveTracker and ScenarioObjectiveTracker.UpdateCriteria) then return end
    ns.Hook("Hook QuestTracker.lua:1142", ScenarioObjectiveTracker, "UpdateCriteria", UpdateSplits)
    if ObjectiveTrackerManager and ObjectiveTrackerManager.ReleaseFrame then
        ns.Hook("Hook QuestTracker.lua:1144", ObjectiveTrackerManager, "ReleaseFrame", function(_, frame)
            if frame and frame.muiSplit then frame.muiSplit:Hide() end
        end)
    end
    -- logging in mid-key: completed objectives without time (true); new key: clear
    if C_ChallengeMode.IsChallengeModeActive() then
        for i = 1, select(3, C_Scenario.GetStepInfo()) or 0 do
            local info = C_ScenarioInfo.GetCriteriaInfo(i)
            if info and info.completed then splits[i] = true end
        end
    end
    ns:On("CHALLENGE_MODE_START", "QuestTracker.lua:1155", function() wipe(splits) end)
    ns:On("CHALLENGE_MODE_RESET", "QuestTracker.lua:1156", function() wipe(splits) end)
end

-- real key: our panel over Blizzard's header, timer block and objectives (made invisible, space kept)
local mplusPanel

local function RealMplusData()
    local d = { bosses = {}, affixes = {} }
    local mapID = ns.Plain(C_ChallengeMode.GetActiveChallengeMapID())
    if mapID then
        local name, _, limit = C_ChallengeMode.GetMapUIInfo(mapID)
        d.name, d.limit = ns.Plain(name), ns.Plain(limit)
    end
    local level, affixes = C_ChallengeMode.GetActiveKeystoneInfo()
    d.level = ns.Plain(level)
    if type(affixes) == "table" then d.affixes = affixes end
    local deaths, lost = C_ChallengeMode.GetDeathCount()
    d.deaths, d.lost = ns.Plain(deaths), ns.Plain(lost)
    d.elapsed = ChallengeElapsed() or 0
    local numCriteria = select(3, C_Scenario.GetStepInfo())
    if issecretvalue(numCriteria) or type(numCriteria) ~= "number" then numCriteria = 0 end
    for i = 1, numCriteria do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if info and not issecretvalue(info.isWeightedProgress) then
            if info.isWeightedProgress then
                local quantity = ns.Plain(info.quantity)
                d.forces = quantity or 0
                if ns.db.mplusForces ~= "percent" then d.forcesText = ForcesText() end
            else
                local time = splits[i]
                d.bosses[#d.bosses + 1] = { name = ns.Plain(info.description), done = ns.Plain(info.completed) and true or false,
                    time = type(time) == "number" and time or nil }
            end
        end
    end
    return d
end

local function MplusActive()
    local tracker = ScenarioObjectiveTracker
    return tracker and tracker.ChallengeModeBlock and tracker.ChallengeModeBlock:IsShown() and InChallengeMode()
end

-- Blizzard's objective list (bosses with kill times) stays and moves below our plate: the plate is
-- taller than Blizzard's header + timer block, so the list is shifted by the difference (mplusExtra,
-- measured once) and the module grows by it - both only geometry, Blizzard's numbers stay untouched.
-- Its enemy forces line and bar are hidden (they are in the plate).
local mplusExtra
local shifting

local function ForcesParts(tracker, alpha)
    local block = tracker.ObjectivesBlock
    local numCriteria = select(3, C_Scenario.GetStepInfo())
    if issecretvalue(numCriteria) or type(numCriteria) ~= "number" then numCriteria = 0 end
    for _, line in pairs(block.usedLines or {}) do line:SetAlpha(1) end
    if alpha == 0 then
        for i = 1, numCriteria do
            local info = C_ScenarioInfo.GetCriteriaInfo(i)
            if info and not issecretvalue(info.isWeightedProgress) and info.isWeightedProgress then
                local line = block:GetExistingLine(i)
                if line then line:SetAlpha(0) end
            end
        end
    end
    for _, bar in pairs(tracker.usedProgressBars or {}) do bar:SetAlpha(alpha) end
end

local function ShiftList(tracker)
    local block = tracker.ObjectivesBlock
    if shifting or not (mplusExtra and mplusExtra > 0 and MplusActive()) then return end
    -- all of Blizzard's anchors (TOP and LEFT), each moved down by the same amount
    local points = {}
    for i = 1, block:GetNumPoints() do points[i] = { block:GetPoint(i) } end
    if #points == 0 then return end
    shifting = true
    block:ClearAllPoints()
    for _, pt in ipairs(points) do block:SetPoint(pt[1], pt[2], pt[3], pt[4] or 0, (pt[5] or 0) - mplusExtra) end
    shifting = false
end

local function MeasureExtra(tracker)
    if mplusExtra then return end
    local top, listTop = tracker.Header:GetTop(), tracker.ObjectivesBlock:GetTop()
    if not (top and listTop) then return end
    mplusExtra = math.max(0, MP_HEIGHT + 8 - (top - listTop))
    ShiftList(tracker)
    tracker:SetHeight(tracker:GetHeight()) -- the SetHeight hook adds the extra once
end

local function UpdateMplus()
    local tracker = ScenarioObjectiveTracker
    if not (tracker and mplusPanel) then return end
    local active = MplusActive() and true or false
    -- header and timer block invisible in a key (their space stays), back to normal otherwise
    for _, part in ipairs({ tracker.Header, tracker.ChallengeModeBlock }) do
        if part then part:SetAlpha(active and 0 or 1) end
    end
    ForcesParts(tracker, active and 0 or 1)
    mplusPanel:SetShown(active)
    if active then
        UpdateMplusPanel(mplusPanel, RealMplusData())
        if not mplusExtra then ns.After("Timer QuestTracker.lua:mplusMeasure", 0, function() MeasureExtra(tracker) end) end
    end
end

local function SetupChallengeBlock()
    local tracker = ScenarioObjectiveTracker
    local block = tracker and tracker.ChallengeModeBlock
    if not (block and tracker.Header and tracker.ObjectivesBlock) then return end
    mplusPanel = BuildMplusPanel(tracker)
    mplusPanel:SetPoint("TOPLEFT", tracker.Header, "TOPLEFT", ns.Snap(4), 0)
    mplusPanel:SetPoint("RIGHT", tracker.Header, "RIGHT", -ns.Snap(4), 0)
    mplusPanel:SetFrameLevel(block:GetFrameLevel() + 5)
    mplusPanel.noBosses = true
    mplusPanel:Hide()
    -- Blizzard re-anchors the list and sets the module height on every layout pass
    if tracker.AnchorBlock then
        ns.Hook("Hook QuestTracker.lua:mplusAnchor", tracker, "AnchorBlock", function(self, b)
            if b == self.ObjectivesBlock then ShiftList(self) end
        end)
    end
    ns.Hook("Hook QuestTracker.lua:mplusHeight", tracker, "SetHeight", function(self, height)
        if shifting or not (mplusExtra and mplusExtra > 0 and MplusActive()) then return end
        shifting = true
        self:SetHeight(height + mplusExtra)
        shifting = false
    end)
    -- every second while the key runs; on objective changes; on start/end
    ns.Hook("Hook QuestTracker.lua:mplusTime", block, "UpdateTime", UpdateMplus)
    if tracker.UpdateCriteria then ns.Hook("Hook QuestTracker.lua:mplusCriteria", tracker, "UpdateCriteria", UpdateMplus) end
    ns.HookScript(block, "OnShow", "OnShow QuestTracker.lua:mplus", UpdateMplus)
    ns.HookScript(block, "OnHide", "OnHide QuestTracker.lua:mplus", UpdateMplus)
    ns:On("CHALLENGE_MODE_DEATH_COUNT_UPDATED", "QuestTracker.lua:mplusDeaths", UpdateMplus)
    ns:On("CHALLENGE_MODE_COMPLETED", "QuestTracker.lua:mplusDone", UpdateMplus)
    UpdateMplus()
end

-- Demo (Settings > Quest log): the same panel with fixed values, above the tracker. Starting
-- Blizzard's real block with fake values would taint the tracker.
local demo
local DEMO_LIMIT, DEMO_ELAPSED = 33 * 60, 11 * 60 + 23
local DEMO_BOSSES = {
    { name = "First boss", time = 4 * 60 + 12 },
    { name = "Second boss", time = 9 * 60 + 48 },
    { name = "Third boss" },
    { name = "Final boss" },
}

local function DemoData()
    local mapID = C_ChallengeMode.GetMapTable and (C_ChallengeMode.GetMapTable() or {})[1]
    local bosses = {}
    for i, boss in ipairs(DEMO_BOSSES) do bosses[i] = { name = L[boss.name], done = boss.time ~= nil, time = boss.time } end
    local affixes = {}
    for _, entry in ipairs(C_MythicPlus.GetCurrentAffixes() or {}) do affixes[#affixes + 1] = entry.id end
    return {
        name = mapID and C_ChallengeMode.GetMapUIInfo(mapID) or L["Mythic+ demo"], level = 12,
        elapsed = DEMO_ELAPSED, limit = DEMO_LIMIT, deaths = 3, lost = 15, affixes = affixes,
        forces = 62.47, forcesText = ns.db.mplusForces ~= "percent" and "62.47% · 287/460" or nil,
        bosses = bosses,
    }
end

local function CreateDemo()
    demo = CreateFrame("Frame", "MeredanUIMythicPlusDemo", UIParent)
    local realHeader = ScenarioObjectiveTracker and ScenarioObjectiveTracker.Header
    local width = realHeader and realHeader:GetWidth() or 0
    if width < 100 then width = 260 end
    demo:SetSize(width, MplusPanelHeight(#DEMO_BOSSES))
    demo:SetFrameStrata("MEDIUM")
    demo:Hide()
    demo.panel = BuildMplusPanel(demo)
    demo.panel:SetPoint("TOPLEFT")
    demo.panel:SetPoint("TOPRIGHT")
end

local function RefreshDemo()
    if demo then UpdateMplusPanel(demo.panel, DemoData()) end
end
function ns.RefreshMythicPlusDemo()
    if demo and demo:IsShown() then ns.QuestDemo.Start() end
end

ns.QuestDemo = {
    Start = function()
        if not demo then CreateDemo() end
        RefreshDemo()
        local tracker = ObjectiveTrackerFrame
        demo:ClearAllPoints()
        demo:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", 0, 0)
        tracker:SetAlpha(0) -- only hide, never change the tracker itself
        demo:Show()
        -- sample enemy tooltip at the configured tooltip position
        if ns.db.mplusMobTooltip ~= false then
            GameTooltip_SetDefaultAnchor(GameTooltip, UIParent)
            GameTooltip:SetText(L["Demo enemy"], 1, 0.25, 0.25)
            GameTooltip:AddLine(L["Level ?? Humanoid (Elite)"], 1, 1, 1)
            if ns.AddForcesTooltipLine then ns.AddForcesTooltipLine(GameTooltip, "0.84") end
            GameTooltip:Show()
        else
            GameTooltip:Hide()
        end
    end,
    Stop = function()
        if demo then demo:Hide() end
        GameTooltip:Hide()
        ObjectiveTrackerFrame:SetAlpha(1)
    end,
    IsActive = function() return demo ~= nil and demo:IsShown() end,
}

-- Position ------------------------------------------------------------------------------------

local placing = false
-- Placeholder the tracker hangs from by its top right corner. Blizzard's Edit Mode does not move it;
-- mUI moves the tracker back.
local anchor
local ANCHOR_HEIGHT = 200

-- Default spot: right edge left of the inner right bar (or the screen edge if missing), top edge below
-- buffs/debuffs/private auras (or below the minimap)
local function PlaceAnchorDefault()
    local margin, gap = ns.Snap(ns.SCREEN_MARGIN), ns.Snap(GAP)
    local right = UIParent:GetRight() - margin
    -- innermost visible right bar (with bar 6 the tracker moves further left)
    local bar = ns.InnermostRightBar and ns.InnermostRightBar() or (ns.layoutFrames and ns.layoutFrames.bar5)
    if bar and bar:IsVisible() and bar:GetLeft() then right = bar:GetLeft() - ns.Snap(SIDE_GAP) end
    local top = UIParent:GetTop() - margin
    -- below buffs/debuffs (private auras sit elsewhere with the boss module), otherwise below the minimap
    local auraBottom = ns.AuraStackBottom and ns.AuraStackBottom()
    local minimap = _G["MeredanUIMinimap"]
    if auraBottom then
        top = auraBottom - gap
    elseif minimap and minimap:GetBottom() then
        top = minimap:GetBottom() - gap
    end
    -- top edge flush with the right action bars, but never above the buffs/minimap
    if bar and bar:GetTop() then top = math.min(top, bar:GetTop()) end
    local cx, cy = UIParent:GetCenter()
    ns.PlaceFromCenter(anchor, "TOPRIGHT", right - cx, top - cy)
end

-- Height: at most 500 (like Forever's tracker) and never below the screen margin; taller content
-- scrolls. Blizzard's tracker cannot scroll and drops what does not fit its own height, so it gets a
-- tall height (everything laid out) and hangs in our scroll frame, which shows a window of it.
-- Reparenting is the same move as the boss hiding below; the tracker has no protected buttons in
-- Retail (quest items call Blizzard code on click), so scrolling also works in combat.
local MAX_HEIGHT = 500
local TALL = 4000
local WHEEL_STEP = 40
local LEFT_ROOM = 50 -- room left of the tracker inside the clipping scroll frame
local scroll, child, thumb, reparenting

-- Boss fights hide the tracker by parking it here (see below)
local hidden = CreateFrame("Frame")
hidden:SetAllPoints(UIParent)
hidden:Hide()
local savedParent

local function BottomLimit() return (UIParent:GetBottom() or 0) + ns.SCREEN_MARGIN end

-- Content height from Blizzard's own numbers (like ObjectiveTrackerContainerMixin:Update): padding
-- above the first module (the header lives there), each module's height, spacing, padding below.
-- Not from screen coordinates: inside a fresh scroll frame they are not resolved yet.
local function ContentHeight(tracker)
    local height, count = tracker.topModulePadding or 0, 0
    for _, module in ipairs(tracker.modules or {}) do
        local used = module.GetContentsHeight and module:GetContentsHeight() or 0
        if used > 0 then
            height = height + used
            count = count + 1
        end
    end
    if count > 0 then
        height = height + (count - 1) * (tracker.moduleSpacing or 0) + (tracker.bottomModulePadding or 0)
    end
    if mplusExtra and MplusActive() then height = height + mplusExtra end -- Mythic+ plate (see above)
    -- the tracker has its own scale (Edit Mode setting): convert to the scroll frame's units
    local ratio = tracker:GetEffectiveScale() / (child and child:GetEffectiveScale() or 1)
    return math.max(height * ratio, 1)
end

local function Limit()
    return math.max(math.min(MAX_HEIGHT, (anchor:GetTop() or UIParent:GetTop()) - BottomLimit()), 50)
end

-- thin scrollbar on the right like Forever's tracker (Quests/Tracker.lua), only when scrollable
local function UpdateThumb(content)
    local visible = scroll:GetHeight()
    local range = math.max((content or child:GetHeight()) - visible, 0)
    thumb:SetShown(range > 0)
    if range <= 0 then return end
    local size = math.max(visible * visible / (range + visible), 20)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 3, -(visible - size) * scroll:GetVerticalScroll() / range)
    thumb:SetHeight(size)
end

local function UpdateScroll()
    local tracker = ObjectiveTrackerFrame
    if not (scroll and anchor and tracker) then return end
    -- hidden (empty, boss fight): the empty area must not swallow the mouse wheel (camera zoom). The
    -- scroll frame itself always stays shown: hidden, the tracker inside stops updating and never returns
    local active = tracker:IsShown() and tracker:GetParent() == child
    scroll:EnableMouseWheel(active and true or false)
    local content = active and ContentHeight(tracker) or 1
    child:SetHeight(content)
    scroll:SetHeight(math.max(math.min(content, Limit()), 1))
    local max = math.max(content - scroll:GetHeight(), 0)
    if scroll:GetVerticalScroll() > max then scroll:SetVerticalScroll(max) end
    UpdateThumb(content)
end

local function CreateScroll(tracker)
    scroll = CreateFrame("ScrollFrame", "MeredanUIQuestScroll", UIParent)
    scroll:SetFrameStrata(tracker:GetFrameStrata())
    scroll:SetSize(tracker:GetWidth(), MAX_HEIGHT) -- a size from the start: anchors inside resolve
    child = CreateFrame("Frame", nil, scroll)
    child:SetSize(tracker:GetWidth(), MAX_HEIGHT)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    ns.SetScript(scroll, "OnMouseWheel", "OnMouseWheel QuestTracker.lua:scroll", function(self, delta)
        local max = math.max(child:GetHeight() - self:GetHeight(), 0)
        self:SetVerticalScroll(math.min(math.max(self:GetVerticalScroll() - delta * WHEEL_STEP, 0), max))
        UpdateThumb()
    end)
    thumb = scroll:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 1, 1, 0.3)
    thumb:SetWidth(2)
    thumb:Hide()
    -- only while the mouse is over the tracker (like Forever's)
    ns.SkinKit.WatchHover(scroll, function(_, hover) thumb:SetAlpha(hover and 1 or 0) end)
end

local function Place()
    local tracker = ObjectiveTrackerFrame
    if not (tracker and tracker.SetPointBase and anchor and anchor:GetRight()) then return end
    if not scroll then CreateScroll(tracker) end
    -- quest glyphs, type stripes, the hover backdrop and header frames reach out to the left of the
    -- tracker: the scroll frame (which clips) extends that far, the tracker stays right-aligned
    local width = tracker:GetWidth() * tracker:GetEffectiveScale() / scroll:GetEffectiveScale() + LEFT_ROOM
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPRIGHT", anchor, "TOPRIGHT")
    scroll:SetWidth(width)
    child:SetWidth(width)
    local parent = tracker:GetParent()
    if parent ~= child and parent ~= hidden then
        reparenting = true
        tracker:SetParent(child)
        reparenting = false
    end
    -- Edit Mode frames are clamped to the screen (EditModeSystemTemplate): the tall tracker got pushed to
    -- the top edge and stayed there instead of following the scroll frame
    if tracker:IsClampedToScreen() then tracker:SetClampedToScreen(false) end
    placing = true
    tracker:ClearAllPointsBase()
    tracker:SetPointBase("TOPRIGHT", child, "TOPRIGHT", 0, 0)
    placing = false
    if tracker:GetHeight() < TALL then tracker:SetHeight(TALL) end -- lay out everything (Update follows)
    ns.After("Timer QuestTracker.lua:place", 0, UpdateScroll)
end

-- Boss fights and arenas: hide the tracker (like ElvUI). A secure state driver detects boss/arena
-- units; hiding is done by reparenting to a hidden frame - never collapse via code (that rebuilds the
-- tracker and locks quest items). Stays visible in Mythic+ (timer and progress live there).
-- The hidden frame is screen-sized: Blizzard computes the tracker height as "parent height + Y
-- offset" - with height 0 it shrank to 20 px and stayed empty afterwards.
local function HideForBoss()
    local tracker = ObjectiveTrackerFrame
    if savedParent or tracker:GetParent() == hidden then return end
    local inInstance = IsInInstance()
    -- instances only: Forever reports boss units outdoors too (tracker kept disappearing)
    if not inInstance then return end
    local _, _, difficulty = GetInstanceInfo()
    if difficulty == 8 then return end -- Mythic+
    savedParent = tracker:GetParent()
    tracker:SetParent(hidden)
end

local function ShowAfterBoss()
    if not savedParent then return end
    ObjectiveTrackerFrame:SetParent(savedParent)
    savedParent = nil
end

local function SetupBossHiding()
    -- Blizzard reparents the tracker itself on updates: during the fight, move it back
    ns.Hook("Hook QuestTracker.lua:1540", ObjectiveTrackerFrame, "SetParent", function(self, parent)
        if savedParent and parent ~= hidden then
            savedParent = parent
            self:SetParent(hidden)
        end
    end)
    -- no parent: videos, cinematics and Alt+Z hide UIParent - that must not count as a boss fight
    -- (tracker would stay hidden afterwards)
    local watcher = CreateFrame("Frame", nil, nil, "SecureHandlerStateTemplate")
    watcher:SetAttribute("_onstate-muiboss", "if newstate == 1 then self:Hide() else self:Show() end")
    ns.SetScript(watcher, "OnHide", "OnHide QuestTracker.lua:1550", HideForBoss)
    ns.SetScript(watcher, "OnShow", "OnShow QuestTracker.lua:1551", ShowAfterBoss)
    RegisterStateDriver(watcher, "muiboss",
        "[@arena1,exists][@arena2,exists][@arena3,exists][@arena4,exists][@arena5,exists]"
        .. "[@boss1,exists][@boss2,exists][@boss3,exists][@boss4,exists][@boss5,exists] 1;0")
end

local function Setup()
    local tracker = ObjectiveTrackerFrame
    if not tracker or ns.IS_FOREVER then return end -- Forever: own tracker (Quests/Tracker.lua)

    EarlyFonts() -- no-op when it already ran at load

    SkinHeader(tracker.Header, ns.UI.ACCENT)
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        if module then
            SkinHeader(module.Header, ns.UI.TEXT)
            if module.AddBlock then ns.Hook("Hook QuestTracker.lua:1568", module, "AddBlock", OnAddBlock) end
            -- existing blocks and bars (created before our hook, e.g. /reload inside a scenario);
            -- each part guarded: one error must not abort the rest of the setup
            local function Safe(fn, ...)
                local ok, err = pcall(fn, ...)
                if not ok then geterrorhandler()(err) end
            end
            for _, blocks in pairs(module.usedBlocks or {}) do
                for _, block in pairs(blocks) do Safe(OnAddBlock, module, block) end
            end
            for key in pairs(module.usedProgressBars or {}) do Safe(OnProgressBar, module, key) end
            for key in pairs(module.usedTimerBars or {}) do Safe(OnTimerBar, module, key) end
            if module.GetProgressBar then ns.Hook("Hook QuestTracker.lua:1580", module, "GetProgressBar", OnProgressBar) end
            if module.GetTimerBar then ns.Hook("Hook QuestTracker.lua:1581", module, "GetTimerBar", OnTimerBar) end
        end
    end

    -- Height: tall, so Blizzard lays out every module; our scroll frame shows at most MAX_HEIGHT of it
    if tracker.UpdateHeight then
        ns.Hook("Hook QuestTracker.lua:height", tracker, "UpdateHeight", function(self) self:SetHeight(TALL) end)
    end
    -- content changed: the background follows the last module on every layout pass
    if tracker.NineSlice then
        ns.Hook("Hook QuestTracker.lua:content", tracker.NineSlice, "SetPoint", function()
            ns.After("Timer QuestTracker.lua:content", 0, UpdateScroll)
        end)
    end
    ns.HookScript(tracker, "OnShow", "OnShow QuestTracker.lua:scroll", function() ns.After("Timer QuestTracker.lua:show", 0, UpdateScroll) end)
    ns.HookScript(tracker, "OnHide", "OnHide QuestTracker.lua:scroll", function() ns.After("Timer QuestTracker.lua:hide", 0, UpdateScroll) end)
    -- Blizzard reparents the tracker now and then: back into the scroll frame (not during boss fights)
    ns.Hook("Hook QuestTracker.lua:parent", tracker, "SetParent", function(_, parent)
        if parent == child or parent == hidden then -- boss fight starts/ends
            ns.After("Timer QuestTracker.lua:boss", 0, UpdateScroll)
            return
        end
        if reparenting or savedParent then return end
        ns.After("Timer QuestTracker.lua:parent", 0, Place)
    end)
    -- Blizzard re-anchors the tracker on almost every update: restore our position afterwards
    ns.Hook("Hook QuestTracker.lua:1607", tracker, "SetPoint", function() if not placing then Place() end end)
    anchor = CreateFrame("Frame", "MeredanUIQuestAnchor", UIParent)
    anchor:SetSize(math.max(tracker:GetWidth(), 200), ANCHOR_HEIGHT)
    -- moved or reset: tracker follows (next frame, once the position is settled)
    ns.Hook("Hook QuestTracker.lua:1611", anchor, "SetPoint", function() ns.After("Timer QuestTracker.lua:1611", 0, Place) end)
    ns.OnLayout(PlaceAnchorDefault)
    ns.layoutFrames.questlog = anchor
    if ns.PlaceBossFrames then ns.PlaceBossFrames() end -- boss frames to the left of it
    -- scenario objectives hang on a fixed block that doesn't go through AddBlock
    local objectives = ScenarioObjectiveTracker and ScenarioObjectiveTracker.ObjectivesBlock
    if objectives then OnAddBlock(ScenarioObjectiveTracker, objectives) end
    ns.AfterCombat(SetupBossHiding)  -- state drivers can't be set up in combat
    SetupChallengeBlock()
    SetupSplits()
    SetupScenarioHeader()
end

-- after buffs and action bars (they set up on login)
ns:On("PLAYER_LOGIN", "QuestTracker.lua:1625", function() ns.After("Timer QuestTracker.lua:1625", 0.2, Setup) end)

