-- MeredanUI look: flat dark panels with 1px borders. Colors come from the theme
-- (class color, dark, sage); fonts and bar texture are registered with LibSharedMedia.
local ADDON_NAME, ns = ...
local L = ns.L

local WHITE = "Interface\\Buttons\\WHITE8X8"
local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)

ns.STYLE = {
    font = STANDARD_TEXT_FONT,
    fontSize = 11,
    barTexture = WHITE,
    panelColor = { 0.06, 0.06, 0.06, 0.9 },
    bgMultiplier = 0.25, -- empty part = bar color x factor (sage theme)
    castColor = { 0.85, 0.65, 0.2 },              -- own casts
    castInterruptibleColor = { 0.25, 0.8, 0.95 }, -- target: interruptible (turquoise)
    castLockedColor = { 0.5, 0.5, 0.5 },          -- target: not interruptible (gray)
    castLatencyColor = { 0.9, 0.2, 0.2, 0.6 },    -- player: latency at the end of the castbar
    -- Status icons (white textures, tinted here)
    combatColor = { 0.88, 0.44, 0.18 },    -- combat (ember)
    restingColor = { 0.55, 0.78, 1 },      -- resting
    deadColor = { 0.9, 0.9, 0.9 },         -- dead
    ghostColor = { 0.7, 0.85, 1 },         -- ghost
    resurrectColor = { 0.35, 1, 0.45 },    -- incoming resurrection
    questColor = { 1, 0.82, 0.1 },         -- quest mob
    phaseColor = { 0.85, 0.85, 0.85 },     -- other phase
    offlineColor = { 0.6, 0.6, 0.6 },      -- offline (group frames)
    afkColor = { 0.75, 0.75, 0.75 },       -- AFK (group frames)
    leaderColor = { 1, 1, 1 },             -- group leader (crown; white with shadow reads on any class color)
    assistantColor = { 0.9, 0.9, 0.9 },    -- assistant (crown outline)
    readyColors = {                        -- ready check: ready / not ready / waiting
        ready = { 0.35, 1, 0.45 }, notready = { 1, 0.3, 0.25 }, waiting = { 0.85, 0.85, 0.85 },
    },
    summonColors = {                       -- summon: pending / accepted / declined
        { 0.75, 0.5, 1 }, { 0.35, 1, 0.45 }, { 1, 0.3, 0.25 },
    },
}
local STYLE = ns.STYLE

-- Themes: colors only.
--   classHealth: player health bars in class color (NPCs by reaction)
--   emptyColor:  neutral empty bar part instead of darkened bar color
--   darkHealth:  dark health fill, missing health slightly lighter (healthEmpty)
--   lostHealth:  remaining health see-through, the lost part fills in from the far end in the bar colour
--   powerClassColor: player power bars in class color
ns.THEMES = {
    class = {
        name = L["Class colour"], tip = L["Health in class colour."],
        panelColor = { 0.086, 0.075, 0.059, 0.93 }, -- rune look: warm dark brown
        healthColor = { 111 / 255, 181 / 255, 154 / 255 }, -- Surf palette
        classHealth = true,
        emptyColor = { 0.1, 0.1, 0.1 },
    },
}
ns.THEME_ORDER = { "class" }
-- More themes come from the Themes module (or any addon): key, definition like the ones above, and
-- the place in the list. The base keeps the class colour theme so mUI always has a look.
function ns.RegisterTheme(key, def)
    if not ns.THEMES[key] then ns.THEME_ORDER[#ns.THEME_ORDER + 1] = key end
    ns.THEMES[key] = def
    -- the profile applied its theme before modules loaded: apply again now that this one exists
    if ns.db and ns.db.theme == key and ns.ApplySettings then ns.ApplySettings() end
end

-- Bar texture: only our own flat one (WHITE8X8), registered with LibSharedMedia. No third-party
-- textures (unclear licenses, CurseForge moderation).
ns.DEFAULT_TEXTURE = "MeredanUI Flat"
local STATUSBARS = {
    ["MeredanUI Flat"] = WHITE,
}
for name, file in pairs(STATUSBARS) do
    local path = file == WHITE and WHITE or "Interface\\AddOns\\MeredanUI\\Media\\Statusbar\\" .. file
    STATUSBARS[name] = path
    if LSM then LSM:Register(LSM.MediaType.STATUSBAR, name, path) end
end
ns.DEFAULT_TEXTURE_PATH = STATUSBARS[ns.DEFAULT_TEXTURE]
-- the shaded bar of the rune look, for other addons' texture pickers (Details, BigWigs ...)
ns.SHADE_TEXTURE = "MeredanUI Shade"
if LSM then LSM:Register(LSM.MediaType.STATUSBAR, ns.SHADE_TEXTURE, "Interface\\AddOns\\MeredanUI\\Media\\BarShade.tga") end -- with extension: BigWigs checks the path with C_UIFileAsset.IsKnownFile

-- mUI fonts: based on Blue Highway (Raymond Larabie, CC0, renamed), Cyrillic from Overpass (OFL). Names/headings "mUI Bold",
-- body text (chat, tooltips) "mUI Text" with +1% letter spacing, everything else "mUI".
-- Also registered with LibSharedMedia for other addons.
ns.DEFAULT_FONT_NAME = "mUI"
ns.MEDIA = "Interface\\AddOns\\MeredanUI\\Media\\"
ns.DEFAULT_FONT = ns.MEDIA .. "Fonts\\mUI.ttf"
ns.TEXT_FONT = ns.MEDIA .. "Fonts\\mUI-Text.ttf"
ns.BOLD_FONT = ns.MEDIA .. "Fonts\\mUI-Bold.ttf"
ns.LIGHT_FONT = ns.MEDIA .. "Fonts\\mUI-Medium.ttf" -- one step thinner: grey and small texts (UI.Text)
ns.DISPLAY_FONT = ns.MEDIA .. "Cinzel-Bold.ttf" -- display font: logo, large headings (capitals style only)
if LSM then
    LSM:Register(LSM.MediaType.FONT, "mUI", ns.DEFAULT_FONT)
    LSM:Register(LSM.MediaType.FONT, "mUI Text", ns.TEXT_FONT)
    LSM:Register(LSM.MediaType.FONT, "mUI Bold", ns.BOLD_FONT)
    LSM:Register(LSM.MediaType.FONT, "mUI Medium", ns.LIGHT_FONT)
end

-- Border: a thin bronze line (rune look). Debuffs tint it by dispel type (then 2px).
ns.BORDER_PIXELS = 1
local BORDER_COLOR = { 0.38, 0.3, 0.18, 1 }
ns.GOLD_BORDER = { 0.38, 0.3, 0.18, 1 } -- dark bronze
ns.BORDER_COLOR = BORDER_COLOR

-- Everything using theme, font or texture, so changes apply immediately.
local registry = { texts = {}, bars = {}, panels = {} }

-- Background opacity levels (windows, tooltips, unit frames ...); unlisted = theme value
local PANEL_OPACITY = { light = 0.75, transparent = 0.4 }

-- One rule for every mUI background (#166): windows, skins, unit frames, bars, slots, minimap,
-- tracker, meters. "Standard" keeps each background's own value, the other steps cap it. Only
-- tooltips and menus keep a floor (ns.OverlayColor), they float over text. Read when backgrounds are
-- built (the setting needs a reload).
function ns.PanelAlpha(own)
    local cap = PANEL_OPACITY[ns.db and ns.db.panelOpacity]
    if not cap then return own end
    return math.min(own, cap)
end
ns.WindowAlpha = ns.PanelAlpha

-- Background colour for a window (own windows pass STYLE.panelColor to UI.Box)
function ns.WindowColor()
    local c = STYLE.panelColor
    local theme = ns.THEMES[ns.db and ns.db.theme] or ns.THEMES.class
    return { c[1], c[2], c[3], ns.WindowAlpha(theme.panelColor[4]) }
end

-- Frame material "Air": instead of the metal shell every frame gets one fine light line (the same
-- colour everywhere: windows, unit frames, item and action buttons). Gems and accent lines are
-- drawn separately and stay. Read when frames are built (the material needs a reload anyway).
function ns.IsAirFrame() return ns.db and ns.db.frameMaterial == "air" and ns.FRAME_MATERIALS.air ~= nil or false end
local AIR_LINE = { 0.91, 0.9, 0.87, 0.22 }

-- Tooltips and menus float over chat and other text: they keep a nearly solid background even at
-- the lighter opacity settings, otherwise the text below shows through and neither is readable.
function ns.OverlayColor()
    local c = STYLE.panelColor
    return c[1], c[2], c[3], math.max(c[4], 0.92)
end

-- Screen margin steps (setting "screenMargin", see ns.SCREEN_MARGIN below)
local SCREEN_MARGINS = { small = 15, medium = 25, large = 40 }

-- Copy saved settings (theme, opacity) into STYLE.
function ns.ApplySettings()
    local db = ns.db
    ns.SCREEN_MARGIN = SCREEN_MARGINS[db.screenMargin] or 25
    if ns.UpdateScreen then ns.UpdateScreen() end -- interface width, before any frame is placed
    local theme = ns.THEMES[db.theme] or ns.THEMES.class
    -- Background opacity: "normal" = theme value
    local alpha = PANEL_OPACITY[db.panelOpacity] or theme.panelColor[4]
    local c = theme.panelColor
    -- a material with its own background (obsidian) overrides the theme's colour, not its opacity
    local panel = ns.Material().panel
    if panel then c = panel end
    STYLE.panelColor = { c[1], c[2], c[3], alpha }
    for i = 1, 3 do ns.RUNE_BG[i] = c[i] end
    STYLE.classHealth = theme.classHealth
    STYLE.emptyColor = theme.emptyColor
    STYLE.darkHealth = theme.darkHealth
    STYLE.lostHealth = theme.lostHealth
    STYLE.healthEmpty = theme.healthEmpty
    STYLE.powerClassColor = theme.powerClassColor
    STYLE.blizzardPower = theme.blizzardPower
    ns.HEALTH_COLOR = theme.healthColor
    -- Border colour: in place, borders take it when they are created (theme switch: reload)
    local b = theme.borderColor or ns.GOLD_BORDER
    for i = 1, 4 do ns.BORDER_COLOR[i] = b[i] end
    -- frame material: item edge and accent line follow the setting "Rahmen"
    local m = ns.Material()
    for i = 1, 4 do ns.ITEM_EDGE[i] = m.item[i] end
    for i = 1, 3 do ns.BRONZE[i] = m.accentLine[i] end

    -- Font and texture are fixed
    STYLE.font = ns.DEFAULT_FONT
    STYLE.textFont = ns.TEXT_FONT
    STYLE.boldFont = ns.BOLD_FONT
    STYLE.barTexture = ns.DEFAULT_TEXTURE_PATH
end

-- Apply changed settings to all existing elements at once. oUF then recomputes bar
-- colors (ns.OnStyleRefreshed in UnitFrames/UnitFrames.lua).
function ns.RefreshStyle()
    ns.ApplySettings()
    for text, font in pairs(registry.texts) do text:SetFont(ns.FontFor(font[3]), ns.FontPx(font[1]), font[2]) end
    for _, bg in ipairs(registry.panels) do bg:SetColorTexture(unpack(STYLE.panelColor)) end
    for _, bar in ipairs(registry.bars) do
        if not bar.muiShaded then bar:SetStatusBarTexture(STYLE.barTexture) end
        bar.bg:SetTexture(STYLE.barTexture)
        bar.bg:SetAlpha(ns.PanelAlpha(1))
        if bar.baseColor then bar:SetStatusBarColor(unpack(bar.baseColor)) end
        if bar.panelBackground then
            local r, g, b = unpack(STYLE.panelColor)
            bar.bg:SetVertexColor(r, g, b, 1)
        elseif bar.PostUpdateColor or bar.followsTheme then
            ns.ColorBarBackground(bar)
        end
    end
    if ns.OnStyleRefreshed then ns.OnStyleRefreshed() end
    if ns.FirePluginEvent then ns.FirePluginEvent("StyleChanged") end
end

-- Size of one physical screen pixel in UI units. Compute borders and gaps in it,
-- otherwise WoW rounds them to 1 or 2 pixels depending on position.
function ns.PixelSize()
    return PixelUtil.GetPixelToUIUnitFactor() / UIParent:GetEffectiveScale()
end

-- Minimum distance of all elements to the screen edge (exception: the thin info bar below the action
-- bars). Setting "screenMargin", applied in ns.ApplySettings before any frame is built (reload).
ns.SCREEN_MARGIN = 25
-- Top edge for everything that sits at the top (minimap, buffs, meter, tracker, XP bar, toasts ...):
-- the screen margin, or below the info bar when that sits at the top (it takes the strip there)
function ns.TopMargin()
    local margin = ns.Snap(ns.SCREEN_MARGIN)
    local reserve = ns.InfoBarTopReserve and ns.InfoBarTopReserve() or 0
    return math.max(margin, reserve)
end
-- Bottom centre: the info bar sits there (4 px + 18 px high), the bars above it keep its room
function ns.BottomMargin()
    if ns.ModuleLoaded("Minimap") then return math.max(ns.SCREEN_MARGIN, 25) end
    return ns.SCREEN_MARGIN
end

-- Interface width (account-wide, ns.root.interfaceWidth): edge elements (minimap, chat, meter, tracker,
-- bags ...) sit inside ns.Screen, a centred full-height frame. Standard = the whole screen; Wide and
-- Narrow cap it at 21:9 / 16:9. Centre elements never move (same centre). A stage counts only where
-- the screen is clearly wider, otherwise it is greyed out and acts as Standard.
local INTERFACE_RATIOS = { wide = 21 / 9, narrow = 16 / 9 }
function ns.InterfaceWidthAvailable(stage)
    local ratio = INTERFACE_RATIOS[stage]
    if not ratio then return true end
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    return h > 0 and w / h > ratio * 1.08
end
function ns.InterfaceWidthStage()
    local stage = ns.root and ns.root.interfaceWidth
    if stage and INTERFACE_RATIOS[stage] and ns.InterfaceWidthAvailable(stage) then return stage end
    return "standard"
end
ns.Screen = CreateFrame("Frame", "MeredanUIScreen", UIParent)
ns.Screen:SetPoint("TOPLEFT")
ns.Screen:SetPoint("BOTTOMRIGHT")
local screenInset = 0
-- Distance of the interface edge to the screen edge (0 at Standard), whole pixels
function ns.SideInset() return screenInset end
-- Half the interface width: for elements placed from the screen centre towards the edge
function ns.HalfWidth() return UIParent:GetWidth() / 2 - screenInset end
function ns.UpdateScreen()
    if InCombatLockdown() then return ns.AfterCombat(ns.UpdateScreen) end -- secure frames hang on it
    local ratio = INTERFACE_RATIOS[ns.InterfaceWidthStage()]
    local inset = 0
    if ratio then
        local px = ns.PixelSize()
        inset = math.max(math.floor((UIParent:GetWidth() - UIParent:GetHeight() * ratio) / 2 / px), 0) * px
    end
    screenInset = inset
    ns.Screen:ClearAllPoints()
    ns.Screen:SetPoint("TOPLEFT", UIParent, "TOPLEFT", inset, 0)
    ns.Screen:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -inset, 0)
    if ns.UpdateBlizzardEdge then ns.UpdateBlizzardEdge() end
end

-- Blizzard's right column (durability, vehicle seats, widgets below the minimap) sits in
-- RightManagedFrameContainer, placed by Blizzard's secure FramePositionDelegate from the screen edge.
-- With a narrower interface it moves in by the same inset, right after Blizzard places it.
-- Standard (inset 0) leaves it untouched.
local function ShiftRightContainer()
    local container = GetRightManagedFrameContainer and GetRightManagedFrameContainer()
    if not container or screenInset <= 0 or InCombatLockdown() then return end
    local point, relativeTo, relativePoint, x, y = container:GetPoint(1)
    if not point or relativeTo ~= UIParent then return end
    container:ClearAllPoints()
    container:SetPoint(point, UIParent, relativePoint, (x or 0) - screenInset, y or 0)
end
local rightHooked, shiftedFor = false, 0
function ns.UpdateBlizzardEdge()
    if not rightHooked and FramePositionDelegate and FramePositionDelegate.ManageRightFrameContainer then
        rightHooked = true
        hooksecurefunc(FramePositionDelegate, "ManageRightFrameContainer", ShiftRightContainer)
    end
    -- let Blizzard place it fresh (it applies the new inset through the hook) when the inset changed
    if shiftedFor ~= screenInset and ManageFramePositions and not InCombatLockdown() then
        shiftedFor = screenInset
        ManageFramePositions()
    end
end

-- Interface width probe: with Wide or Narrow it records on its own (after login and every re-layout)
-- each visible frame that lies outside the interface width (ns.Screen), i.e. edge elements that still
-- hang on the real screen edge. Full-screen layers are looked into, not reported. Silent: the list
-- goes to MeredanUIDB.devWidth only. Does nothing at Standard.
do
    local TOLERANCE = 2 -- UI units: frames that only touch the edge do not count
    local MAX_DEPTH = 3

    local function Name(frame)
        local name = frame.GetDebugName and frame:GetDebugName() or frame:GetName()
        return (name and name ~= "") and name or tostring(frame)
    end

    -- some frames (nameplates, protected Blizzard frames) give secret values: skip those
    local function Secret(v) return issecretvalue and issecretvalue(v) end
    local function Visible(frame)
        if not frame:IsVisible() then return false end
        local alpha, left, width = frame:GetEffectiveAlpha(), frame:GetLeft(), frame:GetWidth()
        if Secret(alpha) or Secret(left) or Secret(width) or Secret(frame:GetRight()) then return false end
        return alpha > 0.05 and left ~= nil and width > 1
    end

    local function Probe()
        local found = {}
        local screenLeft, screenRight = ns.Screen:GetLeft(), ns.Screen:GetRight()
        local fullWidth = UIParent:GetWidth() * 0.9
        local function Check(frame, depth)
            if frame:IsForbidden() or not Visible(frame) then return end
            local left, right = frame:GetLeft(), frame:GetRight()
            if frame:GetWidth() >= fullWidth then -- a full-screen layer: look at what it holds
                if depth < MAX_DEPTH then
                    for _, child in ipairs({ frame:GetChildren() }) do Check(child, depth + 1) end
                end
                return
            end
            if left < screenLeft - TOLERANCE or right > screenRight + TOLERANCE then
                found[#found + 1] = ("%s  (%d .. %d)"):format(Name(frame), left, right)
            end
        end
        for _, child in ipairs({ UIParent:GetChildren() }) do Check(child, 0) end
        table.sort(found)
        return found, screenLeft, screenRight
    end

    local function Record()
        if not MeredanUIDB then return end
        if ns.SideInset() <= 0 then -- note why nothing was measured
            MeredanUIDB.devWidth = { skipped = "standard", stage = ns.InterfaceWidthStage(), time = date("%Y-%m-%d %H:%M"),
                width = UIParent:GetWidth(), height = UIParent:GetHeight(), scale = UIParent:GetScale(),
                saved = ns.root and ns.root.interfaceWidth or "nil", rootIsDB = ns.root == MeredanUIDB,
                narrowOk = ns.InterfaceWidthAvailable("narrow"), wideOk = ns.InterfaceWidthAvailable("wide") }
            return
        end
        local found, left, right = Probe()
        MeredanUIDB.devWidth = { stage = ns.InterfaceWidthStage(), left = left, right = right, frames = found,
            time = date("%Y-%m-%d %H:%M") }
    end
    -- a few seconds after placing (late frames, toasts, Blizzard's right column)
    local pending = false
    local function Later()
        if pending then return end
        pending = true
        ns.After("Timer Style.lua:widthprobe", 5, function()
            pending = false
            local ok, err = pcall(Record)
            if not ok and MeredanUIDB then MeredanUIDB.devWidth = { error = tostring(err), time = date("%Y-%m-%d %H:%M") } end
        end)
    end
    ns:On("PLAYER_ENTERING_WORLD", "Style.lua:widthprobe", Later)
    -- ns.Relayout is defined further down: hook it once everything is loaded
    ns:On("PLAYER_LOGIN", "Style.lua:widthprobehook", function() ns.Hook("Hook Style.lua:widthprobe", ns, "Relayout", Later) end)
end

-- Named layout elements (bar1 ... bar5, minimap, questlog, classpower ...) so modules can
-- align to each other. No frame moving: positions come only from the layout.
ns.layoutFrames = {}

-- Place a frame relative to screen center, anchored BOTTOMLEFT and rounded to whole pixels:
-- the center can sit on a half pixel, where 1px lines would render 0 or 2px thick.
function ns.PlaceFromCenter(frame, point, x, y)
    local px = ns.PixelSize()
    local cx, cy = UIParent:GetCenter()
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, "BOTTOMLEFT",
        math.floor((cx + x) / px + 0.5) * px, math.floor((cy + y) / px + 0.5) * px)
end

-- Round to whole screen pixels (at least 1 pixel).
function ns.Snap(value)
    local px = ns.PixelSize()
    return math.max(math.floor(value / px + 0.5), 1) * px
end

-- Visibility setting (progress bars; action bars use secure state drivers):
-- "always", "mouseover", "combat", "nocombat", "hidden". Legacy true/false
-- means "always"/"hidden".
function ns.VisibilityMode(value)
    if value == true or value == nil then return "always" end
    if value == false then return "hidden" end
    if value == "combat" or value == "nocombat" then return "always" end -- legacy combat variants
    return value
end

-- Does the bar take up space? (mouseover counts, otherwise it couldn't be found)
function ns.ShownByMode(value)
    local mode = ns.VisibilityMode(value)
    return mode ~= "hidden"
end

-- Own overlay above a Blizzard button whose art is hidden via alpha 0 (micro menu, minimap
-- buttons). Not parented to the button (it would inherit alpha 0) but to our own layer under
-- UIParent, so it hides with the whole UI (AFK screen, RP mode) while following the button's
-- visibility.
local overlayRoot
function ns.CreateButtonOverlay(button)
    if not overlayRoot then
        overlayRoot = CreateFrame("Frame", nil, UIParent)
        overlayRoot:SetAllPoints()
    end
    local overlay = CreateFrame("Frame", nil, overlayRoot)
    overlay:SetFrameStrata(button:GetFrameStrata())
    overlay:SetFrameLevel(button:GetFrameLevel() + 2)
    local function Follow()
        overlay:SetScale(button:GetEffectiveScale() / UIParent:GetEffectiveScale())
        overlay:SetShown(button:IsVisible())
    end
<<<<<<< HEAD
    ns.HookScript(button, "OnShow", "OnShow Style.lua:416", Follow)
    ns.HookScript(button, "OnHide", "OnHide Style.lua:417", Follow)
=======
    ns.HookScript(button, "OnShow", "OnShow Style.lua:419", Follow)
    ns.HookScript(button, "OnHide", "OnHide Style.lua:420", Follow)
>>>>>>> feature/interface-width
    Follow()
    return overlay
end

-- Mouseover fading for simple frames: frame.muiMouseover = true -> alpha 0 until hovered
local mouseoverFrames = {}
function ns.RegisterMouseover(frame)
    mouseoverFrames[frame] = true
end
-- Mouse over frame - but not if another window in front has the mouse (e.g. the bag
-- window over the addon bar); IsMouseOver only checks the area.
local function Hovered(frame)
    if not (frame:IsVisible() and frame:IsMouseOver(4, -4, -4, 4)) then return false end
    local focus = GetMouseFoci()[1]
    if not focus or focus == WorldFrame then return true end -- gap between buttons
    while focus do
        if focus == frame then return true end
        if focus:IsForbidden() then return false end -- forbidden: not ours
        focus = focus:GetParent()
    end
    return false
end
ns.IsHovered = Hovered
<<<<<<< HEAD
ns.NewTicker("Timer Style.lua:446", 0.1, function()
=======
ns.NewTicker("Timer Style.lua:448", 0.1, function()
>>>>>>> feature/interface-width
    for frame in pairs(mouseoverFrames) do
        local full = frame.muiAlpha or 1 -- frames may rest below full opacity (XP bar)
        local alpha = full
        if frame.muiMouseover and not Hovered(frame) then alpha = 0 end
        if frame:GetAlpha() ~= alpha then frame:SetAlpha(alpha) end
    end
end)

-- Main action bar metrics in one place, since the class bar matches them
ns.MAIN_BAR = { size = 42, cols = 6, gapPixels = 6 } -- 6px gap = 4px visible (borders sit outside)

-- Main bar width (excluding the outer borders) - also used for the class bar
function ns.MainBarWidth()
    local bar = ns.MAIN_BAR
    return bar.cols * ns.Snap(bar.size) + (bar.cols - 1) * bar.gapPixels * ns.PixelSize()
end

-- Border of four edges around a region, thickness pixels. inside = true draws it on the
-- inner edge (e.g. for tightly packed icons), otherwise outside.
-- Edges are white textures with vertex color so Blizzard can recolor them (dispel type).
-- Returns the four edges.
function ns.AddBorder(region, inside, thickness)
    local px = ns.PixelSize()
    thickness = thickness or ns.BORDER_PIXELS
    local inner = inside and -thickness or 0
    local i, o = inner * px, (inner + thickness) * px
    local layer = inside and "OVERLAY" or "BORDER"
    local function Edge()
        local tex = region:CreateTexture(nil, layer)
        tex:SetTexture(WHITE)
        tex:SetVertexColor(unpack(BORDER_COLOR))
        -- Off the pixel grid, WoW rounds 1px edges to 0 at times (missing edges); disabling
        -- snapping keeps them visible
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
        return tex
    end
    local top, bottom, left, right = Edge(), Edge(), Edge(), Edge()
    top:SetPoint("TOPLEFT", region, "TOPLEFT", -o, o)
    top:SetPoint("BOTTOMRIGHT", region, "TOPRIGHT", o, i)
    bottom:SetPoint("TOPLEFT", region, "BOTTOMLEFT", -o, -i)
    bottom:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", o, -o)
    left:SetPoint("TOPLEFT", region, "TOPLEFT", -o, i)
    left:SetPoint("BOTTOMRIGHT", region, "BOTTOMLEFT", -i, -i)
    right:SetPoint("TOPLEFT", region, "TOPRIGHT", i, i)
    right:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", o, -i)
    return { top, bottom, left, right }
end

-- Item/action button frame (rune look, not flat): a thin light bronze edge with a wider dark
-- backdrop band inside it; the icon sits within (ns.InsetItemIcon). Returns the edge textures, so
-- callers can tint them by quality like an ns.AddBorder result (ns.ITEM_EDGE = default colour).
ns.ITEM_EDGE = { 0.627, 0.447, 0.267, 1 } -- #A07244: the lit edges of Blizzard's Forever gryphons
local ITEM_EDGE, ITEM_PAD = 1, 3 -- UI units: edge line, backdrop band
-- edge/pad (UI units) are optional: smaller buttons (auras) use a narrower band, dispellable
-- auras a wider edge that carries the dispel colour
local function EdgePixels(edge) return math.max(1, math.floor(ns.Snap(edge or ITEM_EDGE) / ns.PixelSize() + 0.5)) end
local function ItemInset(edge, pad) return EdgePixels(edge) * ns.PixelSize() + ns.Snap(pad or ITEM_PAD) end
ns.ItemInset = ItemInset

function ns.AddItemFrame(frame, edge, padUnits)
    local px = ns.PixelSize()
    local e, pad = EdgePixels(edge) * px, ns.Snap(padUnits or ITEM_PAD)
    local band = {}
    for i = 1, 4 do
        local tex = frame:CreateTexture(nil, "OVERLAY", nil, -8)
        tex:SetColorTexture(0.07, 0.055, 0.043, 1)
        band[i] = tex
    end
    band[1]:SetPoint("TOPLEFT", e, -e)
    band[1]:SetPoint("TOPRIGHT", -e, -e)
    band[1]:SetHeight(pad)
    band[2]:SetPoint("BOTTOMLEFT", e, e)
    band[2]:SetPoint("BOTTOMRIGHT", -e, e)
    band[2]:SetHeight(pad)
    band[3]:SetPoint("TOPLEFT", e, -e - pad)
    band[3]:SetPoint("BOTTOMLEFT", e, e + pad)
    band[3]:SetWidth(pad)
    band[4]:SetPoint("TOPRIGHT", -e, -e - pad)
    band[4]:SetPoint("BOTTOMRIGHT", -e, e + pad)
    band[4]:SetWidth(pad)
    frame.muiBackdropBand = band
    local edges = ns.AddBorder(frame, true, EdgePixels(edge))
    ns.PaintItemEdges(edges)
    return edges
end

-- Item/button edge colour. Plain (no r): the material, lit above and dark below like the window
-- shell's edge (Air: its fine flat line). With a colour (quality, quest, ...): flat in that colour.
function ns.PaintItemEdges(edges, r, g, b, a)
    if r or ns.IsAirFrame() then
        if not r then r, g, b, a = unpack(ns.ITEM_EDGE) end
        for _, tex in ipairs(edges) do tex:SetVertexColor(r, g, b, a or 1) end
        return
    end
    local m = ns.Material()
    local top, bottom, left, right = edges[1], edges[2], edges[3], edges[4]
    top:SetVertexColor(unpack(m.lit))
    bottom:SetVertexColor(unpack(m.dark))
    local lo, hi = CreateColor(unpack(m.dark)), CreateColor(unpack(m.lit))
    left:SetGradient("VERTICAL", lo, hi)
    right:SetGradient("VERTICAL", lo, hi)
end

-- Icon inside the item frame (call after the icon got its full-size anchors)
function ns.InsetItemIcon(frame, icon, edge, pad)
    local inset = ItemInset(edge, pad)
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
end

-- Dark panel with 1px border behind a region.
function ns.CreateBackground(region)
    local bg = region:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(STYLE.panelColor))
    registry.panels[#registry.panels + 1] = bg
    ns.AddBorder(region)
    return bg
end

-- Frame material (setting "Rahmen"): every frame building block takes its colours from here.
-- Iron is the default, bronze the warm variant. Read when frames are built (switch: reload).
ns.FRAME_MATERIALS = {
    iron = {
        lit = { 0.52, 0.53, 0.55, 1 }, dark = { 0.11, 0.115, 0.125, 1 },  -- darker iron (Benny)
        band = { 0.04, 0.042, 0.046, 0.92 },
        item = { 0.34, 0.35, 0.37, 1 },
        accentLine = { 0.42, 0.43, 0.45 },
        rim = { 0.012, 0.013, 0.015, 0.55 },
        -- painted bronze art (class animals, gem bezels) mostly desaturated and cooled to match
        ornament = { desaturate = 0.8, tint = { 0.86, 0.88, 0.92 } },
    },
}
-- Materials in the settings list: key and label. More come from the Themes module (or any addon); a
-- definition may also be a function that builds it (the class metal needs the player's class).
ns.MATERIAL_ORDER = { { "iron", L["Iron"] } }
function ns.RegisterFrameMaterial(key, label, def)
    if not ns.FRAME_MATERIALS[key] then ns.MATERIAL_ORDER[#ns.MATERIAL_ORDER + 1] = { key, label } end
    ns.FRAME_MATERIALS[key] = def
    -- like RegisterTheme: the profile was applied with iron before modules loaded
    if ns.db and ns.db.frameMaterial == key and ns.ApplySettings then ns.ApplySettings() end
end

function ns.Material()
    local choice = ns.db and ns.db.frameMaterial or "iron"
    local m = ns.FRAME_MATERIALS[choice]
    if type(m) == "function" then m = m() end
    return m or ns.FRAME_MATERIALS.iron -- a material whose module is off: iron
end
-- Painted bronze ornaments (class animals, gem bezels) follow the material without new art:
-- iron takes most of the colour out and cools them a little.
function ns.StyleOrnament(tex)
    local o = ns.Material().ornament
    if not (o and tex) then return end
    tex:SetDesaturation(o.desaturate)
    tex:SetVertexColor(o.tint[1], o.tint[2], o.tint[3])
end

-- kept in place (tables other files hold on to), refreshed from the material in ApplySettings
ns.BRONZE = { 0.72, 0.59, 0.36 }
ns.RUNE_BG = { 0.086, 0.075, 0.059 } -- window background, refreshed in ApplySettings (obsidian: black-grey)
-- Background for the big standalone windows (settings, setup, news).
-- The theme's window colour (a material with its own background overrides it, see ApplySettings):
-- mUI's own windows used the brown alone and stayed brown in the "Dark" theme
function ns.RuneBackground(alpha)
    local c = STYLE.panelColor or { 0.086, 0.075, 0.059 }
    return { c[1], c[2], c[3], ns.PanelAlpha(alpha) }
end
ns.SHADOW_TEXTURE = ns.MEDIA .. "Shadow"

-- Deep shell: stacked 1 px lines around region, from the inside out: black line, dark band (pad
-- wide), edge lit from above, black outline, optional translucent rim (opts.rim, UI units), soft
-- shadow. All drawn outside region, so it never covers content. opts.parent: frame that owns the
-- textures (default region). Returns how far it reaches beyond region, and the shell frame.
function ns.AddDeepShell(region, pad, opts)
    local px = ns.PixelSize()
    local m = ns.Material()
    local owner = opts and opts.parent or region
    local shell = CreateFrame("Frame", nil, owner)
    shell:SetFrameLevel(owner:GetFrameLevel())

    local function Tex(layer, sub)
        local t = shell:CreateTexture(nil, layer, nil, sub)
        t:SetTexture(WHITE)
        t:SetSnapToPixelGrid(false)
        t:SetTexelSnappingBias(0)
        return t
    end
    -- four strips between distance a (inner) and b (outer) beyond region
    local function Ring(a, b, layer, sub, top, bottom)
        local t1, t2, t3, t4 = Tex(layer, sub), Tex(layer, sub), Tex(layer, sub), Tex(layer, sub)
        t1:SetPoint("TOPLEFT", region, "TOPLEFT", -b, b)
        t1:SetPoint("BOTTOMRIGHT", region, "TOPRIGHT", b, a)
        t2:SetPoint("TOPLEFT", region, "BOTTOMLEFT", -b, -a)
        t2:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", b, -b)
        t3:SetPoint("TOPLEFT", region, "TOPLEFT", -b, a)
        t3:SetPoint("BOTTOMRIGHT", region, "BOTTOMLEFT", -a, -a)
        t4:SetPoint("TOPLEFT", region, "TOPRIGHT", a, a)
        t4:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", b, -a)
        bottom = bottom or top
        t1:SetVertexColor(unpack(top))
        t2:SetVertexColor(unpack(bottom))
        for _, t in ipairs({ t3, t4 }) do
            t:SetGradient("VERTICAL", CreateColor(unpack(bottom)), CreateColor(unpack(top)))
        end
        return { t1, t2, t3, t4 }
    end
    local inner = px
    if ns.IsAirFrame() then
        -- same footprint as the metal shell (layouts keep their spacing), only the fine line
        local edge = inner + pad + px
        Ring(edge - px, edge, "BORDER", 2, AIR_LINE)
        -- no shadow, but callers may toggle it (nameplates): an empty texture stands in
        shell.shadow = (opts and opts.shadowParent or shell):CreateTexture(nil, "BACKGROUND", nil, -8)
        return edge + px, shell
    end
    local black = { 0, 0, 0, 1 }
    local band = inner + pad
    local edge = band + px
    local outline = edge + px
    Ring(0, inner, "BORDER", 1, black)
    if pad > 0 then
        Ring(inner, band, "BACKGROUND", 1, m.band)
        -- a hint of light catching the inner rim of the band
        local lit = Tex("BORDER", 0)
        lit:SetVertexColor(1, 0.9, 0.7, 0.10)
        lit:SetPoint("TOPLEFT", region, "TOPLEFT", -band, band)
        lit:SetPoint("BOTTOMRIGHT", region, "TOPRIGHT", band, band - px)
    end
    Ring(band, edge, "BORDER", 2, m.lit, m.dark)
    Ring(edge, outline, "BORDER", 3, { 0, 0, 0, 0.9 })
    local reach = outline
    if opts and opts.rim then
        local rim = ns.Snap(opts.rim)
        Ring(outline, outline + rim, "BACKGROUND", 0, m.rim)
        Ring(outline + rim, outline + rim + px, "BACKGROUND", 0, { 0, 0, 0, 0.6 })
        reach = outline + rim + px
    end
    local spread = opts and opts.shadow or 12
    -- the shadow texture is filled in the middle: shells drawn above their content (minimap) put
    -- it on a frame below the content instead (opts.shadowParent)
    local shadow = (opts and opts.shadowParent or shell):CreateTexture(nil, "BACKGROUND", nil, -8)
    shadow:SetTexture(ns.SHADOW_TEXTURE)
    shadow:SetTextureSliceMargins(24, 24, 24, 24)
    if Enum.UITextureSliceMode then shadow:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched) end
    shadow:SetPoint("TOPLEFT", region, "TOPLEFT", -reach - spread, reach + spread)
    shadow:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", reach + spread, -reach - spread)
    shell.shadow = shadow -- on opts.shadowParent it doesn't follow the shell's visibility
    return outline, shell
end

-- Window frame (building block B8): the deep shell around the window with a translucent dark rim
-- outside it, no corner ornaments. Call after the background (UI.Box with noBorder).
-- opts.small: menus, tooltips, dialogs (narrower band and rim). opts.target: visible area.
-- How far the window frame reaches beyond the window (band, lines, rim): things docked outside a
-- window (side tabs, detail panes) keep clear of it
-- Air draws only its fine line (AddDeepShell), so the reach is that line's: windows then put the line
-- itself on the screen margin, in line with the micro menu (#167). The metal shell reaches out to its rim.
function ns.WindowFrameReach()
    local px = ns.PixelSize()
    if ns.IsAirFrame() then return 2 * px + ns.Snap(2) end -- outer edge of the line
    return 4 * px + ns.Snap(2) + ns.Snap(4)
end
-- Thin deep shell for slim bars (XP, reputation, threat ...): 1 unit band, no rim
function ns.AddThinShell(region) return ns.AddDeepShell(region, ns.Snap(1), { shadow = 6 }) end
function ns.ThinShellReach() return 3 * ns.PixelSize() + ns.Snap(1) end
-- reach of a deep shell with band pad (outline = 3 lines + band), and of the small window frame
function ns.ShellReach(pad) return 3 * ns.PixelSize() + ns.Snap(pad) end
function ns.SmallFrameReach()
    if ns.IsAirFrame() then return 2 * ns.PixelSize() + ns.Snap(1) end
    return 4 * ns.PixelSize() + ns.Snap(1) + ns.Snap(3)
end

-- Minimap frame: the deep shell without the translucent rim (Benny); its outer edge keeps the
-- 25 px screen margin, so the map itself sits that much further in
function ns.MinimapFrameReach() return ns.ShellReach(2) end -- its deep shell, band 2 (was 1 px too much)

-- x offset for side tabs right of a window
function ns.SideTabX() return ns.WindowFrameReach() + ns.Snap(4) end

function ns.RuneFrame(frame, opts)
    local small = opts and opts.small
    local anchor = opts and opts.target or frame -- visible area, e.g. a skinned frame's inner border
    local _, shell = ns.AddDeepShell(anchor, ns.Snap(small and 1 or 2),
        { rim = small and 3 or 4, parent = frame, shadow = small and 10 or 16 })
    -- clamped windows keep their whole frame on screen, not just the content (own frames only:
    -- Blizzard's skinned frames stay untouched)
    local name = frame:GetName()
    if anchor == frame and (not name or name:find("^MeredanUI")) and frame:IsClampedToScreen() and not frame:IsProtected() then
        local reach = small and ns.SmallFrameReach() or ns.WindowFrameReach()
        frame:SetClampRectInsets(-reach, reach, reach, -reach)
    end
    local parts = { shell = shell }
    function parts:SetShown(shown) shell:SetShown(shown) end
    return parts
end

-- Bars glide to new values (Blizzard's built-in interpolation - works with secret values);
-- oUF elements read .smoothing. On unit change they jump instantly (SnapBars).
ns.SMOOTH = Enum.StatusBarInterpolation.ExponentialEaseOut

-- New target / nameplate: don't glide from the previous unit's value
local function SnapBars(frame)
    for _, key in ipairs({ "Health", "Power", "AdditionalPower", "Stagger" }) do
        local bar = frame[key]
        if bar and bar.SetToTargetValue then bar:SetToTargetValue() end
    end
end

function ns.SnapBarsOnUnitChange(frame)
<<<<<<< HEAD
    ns.Hook("Hook Style.lua:763", frame, "UpdateAllElements", SnapBars)
=======
    ns.Hook("Hook Style.lua:765", frame, "UpdateAllElements", SnapBars)
>>>>>>> feature/interface-width
end

-- Subtle highlight over region while the mouse is over frame (unit and group frames).
function ns.AddHoverHighlight(frame, region, alpha)
    local highlight = region:CreateTexture(nil, "OVERLAY")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, alpha or 0.06)
    highlight:Hide()
<<<<<<< HEAD
    ns.HookScript(frame, "OnEnter", "OnEnter Style.lua:776", function() highlight:Show() end)
    ns.HookScript(frame, "OnLeave", "OnLeave Style.lua:777", function() highlight:Hide() end)
=======
    ns.HookScript(frame, "OnEnter", "OnEnter Style.lua:779", function() highlight:Show() end)
    ns.HookScript(frame, "OnLeave", "OnLeave Style.lua:780", function() highlight:Hide() end)
>>>>>>> feature/interface-width
    return highlight
end

function ns.CreateBar(parent, height)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetHeight(height)
    bar.smoothing = ns.SMOOTH
    bar:SetStatusBarTexture(STYLE.barTexture)

    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(STYLE.barTexture)
    bg:SetVertexColor(0.1, 0.1, 0.1)
    -- the empty part of the bar follows the background opacity; texture alpha, so every theme's
    -- colouring of the background (lost health, dark bars, empty colour) stays as it is
    bg:SetAlpha(ns.PanelAlpha(1))
    bar.bg = bg
    bar.PostUpdateColor = ns.ColorBarBackground
    registry.bars[#registry.bars + 1] = bar
    return bar
end

-- oUF callback, empty bar part: neutral (theme) or darkened bar color.
-- Read the color from the bar itself - also covers special resources oUF sets
-- without a color object.
-- "Glass" theme: a texture from the end of the fill to the far edge of the bar shows the lost
-- part in the bar colour, the fill itself is hidden. Anchored to the fill texture, so it needs no
-- health values (they can be secret) and follows smoothing.
local function ShowLostHealth(bar)
    local fill = bar:GetStatusBarTexture()
    local lost = bar.muiLost
    if not lost then
        lost = bar:CreateTexture(nil, "ARTWORK")
        lost:SetTexture(STYLE.barTexture)
        bar.muiLost = lost
    end
    lost:ClearAllPoints()
    if bar:GetReverseFill() then
        lost:SetPoint("TOPRIGHT", fill, "TOPLEFT")
        lost:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT")
    else
        lost:SetPoint("TOPLEFT", fill, "TOPRIGHT")
        lost:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT")
    end
    local r, g, b = bar:GetStatusBarColor()
    if ns.Readable(r) then lost:SetVertexColor(r, g, b, 0.9) end
    lost:Show()
    fill:SetAlpha(0)
    bar.bg:SetVertexColor(0, 0, 0, 0)
end

function ns.ColorBarBackground(bar)
    if bar.muiLost and not (STYLE.lostHealth and bar.isHealth) then
        bar.muiLost:Hide()
        bar:GetStatusBarTexture():SetAlpha(1)
    end
    if STYLE.lostHealth and bar.isHealth then
        ShowLostHealth(bar)
        return
    end
    if STYLE.lostHealth then -- other bars (power, class resources): track see-through like the health bar
        bar.bg:SetVertexColor(0, 0, 0, 0.25)
        return
    end
    if STYLE.darkHealth and bar.isHealth then
        bar:SetStatusBarColor(unpack(STYLE.darkHealth))
        bar.bg:SetVertexColor(unpack(STYLE.healthEmpty))
        return
    end
    if STYLE.emptyColor then
        bar.bg:SetVertexColor(unpack(STYLE.emptyColor))
        return
    end
    local r, g, b = bar:GetStatusBarColor()
    if not ns.Readable(r) then return end
    local m = STYLE.bgMultiplier
    bar.bg:SetVertexColor(r * m, g * m, b * m)
end

-- oUF callback for the power bar: class color for players in the dark theme.
function ns.ColorPowerBar(bar, unit)
    if STYLE.powerClassColor and unit then
        local isPlayer = UnitIsPlayer(unit)
        if ns.Readable(isPlayer) and isPlayer then
            local _, class = UnitClass(unit)
            local color = ns.Readable(class) and ns.oUF.colors.class[class]
            if color then bar:SetStatusBarColor(color:GetRGB()) end
        end
    end
    ns.ColorBarBackground(bar)
end

-- Shorten long names: leading words to their initial ("S. D. d. Elder"), the last word stays.
-- Measures the real text width in the FontString's font, so it works for any language.
-- Without spaces (e.g. Chinese) or if it still doesn't fit, WoW truncates with "...".
-- Secret names stay as they are.
local UTF8_CHAR = "^[%z\1-\127\194-\244][\128-\191]*"
local nameProbe
local shortNames, shortCount = {}, 0
local SHORT_MAX = 500 -- nameplates bring new names all the time: start over at the cap

-- maxWidth optional: nameplates must not be measured, so the width is passed in.
function ns.ShortenName(name, fontString, maxWidth)
    if not ns.Readable(name) or name == "" then return name end
    -- If the field already held a secret name, its width is secret too: do nothing
    maxWidth = maxWidth or fontString:GetWidth()
    if not ns.Readable(maxWidth) or maxWidth <= 1 then return name end
    local font, size, flags = fontString:GetFont()
    if not font then return name end
    local key = ("%s|%s|%d|%s|%d"):format(name, font, size, flags or "", maxWidth)
    if shortNames[key] then return shortNames[key] end

    nameProbe = nameProbe or UIParent:CreateFontString(nil, "BACKGROUND")
    nameProbe:Hide()
    nameProbe:SetFont(font, size, flags)
    local function Fits(text)
        nameProbe:SetText(text)
        return nameProbe:GetUnboundedStringWidth() <= maxWidth
    end

    local result = name
    if not Fits(name) then
        local words = {}
        for word in name:gmatch("%S+") do words[#words + 1] = word end
        for i = 1, #words - 1 do
            words[i] = (words[i]:match(UTF8_CHAR) or words[i]) .. "."
            result = table.concat(words, " ")
            if Fits(result) then break end
        end
    end
    shortCount = shortCount + 1
    if shortCount > SHORT_MAX then
        wipe(shortNames)
        shortCount = 1
    end
    shortNames[key] = result
    return result
end

-- Empty slot background (action bars, bags): Blizzard's slot art, cropped at the edges
-- (rounded corners/frame) to fit our square border. The art is semi-transparent,
-- so an opaque dark base goes underneath.
-- Empty slot like Blizzard's action button: its brown background plus the slot art on top, both
-- opaque, cropped at the edges (rounded corners) to fit our square frame
local SLOT_BG_ATLAS = "UI-HUD-ActionBar-IconFrame-Background"
local SLOT_ATLAS = "ui-hud-actionbar-iconframe-slot"
local SLOT_CROP = 0.15 -- fraction cropped on each side

local function CropAtlas(texture, atlas)
    texture:SetAtlas(atlas)
    local ulx, uly, _, lly, urx = texture:GetTexCoord()
    local w, h = urx - ulx, lly - uly
    texture:SetTexCoord(ulx + w * SLOT_CROP, urx - w * SLOT_CROP, uly + h * SLOT_CROP, lly - h * SLOT_CROP)
end

function ns.AddSlotBackground(frame)
    local base = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    base:SetAllPoints()
    CropAtlas(base, SLOT_BG_ATLAS)
    local slot = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    slot:SetAllPoints()
    CropAtlas(slot, SLOT_ATLAS)
    base:SetAlpha(ns.PanelAlpha(1)) -- empty slots follow the background opacity
    slot:SetAlpha(ns.PanelAlpha(1))
    return base, slot
end

-- Titles/headings: Cinzel or mUI Bold (setting; existing installs default to mUI, see Core.lua)
function ns.DisplayFontChoice()
    return ns.db and ns.db.displayFont or ns.root and ns.root.displayFontDefault or "cinzel"
end
function ns.DisplayFont()
    return ns.DisplayFontChoice() == "mui" and ns.BOLD_FONT or ns.DISPLAY_FONT
end

-- Font face per role: "bold" (names, headings), "text" (body text), otherwise mUI.
function ns.FontFor(role)
    if role == "display" then return ns.DisplayFont() end -- titles and section headings
    if role == "bold" then return STYLE.boldFont or ns.BOLD_FONT end
    if role == "text" then return STYLE.textFont or ns.TEXT_FONT end
    if role == "light" then return ns.LIGHT_FONT end -- grey and small texts, one step thinner
    if role == "displayLight" then -- small headings (bag categories): Cinzel stays, the mUI choice gets the thin cut
        return ns.DisplayFontChoice() == "mui" and ns.LIGHT_FONT or ns.DISPLAY_FONT
    end
    return STYLE.font
end

-- Font size: small/medium/large scales all mUI texts proportionally (headings stay larger than
-- body text). Floor: no text below 10 physical pixels - WoW font sizes are UI units, so a
-- "10" would be ~9px on 1080p.
ns.FONT_SCALES = { small = 0.9, medium = 1, large = 1.12 }
local MIN_FONT_PIXELS = 10
function ns.FontPx(size)
    local factor = ns.FONT_SCALES[ns.db and ns.db.fontSize or "medium"] or 1
    local value = math.max(size * factor, MIN_FONT_PIXELS * ns.PixelSize())
    return math.floor(value * 2 + 0.5) / 2 -- half steps
end

function ns.SetFont(text, size, flags, role)
    registry.texts[text] = { size, flags or "", role }
    text:SetFont(ns.FontFor(role), ns.FontPx(size), flags or "")
end

-- switch a text's font role, keeping its size and flags (UI.Text: grey texts follow their colour)
function ns.SetFontRole(text, role)
    local entry = registry.texts[text]
    if entry and entry[3] ~= role then ns.SetFont(text, entry[1], entry[2], role) end
end

function ns.CreateText(parent, size, justify, flags, role)
    local text = parent:CreateFontString(nil, "OVERLAY")
    ns.SetFont(text, size or STYLE.fontSize, flags, role)
    text:SetShadowOffset(1, -1)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    return text
end

-- Compact time left: seconds without unit (59), above that 2m or 1h.
-- The time is a secret in combat, so a Blizzard formatter does the formatting, not Lua.
local function CreateDurationFormatter()
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then return end
    local UP = Enum.NumericRuleFormatRounding.Up
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    ---@diagnostic disable-next-line: undefined-field -- 12.1 API, missing from annotations
    formatter:SetBreakpoints({
        { threshold = 0, step = 1, rounding = UP, format = "%.0f" },
        { threshold = 90, format = "%.0fm", components = { { div = 60, step = 1, rounding = UP } } },
        { threshold = 5400, format = "%.0fh", components = { { div = 3600, step = 1, rounding = UP } } },
    })
    return formatter
end
ns.DurationFormatter = CreateDurationFormatter()

-- Aura border colors by dispel type; "None" = black like the normal border.
local function DispelBorderColors(colors)
    local map = {}
    for name, color in pairs(colors.dispel) do map[name] = color end
    map.None = CreateColor(unpack(BORDER_COLOR))
    return map
end

-- Hidden spells (Settings > Buffs & debuffs): spell IDs the player doesn't want to see. Aura groups
-- are added through ns.AuraGroup with an area ("frames", "player" = left of the minimap, "plates");
-- the list goes into their candidate filters and changes apply right away. Blizzard only filters
-- where it may read the spell ID: debuffs on enemies, buffs on you and your group - not debuffs on
-- you or buffs on enemies (AuraContainerUtil.CanApplyIdentityCandidateFilters).
local hiddenGroups = {}
local HIDDEN_DEFAULT_AREAS = { frames = true, player = true, plates = false }
function ns.HiddenAuraArea(area)
    local areas = ns.db and ns.db.auraHiddenIn
    local on = areas and areas[area]
    if on == nil then on = HIDDEN_DEFAULT_AREAS[area] end
    return on == true
end
local function HiddenFilters(base, area)
    local list = ns.db and ns.db.auraHidden
    if not (list and next(list) and ns.HiddenAuraArea(area)) then return base end
    local filters = {}
    if base then for key, value in pairs(base) do filters[key] = value end end
    filters.excludeSpellIDs = {}
    for id in pairs(list) do filters.excludeSpellIDs[id] = true end
    return filters
end
-- container: an oUF aura element (key = nil, AddGroup makes one) or an AuraContainer (key given)
function ns.AuraGroup(container, area, filter, options, key)
    -- own copy: callers may share one options table between frames (nameplates)
    local copy = {}
    for k, v in pairs(options or {}) do copy[k] = v end
    options = copy
    local base = options.candidateFilters
    options.candidateFilters = HiddenFilters(base, area)
    if key then
        container:AddAuraGroup(key, filter, options)
    else
        key = container:AddGroup(filter, options)
    end
    hiddenGroups[#hiddenGroups + 1] = { container = container, key = key, base = base, area = area }
    return key
end
function ns.ApplyHiddenAuras()
    -- the buff bar holds secure cancel buttons: re-filtering moves them, so not in combat
    if InCombatLockdown() then return ns.AfterCombat(ns.ApplyHiddenAuras) end
    for _, group in ipairs(hiddenGroups) do
        pcall(group.container.SetAuraGroupCandidateFilters, group.container, group.key, HiddenFilters(group.base, group.area) or {})
    end
end

-- oUF callback for new aura buttons: 1px border inside the icon.
-- options.dispelBand: "harmful" or "helpful" - the border becomes 2px and Blizzard
-- tints it by dispel type (magic blue, poison green ...). The type is a secret in combat,
-- so Blizzard does the coloring, not us.
-- ("preview" in test mode: thickness only, test mode sets the color.)
-- options.desaturate: gray icon (e.g. other players' debuffs on the target).
local AURA_PAD = 2 -- UI units: aura icons are small, a narrower band than action buttons
function ns.StyleAuraButton(element, button, options)
    button.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.Icon:SetDesaturated(options and options.desaturate or false)

    -- item frame like action buttons and bags: bronze edge and dark band; on dispellable auras the
    -- (wider) edge takes the dispel colour
    local dispelBand = options and options.dispelBand
    local edge, pad = (options and options.edge) or (dispelBand and 2 or 1), AURA_PAD -- edge: same icon size as neighbours
    local size = (element and element.size) or button:GetWidth() or 0
    if size > 0 and size <= 20 then pad = 1 end -- tiny group frame auras keep a usable icon
    local border
    if options and options.plainBorder then
        -- frame-sized dispel highlight (group frames): just the coloured edge, no band
        pad = 0
        border = ns.AddBorder(button, true, 2)
    else
        border = ns.AddItemFrame(button, edge, pad)
        ns.InsetItemIcon(button, button.Icon, edge, pad)
    end
    button.FrameBorder = border

    if dispelBand and button.AddDispelTypeTexture then
        element.dispelBorderColors = element.dispelBorderColors or DispelBorderColors(element.__owner.colors)
        for _, edge in ipairs(border) do
            button:AddDispelTypeTexture(edge, {
                style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
                showWhenHarmful = dispelBand == "harmful",
                showWhenHelpful = dispelBand == "helpful",
                showWithoutDispelType = dispelBand == "harmful",
                customDispelColorMap = element.dispelBorderColors,
            })
        end
    end

    -- Swipe darkens over time instead of starting dark; only our text shows the time left.
    -- It stays inside the border.
    local cooldown = button.Cooldown
    if cooldown then
        local inset = ItemInset(edge, pad)
        cooldown:ClearAllPoints()
        cooldown:SetPoint("TOPLEFT", inset, -inset)
        cooldown:SetPoint("BOTTOMRIGHT", -inset, inset)
        cooldown:SetHideCountdownNumbers(true)
        cooldown:SetReverse(true)
        cooldown:SetDrawEdge(false)
        cooldown:SetSwipeColor(0, 0, 0, 0.6)
    end

    if button.Time then
        button.Time:ClearAllPoints()
        -- Half a pixel right: an odd-width text ("42m") on an even-width icon lands on a half pixel
        -- and the game rounds it left, so it looked off-centre (#140). Even widths are unchanged.
        button.Time:SetPoint("CENTER", button, "CENTER", ns.PixelSize() / 2, 0)
        ns.SetFont(button.Time, STYLE.fontSize + 1, "OUTLINE")
    end
    if button.Count then
        button.Count:ClearAllPoints()
        button.Count:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
        ns.SetFont(button.Count, STYLE.fontSize - 2, "OUTLINE")
    end
end

-- Class resource (combo points, holy power ...) as a row of equal-width segments.
local CHARGED_COLOR = { 0.35, 0.75, 1 } -- charged combo points

-- Own class resource colors where Blizzard's don't fit (oUF.colors.power[token]).
-- Reputation colors per standing (1 Hated ... 8 Exalted) in the Surf palette:
-- red -> orange -> sand -> greens, Exalted in mUI green.
-- Never modify Blizzard's FACTION_BAR_COLORS (changing a global table = taint).
local function Hex(hex) return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 } end
ns.REP_COLORS = {
    [1] = Hex("b8564e"), [2] = Hex("c66a62"), [3] = Hex("d39a6a"), [4] = Hex("dcc98a"),
    [5] = Hex("9cc27e"), [6] = Hex("7fbf8e"), [7] = Hex("6fb8a6"), [8] = Hex("8ecbb4"),
}
function ns.RepColor(reaction)
    local color = ns.REP_COLORS[reaction] or ns.REP_COLORS[8]
    return color[1], color[2], color[3]
end

-- Power colors in the Surf palette: pastels matching Surf Green instead of Blizzard's bright tones.
ns.POWER_COLORS = {
    ARCANE_CHARGES = { 0.64, 0.42, 0.98 },          -- arcane charges: spell purple instead of Blizzard blue
    MANA = { 111 / 255, 143 / 255, 207 / 255 },     -- #6F8FCF
    RAGE = { 198 / 255, 106 / 255, 98 / 255 },      -- #C66A62
    ENERGY = { 220 / 255, 201 / 255, 138 / 255 },   -- #DCC98A
    FOCUS = { 211 / 255, 154 / 255, 106 / 255 },    -- #D39A6A
}

-- Combo points graded yellow > orange > red, hotter as they fill.
local COMBO_GRADIENT = {
    { 1, 0.85, 0.2 },
    { 1, 0.5, 0.1 },
    { 0.9, 0.15, 0.1 },
}

-- Color for segment index of max (linear blend between stops).
function ns.ComboPointColor(index, max)
    local pos = (max > 1) and (index - 1) / (max - 1) * (#COMBO_GRADIENT - 1) + 1 or 1
    local lower = math.min(math.floor(pos), #COMBO_GRADIENT - 1)
    local f = pos - lower
    local a, b = COMBO_GRADIENT[lower], COMBO_GRADIENT[lower + 1]
    return a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f
end

-- Distribute segments over the current count in whole pixels. With element.width the bar has a
-- fixed width (= main action bar, same for all classes) and boxes adapt. The rounding
-- remainder goes 1px per box, alternating from the outside in, so the outer edges line up
-- exactly with the action bar.
function ns.LayoutClassPower(element, max)
    local px = ns.PixelSize()
    local strip = element.strip
    local gapPx = element.gapPixels
    if element.width then strip:SetWidth(element.width) end
    local totalPx = math.floor(strip:GetWidth() / px + 0.5)
    local segmentPx = math.floor((totalPx - (max - 1) * gapPx) / max)
    local restPx = totalPx - max * segmentPx - (max - 1) * gapPx

    local widths = {}
    for i = 1, max do widths[i] = segmentPx end
    if element.boxes then
        local left, right = 1, max
        for n = 1, restPx do
            if n % 2 == 1 then
                widths[left] = widths[left] + 1
                left = left + 1
            else
                widths[right] = widths[right] + 1
                right = right - 1
            end
        end
    else
        widths[max] = widths[max] + restPx -- no boxes: remainder goes to the last segment
    end

    local x = 0
    for i = 1, max do
        local bar = element[i]
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", strip, "TOPLEFT", x * px, 0)
        bar:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", x * px, 0)
        bar:SetWidth(widths[i] * px)
        x = x + widths[i] + gapPx
    end
end

local function ClassPower_PostUpdateColor(element, color)
    element.color = color
end

local function ClassPower_PostUpdate(element, _, max, _, hasMaxChanged, powerType, ...)
    if hasMaxChanged and max and max > 0 then ns.LayoutClassPower(element, max) end

    local color = element.color
    if powerType == "COMBO_POINTS" and max and max > 0 then
        for i = 1, max do element[i]:SetStatusBarColor(ns.ComboPointColor(i, max)) end
    elseif color then
        for i = 1, #element do element[i]:SetStatusBarColor(color:GetRGB()) end
    end
    for n = 1, select("#", ...) do
        local bar = element[select(n, ...)]
        if bar then bar:SetStatusBarColor(unpack(CHARGED_COLOR)) end
    end
    for i = 1, #element do ns.ColorBarBackground(element[i]) end
end

-- Show the bar only while the class has a class resource.
local function ClassPower_PostVisibility(element, isVisible)
    element.strip:SetShown(isVisible)
end

-- Class resource (position set by the layout via element.strip).
--   without width: one bordered bar, segments separated by a thin dark line
--   with width:    individual boxes with their own 1px border, bar always width wide
function ns.CreateClassPower(parent, height, width)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetHeight(height)
    if not width then ns.CreateBackground(strip) end

    local element = { strip = strip, width = width, boxes = width ~= nil, gapPixels = width and 4 or 1 }
    -- player class bar (fixed width): each point is a box in the same item frame as the action
    -- buttons below it (frame-material edge, dark band), the fill shaded like the health bars
    local deep = width ~= nil
    -- Set width immediately: without it the strip has no position, and everything anchored
    -- to it (stagger, center power) would be invisible.
    if width then strip:SetWidth(width) end
    for i = 1, 10 do
        local bar = ns.CreateBar(strip, height)
        bar.PostUpdateColor = nil -- color comes from ClassPower_PostUpdate
        bar.followsTheme = true
        if deep then
            bar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
            bar.muiShaded = true
            ns.AddItemFrame(bar, 1, 2)
        end
        element[i] = bar
    end
    element.PostUpdateColor = ClassPower_PostUpdateColor
    element.PostUpdate = ClassPower_PostUpdate
    element.PostVisibility = ClassPower_PostVisibility
    return element
end

-- Monk (Brewmaster): stagger as a bar in place of the class bar, fraction of max health;
-- green/yellow/red like Blizzard (from 30% / 60%).
local STAGGER_COLORS = { { 0.52, 1, 0.52 }, { 1, 0.98, 0.72 }, { 1, 0.42, 0.42 } }
ns.STAGGER_COLORS = STAGGER_COLORS

function ns.StaggerColor(percent)
    if percent >= 0.6 then return STAGGER_COLORS[3] end
    if percent > 0.3 then return STAGGER_COLORS[2] end
    return STAGGER_COLORS[1]
end

-- Replaces oUF's color logic: uses readable values only (secret -> color unchanged).
local function Stagger_UpdateColor(frame)
    local element = frame.Stagger
    local cur, max = element.cur, element.max
    if not (ns.Readable(cur) and ns.Readable(max)) or max <= 0 then return end
    element:SetStatusBarColor(unpack(ns.StaggerColor(cur / max)))
    ns.ColorBarBackground(element)
end

local function Stagger_PostUpdate(element, cur, max)
    element.cur, element.max = cur, max
    element.Text:SetText(AbbreviateNumbers(cur)) -- secret-safe
end

function ns.CreateStagger(parent, height, width)
    local bar = ns.CreateBar(parent, height)
    bar:SetWidth(width)
    bar.followsTheme = true
    ns.AddBorder(bar)
    bar.Text = ns.CreateText(bar, 10, "CENTER", "OUTLINE")
    bar.Text:SetPoint("CENTER", 0, 0)
    bar.UpdateColor = Stagger_UpdateColor
    bar.PostUpdate = Stagger_PostUpdate
    bar.PostUpdateColor = nil
    return bar
end

-- Center power (Balance, Shadow, Elemental): the spec resource moves to the class bar slot and
-- the player frame's power bar shows mana. Based on spec - also in caster form where the
-- displayed resource is mana - but not in cat/bear (energy/rage as usual).
local CENTER_POWER = {
    [102] = Enum.PowerType.LunarPower, -- Balance druid: Astral Power
    [258] = Enum.PowerType.Insanity,   -- Shadow priest: Insanity
    [262] = Enum.PowerType.Maelstrom,  -- Elemental shaman: Maelstrom
}
local centerPowerType -- resource of the current spec or nil

local function UpdateCenterPowerType()
    local index = C_SpecializationInfo.GetSpecialization()
    local specID = index and C_SpecializationInfo.GetSpecializationInfo(index)
    centerPowerType = specID and CENTER_POWER[specID]
end

-- Center resource while the displayed resource is mana or the spec resource.
function ns.CenterPowerType(unit)
    if unit ~= "player" or not centerPowerType then return end
    local displayed = UnitPowerType("player")
    if not ns.Readable(displayed) then return end
    if displayed == Enum.PowerType.Mana or displayed == centerPowerType then return centerPowerType end
end

function ns.UsesCenterPower(unit)
    return ns.CenterPowerType(unit) ~= nil
end

-- Bordered bar with value text; updates itself via events.
function ns.CreateCenterPower(parent, height, width)
    local bar = ns.CreateBar(parent, height)
    bar:SetWidth(width)
    bar.followsTheme = true
    ns.AddBorder(bar)
    bar.Text = ns.CreateText(bar, 10, "CENTER", "OUTLINE")
    bar.Text:SetPoint("CENTER", 0, 0)
    bar:Hide()

    function bar:Update(event)
        if event == "PLAYER_SPECIALIZATION_CHANGED" or event == "PLAYER_ENTERING_WORLD" or not event then
            UpdateCenterPowerType()
        end
        if self.testing then return end
        local powerType = ns.CenterPowerType("player")
        self:SetShown(powerType ~= nil)
        if not powerType then return end
        local color = ns.oUF.colors.power[powerType]
        if color and color.GetRGB then self:SetStatusBarColor(color:GetRGB()) end
        ns.ColorBarBackground(self)
        self:SetMinMaxValues(0, UnitPowerMax("player", powerType))
        self:SetValue(UnitPower("player", powerType), ns.SMOOTH)
        self.Text:SetText(AbbreviateNumbers(UnitPower("player", powerType))) -- secret-safe
    end

    bar:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
    bar:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    bar:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    bar:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
    bar:RegisterEvent("PLAYER_ENTERING_WORLD")
<<<<<<< HEAD
    ns.SetScript(bar, "OnEvent", "OnEvent Style.lua:1378", bar.Update)
=======
    ns.SetScript(bar, "OnEvent", "OnEvent Style.lua:1380", bar.Update)
>>>>>>> feature/interface-width
    bar:Update()
    return bar
end

-- Death Knight runes: 6 boxes like the class bar (position via element.strip).
-- Fill while recharging; color by spec (Blood/Frost/Unholy).
function ns.CreateRunes(parent, height, width)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetHeight(height)
    local element = { strip = strip, width = width, boxes = true, gapPixels = 4 }
    for i = 1, 6 do
        local bar = ns.CreateBar(strip, height)
        bar.PostUpdateColor = nil -- oUF colors all runes, then Runes.PostUpdateColor
        bar.followsTheme = true
        ns.AddBorder(bar)
        element[i] = bar
    end
    element.colorSpec = true
    element.sortOrder = "asc" -- ready runes first
    element.PostUpdateColor = function(runes)
        for i = 1, #runes do ns.ColorBarBackground(runes[i]) end
    end
    ns.LayoutClassPower(element, 6)
    return element
end

function ns.IconPath(name)
    return ns.MEDIA .. "Icons\\" .. name
end

-- Set an icon texture by name (flat white icons from Media/Icons, tinted by the caller).
-- The third argument (flat) is left over from painted icons and ignored.
-- TRILINEAR uses mipmaps, so the 64/128 px sources stay smooth at 12-18 px.
function ns.SetIcon(tex, name)
    tex:SetTexture(ns.IconPath(name), nil, nil, "TRILINEAR")
end

-- Pixel-exact status icons: Media/Icons/Status/<n>.tga holds these icons drawn at n x n physical
-- pixels (tools/build_status_icons.py, same order, 4x4 grid on a power-of-two canvas). Shown at
-- exactly n pixels on whole-pixel positions they stay sharp; a scaled 128 px texture never does.
-- Setting iconStyle "3d": Media/Icons/Status3D/<n>.tga, rendered 3D icons with their colour baked
-- in (5 per row), so they are not tinted; summon states and AFK need their own slots there.
local STATUS_SHEET = { Dead = 0, Ghost = 1, Resurrect = 2, Combat = 3, Summon = 4, Resting = 5, Quest = 6,
    Phase = 7, Offline = 8, ReadyPending = 9, Check = 10, Close = 11, Leader = 12, Assistant = 13,
    SummonAccepted = 4, SummonDeclined = 4, Afk = 5 }
local STATUS_SHEET_3D = { Dead = 0, Ghost = 1, Resurrect = 2, Combat = 3, Summon = 4, Resting = 5, Quest = 6,
    Phase = 7, Offline = 8, ReadyPending = 9, Check = 10, Close = 11, Leader = 12, Assistant = 13,
    SummonAccepted = 14, SummonDeclined = 15, Afk = 16 }
local SHEET_MIN, SHEET_MAX = 10, 40

function ns.Icons3D() return not ns.db or ns.db.iconStyle ~= "flat" end

local function SetStatusTexture(tex, name, n)
    local is3D = ns.Icons3D()
    local slot = (is3D and STATUS_SHEET_3D or STATUS_SHEET)[name]
    tex.muiIs3D = nil
    if not slot or not n then
        tex:SetTexCoord(0, 1, 0, 1)
        return ns.SetIcon(tex, STATUS_SHEET[name] and name:gsub("^Summon%a+", "Summon"):gsub("^Afk$", "Resting") or name)
    end
    local grid = is3D and 5 or 4
    local canvas = 1
    while canvas < grid * n do canvas = canvas * 2 end
    local col, row = slot % grid, math.floor(slot / grid)
    tex:SetTexture(ns.MEDIA .. "Icons\\" .. (is3D and "Status3D" or "Status") .. "\\" .. n, nil, nil, "NEAREST")
    tex:SetTexCoord(col * n / canvas, (col + 1) * n / canvas, row * n / canvas, (row + 1) * n / canvas)
    tex.muiIs3D = is3D
end

-- Flat icons are white and take the status colour; 3D icons carry their own colour.
local function TintStatusIcon(icon)
    if icon.muiIs3D then
        icon:SetVertexColor(1, 1, 1)
    elseif icon.muiColor then
        icon:SetVertexColor(unpack(icon.muiColor))
    end
    -- the 3D renders have their own dark outline; the flat drop shadow would double it
    if icon.shadow then icon.shadow:SetVertexColor(0, 0, 0, icon.muiIs3D and 0 or 0.85) end
end

-- Move a status icon by less than a pixel so its edges sit on the screen's pixel grid. Keeps the
-- anchor it was given (icon.muiAnchor); needs a resolved position, else the next resnap does it.
local statusIcons = setmetatable({}, { __mode = "k" })
local function SnapStatusIcon(icon)
    local a = icon.muiAnchor
    if not a then
        local point, rel, relPoint, x, y = icon:GetPoint(1)
        if not point then return end
        a = { point, rel, relPoint, x, y }
        icon.muiAnchor = a
    end
    icon:SetPoint(a[1], a[2], a[3], a[4], a[5])
    local left, top, px = icon:GetLeft(), icon:GetTop(), icon.muiPx
    if not left or not top then return end
    local dx = (math.floor(left / px + 0.5) - left / px) * px
    local dy = (math.floor(top / px + 0.5) - top / px) * px
    if math.abs(dx) > 0.001 or math.abs(dy) > 0.001 then
        icon:SetPoint(a[1], a[2], a[3], a[4] + dx, a[5] + dy)
    end
end

-- Anchor a status icon (replaces SetPoint for them) and snap it.
function ns.PlaceStatusIcon(icon, point, rel, relPoint, x, y)
    icon:ClearAllPoints()
    icon.muiAnchor = { point, rel, relPoint, x or 0, y or 0 }
    SnapStatusIcon(icon)
end

-- Frames move (group roster, layout change): snap every visible status icon again, a moment later
-- when the secure headers have placed their buttons.
local function ResnapAll()
    for icon in pairs(statusIcons) do
        if icon:IsVisible() then SnapStatusIcon(icon) end
    end
end
local resnapQueued
function ns.SnapStatusIcons()
    if resnapQueued then return end
    resnapQueued = true
<<<<<<< HEAD
    ns.After("Timer Style.lua:1502", 0.2, function() resnapQueued = false; ResnapAll() end)
end
ns:On("PLAYER_ENTERING_WORLD", "Style.lua:1504", ns.SnapStatusIcons)
ns:On("GROUP_ROSTER_UPDATE", "Style.lua:1505", ns.SnapStatusIcons)
=======
    ns.After("Timer Style.lua:1507", 0.2, function() resnapQueued = false; ResnapAll() end)
end
ns:On("PLAYER_ENTERING_WORLD", "Style.lua:1509", ns.SnapStatusIcons)
ns:On("GROUP_ROSTER_UPDATE", "Style.lua:1510", ns.SnapStatusIcons)
>>>>>>> feature/interface-width

-- Status icon tinted in color, with a same-size dark copy offset down-right as drop shadow (a rim
-- looked muddy). size is rounded to whole pixels. The shadow follows the icon's Show/Hide.
-- Icons: Material Design Icons / Material Symbols, Apache 2.0 (Media/Icons/CREDITS.txt).
function ns.CreateStatusIcon(parent, name, size, color)
    local px = PixelUtil.GetPixelToUIUnitFactor() / parent:GetEffectiveScale()
    local n = math.max(math.floor(size / px + 0.5), 1)
    local icon = parent:CreateTexture(nil, "OVERLAY", nil, 7)
    icon:SetSize(n * px, n * px)
    icon.muiPx = px
    icon.muiPixels = (n >= SHEET_MIN and n <= SHEET_MAX) and n or nil
    icon.muiName, icon.muiColor = name, color
    SetStatusTexture(icon, name, icon.muiPixels)

    local shadow = parent:CreateTexture(nil, "OVERLAY", nil, 6)
    SetStatusTexture(shadow, name, icon.muiPixels)
    shadow:SetSize(n * px, n * px)
    shadow:SetPoint("CENTER", icon, "CENTER", 2 * px, -2 * px)
    -- snap once when it appears (Show is called on every health update, so only on the change)
    local function Shown(shown)
        shadow:SetShown(shown)
        if shown and not icon.muiSnapped then SnapStatusIcon(icon) end
        icon.muiSnapped = shown
    end
<<<<<<< HEAD
    ns.Hook("Hook Style.lua:1537", icon, "Show", function() Shown(true) end)
    ns.Hook("Hook Style.lua:1538", icon, "Hide", function() Shown(false) end)
    ns.Hook("Hook Style.lua:1539", icon, "SetShown", function(_, shown) Shown(shown and true or false) end)
=======
    ns.Hook("Hook Style.lua:1541", icon, "Show", function() Shown(true) end)
    ns.Hook("Hook Style.lua:1542", icon, "Hide", function() Shown(false) end)
    ns.Hook("Hook Style.lua:1543", icon, "SetShown", function(_, shown) Shown(shown and true or false) end)
>>>>>>> feature/interface-width
    shadow:Hide()
    icon.shadow = shadow
    TintStatusIcon(icon)
    statusIcons[icon] = true
    return icon
end

-- Change a status icon's texture (shadow follows), e.g. ready check; color = flat tint (optional).
function ns.SetStatusIcon(icon, name, color)
    icon.muiName = name
    if color then icon.muiColor = color end
    SetStatusTexture(icon, name, icon.muiPixels)
    if icon.shadow then SetStatusTexture(icon.shadow, name, icon.muiPixels) end
    TintStatusIcon(icon)
end

-- Setting iconStyle changed: swap every status icon to the other sheet, then role icons.
function ns.ApplyIconStyle()
    for icon in pairs(statusIcons) do
        if icon.muiName then ns.SetStatusIcon(icon, icon.muiName) end
    end
    if ns.RefreshRoleIcons then ns.RefreshRoleIcons() end
end

-- Row of status icons centered on anchor: visible icons close ranks,
-- whichever are currently active. Widths and gaps in whole pixels.
function ns.CreateStatusRow(anchor, size, spacing)
    local row = { icons = {} }
    local shown, lastMask = {}, -1
    -- Called on every Show/Hide/SetShown of an icon (health updates set them several times per tick):
    -- re-anchor only when the set of visible icons really changed
    function row.Layout()
        local mask, bit = 0, 1
        for _, icon in ipairs(row.icons) do
            if icon:IsShown() then mask = mask + bit end
            bit = bit * 2
        end
        if mask == lastMask then return end
        lastMask = mask
        wipe(shown)
        for _, icon in ipairs(row.icons) do
            if icon:IsShown() then shown[#shown + 1] = icon end
        end
        if #shown == 0 then return end
        local w, px = shown[1]:GetWidth(), shown[1].muiPx
        local gap = math.floor(spacing / px + 0.5) * px
        local total = #shown * w + (#shown - 1) * gap
        for i, icon in ipairs(shown) do
            ns.PlaceStatusIcon(icon, "CENTER", anchor, "CENTER", -total / 2 + w / 2 + (i - 1) * (w + gap), 0)
        end
    end
    function row.Add(icon)
        row.icons[#row.icons + 1] = icon
        lastMask = -1
        icon.muiAnchor = { "CENTER", anchor, "CENTER", 0, 0 }
        icon:SetPoint("CENTER", anchor, "CENTER")
<<<<<<< HEAD
        ns.Hook("Hook Style.lua:1602", icon, "Show", row.Layout)
        ns.Hook("Hook Style.lua:1603", icon, "Hide", row.Layout)
        ns.Hook("Hook Style.lua:1604", icon, "SetShown", row.Layout)
=======
        ns.Hook("Hook Style.lua:1606", icon, "Show", row.Layout)
        ns.Hook("Hook Style.lua:1607", icon, "Hide", row.Layout)
        ns.Hook("Hook Style.lua:1608", icon, "SetShown", row.Layout)
>>>>>>> feature/interface-width
        icon:Hide()
        return icon
    end
    return row
end

-- Health.PostUpdate: skull when dead, ghost in ghost form (no oUF element for this).
-- Show nothing for secret values.
function ns.UpdateDeathIcons(health, unit)
    local frame = health.__owner
    local dead, ghost = UnitIsDead(unit), UnitIsGhost(unit)
    dead = ns.Readable(dead) and dead or false
    ghost = ns.Readable(ghost) and ghost or false
    frame.DeadIcon:SetShown(dead and not ghost)
    frame.GhostIcon:SetShown(ghost)
end

local SUMMON_ICONS = { "Summon", "SummonAccepted", "SummonDeclined" } -- Enum.SummonStatus 1-3
-- SummonIndicator.PostUpdate: oUF sets Blizzard's texture on every update; switch back to
-- our icon for the status (pending / accepted / declined).
function ns.UpdateSummonIcon(icon, status)
    if not status or status == Enum.SummonStatus.None then return end
    -- flat: one icon, the colour shows the status; 3D: one rendered icon per status
    ns.SetStatusIcon(icon, SUMMON_ICONS[status] or "Summon", STYLE.summonColors[status] or STYLE.summonColors[1])
end

-- Castbar, visible only while casting; overlays the health bar (which provides the border).
-- Spell icon outside next to it, iconGap apart. Own casts gold; on the target turquoise =
-- interruptible, gray = not. Interruptibility is a secret in combat, so oUF fades in the
-- gray layer (.Shield) via SetAlphaFromBoolean.
-- Empowered casts (Evoker): stage boundaries as thin light lines instead of Blizzard art.
-- oUF sets the position (top/bottom of the bar), we only provide the line.
local function CreatePip(castbar)
    local pip = CreateFrame("Frame", nil, castbar)
    pip:SetWidth(2 * ns.PixelSize())
    pip:SetFrameLevel(castbar:GetFrameLevel() + 2)
    local line = pip:CreateTexture(nil, "OVERLAY")
    line:SetAllPoints()
    line:SetColorTexture(1, 1, 1, 0.85)
    return pip
end
ns.CreateCastbarPip = CreatePip

function ns.CreateCastbar(parent, height, mirrored, showInterruptible, iconGap)
    local near, far = mirrored and "RIGHT" or "LEFT", mirrored and "LEFT" or "RIGHT"
    local dir = mirrored and -1 or 1

    local castbar = ns.CreateBar(parent, height)
    castbar.smoothing = Enum.StatusBarInterpolation.Immediate -- driven by Blizzard's timer, already smooth
    castbar.PostUpdateColor = nil
    castbar:SetReverseFill(mirrored)
    castbar.baseColor = showInterruptible and STYLE.castInterruptibleColor or STYLE.castColor
    castbar:SetStatusBarColor(unpack(castbar.baseColor))
    castbar.panelBackground = true -- background in panel color
    local r, g, b = unpack(STYLE.panelColor)
    castbar.bg:SetVertexColor(r, g, b, 1)

    -- shaded fill like health and power (the colour stays flat, set per cast type)
    castbar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    castbar.muiShaded = true
    local fill = castbar:GetStatusBarTexture()
    if showInterruptible then
        local shield = castbar:CreateTexture(nil, "ARTWORK", nil, 1)
        shield:SetTexture(WHITE)
        shield:SetVertexColor(unpack(STYLE.castLockedColor))
        shield:SetAllPoints(fill)
        castbar.Shield = shield
    end

    local spark = castbar:CreateTexture(nil, "OVERLAY", nil, 2)
    spark:SetTexture(WHITE)
    spark:SetVertexColor(1, 1, 1, 0.8)
    spark:SetWidth(2 * ns.PixelSize())
    spark:SetPoint("TOP", fill, "TOP" .. far)
    spark:SetPoint("BOTTOM", fill, "BOTTOM" .. far)
    castbar.Spark = spark

    -- Texts on the same baseline as health and power in the health bar (bottom, 4 units)
    local time = ns.CreateText(castbar, STYLE.fontSize + 1, far, "OUTLINE")
    time:SetPoint("BOTTOM" .. far, castbar, "BOTTOM" .. far, -5 * dir, 4)
    castbar.Time = time

    local text = ns.CreateText(castbar, STYLE.fontSize + 1, near, "OUTLINE")
    text:SetPoint("BOTTOM" .. near, castbar, "BOTTOM" .. near, 5 * dir, 4)
    text:SetPoint("BOTTOM" .. far, time, "BOTTOM" .. near, -4 * dir, 0)
    castbar.Text = text

    -- Icon outside next to the bar, as tall as the bar, in the same deep shell as the frames
    local iconFrame = CreateFrame("Frame", nil, castbar)
    iconFrame:SetSize(height, height)
    iconFrame:SetPoint(far, castbar, near, -(iconGap or 0) * dir, 0)
    if ns.AddDeepShell then ns.AddDeepShell(iconFrame, ns.Snap(2)) else ns.AddBorder(iconFrame) end
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    castbar.Icon = icon

    castbar.CreatePip = CreatePip
    castbar.timeToHold = 0.5 -- briefly keep interrupted casts visible
    return castbar
end

-- Heal prediction and absorb shield for unit frames (player, target, focus, bosses ...):
--   - incoming heals green right after the fill (only as far as health is missing)
--   - absorb light blue from the bar end over health - visible even at full health
--     (oUF otherwise clamps absorbs to missing health, so none would show at full health).
--     Light blue instead of white so it stands out on priest white.
-- oUF passes all values to Blizzard's bars (secret-safe).
local HEAL_PREDICTION_COLOR = { 0.3, 0.9, 0.4, 0.45 }
local ABSORB_COLOR = { 0.35, 0.75, 1, 0.6 }
-- absorbOnly: absorbs only, no heal prediction (group frames for DPS/tank)
-- split: healer - own incoming heals strong, others' fainter behind, plus heal absorb
local HEAL_OWN_COLOR, HEAL_OTHER_COLOR, HEAL_ABSORB_COLOR = { 0.35, 0.95, 0.45, 0.85 }, { 0.35, 0.8, 0.45, 0.4 }, { 0.55, 0.05, 0.08, 0.8 }
function ns.AddHealPrediction(health, mirrored, absorbOnly, split)
    local fill = health:GetStatusBarTexture()
    if split then
        local own = CreateFrame("StatusBar", nil, health)
        own:SetPoint("TOP")
        own:SetPoint("BOTTOM")
        own:SetPoint("LEFT", fill, "RIGHT")
        own:SetWidth(health:GetWidth())
        own:SetStatusBarTexture(STYLE.barTexture)
        own:SetStatusBarColor(unpack(HEAL_OWN_COLOR))
        own:SetFrameLevel(health:GetFrameLevel() + 1)
        local other = CreateFrame("StatusBar", nil, health)
        other:SetPoint("TOP")
        other:SetPoint("BOTTOM")
        other:SetPoint("LEFT", own:GetStatusBarTexture(), "RIGHT")
        other:SetWidth(health:GetWidth())
        other:SetStatusBarTexture(STYLE.barTexture)
        other:SetStatusBarColor(unpack(HEAL_OTHER_COLOR))
        other:SetFrameLevel(health:GetFrameLevel() + 1)
        health.HealingPlayer, health.HealingOther = own, other
        health.incomingHealOverflow = 1
        -- Heal absorb: dark red from the end of health inward
        local healAbsorb = CreateFrame("StatusBar", nil, health)
        healAbsorb:SetPoint("TOP")
        healAbsorb:SetPoint("BOTTOM")
        healAbsorb:SetPoint("RIGHT", fill, "RIGHT")
        healAbsorb:SetWidth(health:GetWidth())
        healAbsorb:SetReverseFill(true)
        healAbsorb:SetStatusBarTexture(WHITE)
        healAbsorb:SetStatusBarColor(unpack(HEAL_ABSORB_COLOR))
        healAbsorb:SetFrameLevel(health:GetFrameLevel() + 2)
        health.HealAbsorb = healAbsorb
    end
    if absorbOnly or split then
        local absorb = CreateFrame("StatusBar", nil, health)
        absorb:SetAllPoints(health)
        absorb:SetReverseFill(not mirrored)
        absorb:SetStatusBarTexture(WHITE)
        absorb:SetStatusBarColor(unpack(ABSORB_COLOR))
        absorb:SetFrameLevel(health:GetFrameLevel() + 2)
        health.DamageAbsorb = absorb
        health.damageAbsorbClampMode = Enum.UnitDamageAbsorbClampMode.MaximumHealth
        return
    end
    local healing = CreateFrame("StatusBar", nil, health)
    healing:SetPoint("TOP")
    healing:SetPoint("BOTTOM")
    if mirrored then
        healing:SetPoint("RIGHT", fill, "LEFT")
    else
        healing:SetPoint("LEFT", fill, "RIGHT")
    end
    healing:SetWidth(health:GetWidth()) -- oUF adjusts the width when the bar changes
    healing:SetReverseFill(mirrored or false)
    healing:SetStatusBarTexture(STYLE.barTexture)
    healing:SetStatusBarColor(unpack(HEAL_PREDICTION_COLOR))
    healing:SetFrameLevel(health:GetFrameLevel() + 1)
    health.HealingAll = healing
    health.incomingHealOverflow = 1 -- never past the bar edge

    local absorb = CreateFrame("StatusBar", nil, health)
    absorb:SetAllPoints(health)
    absorb:SetReverseFill(not mirrored)
    absorb:SetStatusBarTexture(WHITE)
    absorb:SetStatusBarColor(unpack(ABSORB_COLOR))
    absorb:SetFrameLevel(health:GetFrameLevel() + 2)
    health.DamageAbsorb = absorb
    health.damageAbsorbClampMode = Enum.UnitDamageAbsorbClampMode.MaximumHealth
end

-- Global cooldown (player): thin line at the bottom edge, fills inside-out during the GCD.
-- Blizzard does the math (Duration object) - we never touch secret values.
local GCD_SPELL = 61304
local gcdBars = {}

-- Is the GCD still running? Always ask Blizzard anew - a cached Duration object doesn't
-- report zero after expiring (the line would stay full). May be secret.
local function GCDOver()
    local duration = C_Spell.GetSpellCooldownDuration(GCD_SPELL)
    if not duration then return true end
    return duration:IsZero(), duration
end

local function UpdateGCD(bar)
    if ns.db.castbar == "simple" then return bar:Hide() end -- "simple" castbar: no GCD line
    local over, duration = GCDOver()
    if not duration or (not issecretvalue(over) and over) then return bar:Hide() end
    bar:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate, Enum.StatusBarTimerDirection.ElapsedTime)
    bar:SetAlphaFromBoolean(over, 0, 1)
    bar:Show()
end

function ns.CreateGCDBar(parent, mirrored)
    local px = ns.PixelSize()
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    bar:SetHeight(2 * px)
    bar:SetStatusBarTexture(WHITE)
    bar:SetStatusBarColor(1, 1, 1, 0.75)
    bar:SetReverseFill(mirrored or false)
    -- GCD end has no event - poll briefly while visible, then hide
    local elapsedSince = 0
<<<<<<< HEAD
    ns.SetOnUpdate(bar, "OnUpdate Style.lua:1827", function(self, elapsed)
=======
    ns.SetOnUpdate(bar, "OnUpdate Style.lua:1829", function(self, elapsed)
>>>>>>> feature/interface-width
        elapsedSince = elapsedSince + elapsed
        if elapsedSince < 0.05 then return end
        elapsedSince = 0
        local over = GCDOver()
        if not issecretvalue(over) and over then return self:Hide() end
        self:SetAlphaFromBoolean(over, 0, 1) -- secret: Blizzard decides
    end)
    bar:Hide()
    gcdBars[bar] = true
    return bar
end
<<<<<<< HEAD
ns:On("SPELL_UPDATE_COOLDOWN", "Style.lua:1843", function()
=======
ns:On("SPELL_UPDATE_COOLDOWN", "Style.lua:1845", function()
>>>>>>> feature/interface-width
    for bar in pairs(gcdBars) do UpdateGCD(bar) end
end)

-- Tick marks on channeled spells (player): shows when the next damage/heal tick lands,
-- so you don't cancel early. Count per spell ID (haste shortens intervals evenly).
-- Forever: every rank has its own ID; counts = duration / aura period from the game's spell data
-- (SpellMisc + SpellDuration + SpellEffect, build 1.60.1). Arcane Missiles differs per rank.
local CHANNEL_TICKS = {}
local function AddTicks(count, ...)
    for i = 1, select("#", ...) do CHANNEL_TICKS[select(i, ...)] = count end
end
if ns.IS_FOREVER then
    AddTicks(3, 5143)                                                   -- Arcane Missiles (rank 1)
    AddTicks(4, 5144)                                                   -- Arcane Missiles (rank 2)
    AddTicks(5, 5145, 8416, 8417, 10211, 10212, 25345)                  -- Arcane Missiles (rank 3+)
    AddTicks(8, 10, 6141, 8427, 10185, 10186, 10187)                    -- Blizzard
    AddTicks(5, 689, 699, 709, 7651, 11699, 11700)                      -- Drain Life
    AddTicks(5, 5138, 6226, 11703, 11704)                               -- Drain Mana
    AddTicks(5, 1120, 8288, 8289, 11675)                                -- Drain Soul
    AddTicks(10, 755, 3698, 3699, 3700, 11693, 11694, 11695)            -- Health Funnel
    AddTicks(15, 1949, 11683, 11684)                                    -- Hellfire
    AddTicks(10, 16914, 17401, 17402)                                   -- Hurricane
    AddTicks(5, 136, 3111, 3661, 3662, 13542, 13543, 13544)             -- Mend Pet
    AddTicks(3, 15407, 17311, 17312, 17313, 17314, 18807)               -- Mind Flay
    AddTicks(6, 413259)                                                 -- Mind Sear
    AddTicks(4, 5740, 6219, 11677, 11678)                               -- Rain of Fire
    AddTicks(3, 401417, 412510)                                         -- Regeneration, Mass Regeneration
    AddTicks(6, 10797, 19296, 19299, 19302, 19303, 19304, 19305)        -- Starshards
    AddTicks(5, 740, 8918, 9862, 9863)                                  -- Tranquility
    AddTicks(6, 1510, 14294, 14295)                                     -- Volley
    AddTicks(6, 1316697)                                                -- Wrack
else
    AddTicks(6, 15407) AddTicks(4, 391403) AddTicks(3, 47540) AddTicks(4, 64843) AddTicks(5, 234153)
    AddTicks(5, 198590) AddTicks(5, 755) AddTicks(5, 5143) AddTicks(5, 205021) AddTicks(4, 12051)
    AddTicks(7, 257044) AddTicks(5, 113656) AddTicks(4, 117952) AddTicks(4, 101546) AddTicks(8, 115175)
    AddTicks(4, 740) AddTicks(4, 356995) AddTicks(10, 198013)
end

-- Draws count - 1 evenly spaced marks (count < 2 hides them). Each mark is a dark and a light
-- pixel side by side, so it reads on the filled part and on the empty background alike.
function ns.SetChannelTicks(castbar, count)
    local ticks = castbar.channelTicks
    if not ticks then return end
    for _, tick in ipairs(ticks) do tick:Hide() end
    if not count or count < 2 then return end
    local px = ns.PixelSize()
    local width = castbar:GetWidth()
    local side = castbar:GetReverseFill() and "RIGHT" or "LEFT"
    local dir = side == "LEFT" and 1 or -1
    for i = 1, count - 1 do
        local tick = ticks[i]
        if not tick then
            tick = CreateFrame("Frame", nil, castbar)
            tick:SetWidth(2 * px)
            tick:SetFrameLevel(castbar:GetFrameLevel() + 1)
            local dark = tick:CreateTexture(nil, "OVERLAY", nil, 1)
            dark:SetColorTexture(0, 0, 0, 0.8)
            dark:SetPoint("TOPLEFT")
            dark:SetPoint("BOTTOMLEFT")
            dark:SetWidth(px)
            local light = tick:CreateTexture(nil, "OVERLAY", nil, 1)
            light:SetColorTexture(1, 1, 1, 0.45)
            light:SetPoint("TOPRIGHT")
            light:SetPoint("BOTTOMRIGHT")
            light:SetWidth(px)
            ticks[i] = tick
        end
        local x = dir * ns.Snap(width * i / count)
        tick:ClearAllPoints()
        tick:SetPoint("TOP", castbar, "TOP" .. side, x, 0)
        tick:SetPoint("BOTTOM", castbar, "BOTTOM" .. side, x, 0)
        tick:Show()
    end
end

function ns.UpdateChannelTicks(castbar, unit, spellID)
    if not castbar.channelTicks then return end
    ns.SetChannelTicks(castbar, nil)
    if ns.db.castbar == "simple" or issecretvalue(spellID) or not spellID then return end
    local channel = UnitChannelInfo(unit)
    if issecretvalue(channel) or not channel then return end
    ns.SetChannelTicks(castbar, CHANNEL_TICKS[spellID])
end

-- Execute line: white mark in the health bar at the threshold where your class may use its
-- execute ability. Fixed position - health itself (often secret) is never read.
-- Highest known value wins; no matching ability, no line.
local EXECUTE_SPELLS = {
    { 281001, 35 }, { 206315, 35 }, -- Massacre (Fury, Arms)
    { 343294, 35 },                 -- Soul Reaper (Death Knight)
    { 269644, 30 },                 -- Searing Touch (Fire)
    { 5308, 20 }, { 163201, 20 }, { 280735, 20 }, -- Execute
    { 53351, 20 }, { 320976, 20 },  -- Kill Shot
    { 24275, 20 },                  -- Hammer of Wrath
    { 32379, 20 },                  -- Shadow Word: Death
}
local executePercent
local executeLines = {}

local function PlaceExecuteLine(line)
    local bar = line.bar
    local show = executePercent and ns.db.executeLine ~= false
    if show and line.unit then -- unit frame: enemies only
        local attackable = UnitCanAttack("player", line.unit)
        show = not issecretvalue(attackable) and attackable or false
    end
    if not show then return line:Hide() end
    local side = bar:GetReverseFill() and "RIGHT" or "LEFT"
    local offset = (side == "LEFT" and 1 or -1) * bar:GetWidth() * executePercent / 100
    line:ClearAllPoints()
    line:SetPoint("TOP", bar, "TOP" .. side, offset, 0)
    line:SetPoint("BOTTOM", bar, "BOTTOM" .. side, offset, 0)
    line:Show()
end

function ns.UpdateExecuteLines()
    executePercent = nil
    for _, entry in ipairs(EXECUTE_SPELLS) do
        if (not executePercent or entry[2] > executePercent) and C_SpellBook.IsSpellKnownOrInSpellBook(entry[1]) then
            executePercent = entry[2]
        end
    end
    for line in pairs(executeLines) do PlaceExecuteLine(line) end
end

-- unit: only show if this unit is attackable (target frame); plates don't need it
function ns.AddExecuteLine(bar, unit)
    local line = bar:CreateTexture(nil, "OVERLAY", nil, 3)
    line:SetColorTexture(1, 1, 1, 0.8)
    line:SetWidth(2 * ns.PixelSize())
    line.bar, line.unit = bar, unit
    executeLines[line] = true
<<<<<<< HEAD
    ns.HookScript(bar, "OnSizeChanged", "OnSizeChanged Style.lua:1980", function() PlaceExecuteLine(line) end)
=======
    ns.HookScript(bar, "OnSizeChanged", "OnSizeChanged Style.lua:1982", function() PlaceExecuteLine(line) end)
>>>>>>> feature/interface-width
    PlaceExecuteLine(line)
    return line
end

<<<<<<< HEAD
ns:On("PLAYER_LOGIN", "Style.lua:1989", ns.UpdateExecuteLines)
ns:On("SPELLS_CHANGED", "Style.lua:1990", ns.UpdateExecuteLines)
ns:On("PLAYER_TARGET_CHANGED", "Style.lua:1991", function()
=======
ns:On("PLAYER_LOGIN", "Style.lua:1993", ns.UpdateExecuteLines)
ns:On("SPELLS_CHANGED", "Style.lua:1994", ns.UpdateExecuteLines)
ns:On("PLAYER_TARGET_CHANGED", "Style.lua:1995", function()
>>>>>>> feature/interface-width
    for line in pairs(executeLines) do if line.unit then PlaceExecuteLine(line) end end
end)

-- Screen size or UI scale changed (other monitor, scale slider): mUI computes positions and
-- 1px borders at load, so offer a reload, like ElvUI does.
StaticPopupDialogs["MEREDANUI_RELOAD_SCALE"] = {
    text = ns.L["Screen size or UI scale changed. Reload the interface so mUI can rearrange everything?"],
    button1 = ns.L["Reload UI"],
    button2 = LATER or "Later",
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

-- Placements that depend on screen size (centered, at edges): each module registers its placer
-- here; it runs immediately and again on every size/scale change (after combat if in
-- lockdown - action bars are protected).
local placers = {}
function ns.OnLayout(fn)
    placers[#placers + 1] = fn
    fn()
end
function ns.Relayout()
    if InCombatLockdown() then return ns.AfterCombat(ns.Relayout) end
    ns.UpdateScreen()
    for _, fn in ipairs(placers) do
        local ok, err = pcall(fn)
        if not ok then geterrorhandler()(err) end
    end
    if ns.FirePluginEvent then ns.FirePluginEvent("LayoutChanged", ns.db and ns.db.layout) end
end
<<<<<<< HEAD
ns.Hook("Hook Style.lua:2030", ns, "Relayout", function() ns.SnapStatusIcons() end)
=======
ns.Hook("Hook Style.lua:2032", ns, "Relayout", function() ns.SnapStatusIcons() end)
>>>>>>> feature/interface-width

local layoutSize, layoutPixel -- size and pixel size at the last layout pass
local function SizeKey() return ("%.0f:%.0f"):format(UIParent:GetWidth(), UIParent:GetHeight()) end
local function PixelKey() return ("%.4f"):format(ns.PixelSize()) end
<<<<<<< HEAD
ns:On("PLAYER_LOGIN", "Style.lua:2039", function()
=======
ns:On("PLAYER_LOGIN", "Style.lua:2041", function()
>>>>>>> feature/interface-width
    layoutSize, layoutPixel = SizeKey(), PixelKey()
end)
-- Size changed: re-layout immediately. Scale changed: also offer a reload - 1px borders are
-- snapped to whole pixels at build time and would blur otherwise.
local checkPending = false
local function CheckLayoutSize()
    if not layoutSize or checkPending then return end
    checkPending = true
<<<<<<< HEAD
    ns.After("Timer Style.lua:2052", 0.5, function()
=======
    ns.After("Timer Style.lua:2054", 0.5, function()
>>>>>>> feature/interface-width
        checkPending = false
        local size, pixel = SizeKey(), PixelKey()
        if size ~= layoutSize or pixel ~= layoutPixel then
            layoutSize = size
            ns.Relayout()
        end
        if pixel ~= layoutPixel then
            layoutPixel = pixel
            StaticPopup_Show("MEREDANUI_RELOAD_SCALE")
        end
    end)
end
-- UI size (like ElvUI): mUI sets the scale itself (UIParent), so Blizzard's slider has no
-- effect. The layout is built for "medium" (65%); "small" goes below Blizzard's minimum
-- (more room), "large" is the maximum where nothing overlaps on 16:9.
-- Account-wide (depends on the monitor, not the profile): MeredanUIDB.uiSize.
ns.UI_SIZES = { small = 0.58, medium = 0.65, large = 0.71 }
function ns.UIScaleValue()
    return ns.UI_SIZES[ns.root and ns.root.uiSize or "medium"] or ns.UI_SIZES.medium
end
local function ApplyUIScale()
    if InCombatLockdown() then return ns.AfterCombat(ApplyUIScale) end
    local scale = ns.UIScaleValue()
    if math.abs(UIParent:GetScale() - scale) > 0.001 then UIParent:SetScale(scale) end
    ns.UpdateScreen()
end
ns.ApplyUIScale = ApplyUIScale
<<<<<<< HEAD
ns:On("ADDON_LOADED", "Style.lua:2084", function(_, name) if name == ADDON_NAME then ApplyUIScale() end end)
-- Blizzard resets the scale on its own changes (slider, window size) -> reapply ours
ns:On("UI_SCALE_CHANGED", "Style.lua:2086", ApplyUIScale)
ns:On("DISPLAY_SIZE_CHANGED", "Style.lua:2087", ApplyUIScale)
ns:On("UI_SCALE_CHANGED", "Style.lua:2088", CheckLayoutSize)
ns:On("DISPLAY_SIZE_CHANGED", "Style.lua:2089", CheckLayoutSize)
=======
ns:On("ADDON_LOADED", "Style.lua:2091", function(_, name) if name == ADDON_NAME then ApplyUIScale() end end)
-- Blizzard resets the scale on its own changes (slider, window size) -> reapply ours
ns:On("UI_SCALE_CHANGED", "Style.lua:2093", ApplyUIScale)
ns:On("DISPLAY_SIZE_CHANGED", "Style.lua:2094", ApplyUIScale)
ns:On("UI_SCALE_CHANGED", "Style.lua:2095", CheckLayoutSize)
ns:On("DISPLAY_SIZE_CHANGED", "Style.lua:2096", CheckLayoutSize)
>>>>>>> feature/interface-width

-- Block Blizzard's Edit Mode (mUI has fixed layouts). Blizzard's own mechanism, as in pet
-- battles: a frame in the block list makes CanEnterEditMode() false (no Esc menu button,
-- /editmode does nothing). If a taint error in Blizzard's options (IsUserOAuthed) shows up
-- with this block, remove it here.
<<<<<<< HEAD
ns:On("PLAYER_LOGIN", "Style.lua:2104", function()
=======
ns:On("PLAYER_LOGIN", "Style.lua:2106", function()
>>>>>>> feature/interface-width
    if EditModeManagerFrame and EditModeManagerFrame.BlockEnteringEditMode then
        EditModeManagerFrame:BlockEnteringEditMode(CreateFrame("Frame", "MeredanUIEditModeBlocker"))
    end
end)
<<<<<<< HEAD
ns:On("PLAYER_ENTERING_WORLD", "Style.lua:2113", function() ns.After("Timer Style.lua:2113", 2, CheckLayoutSize) end)
=======
ns:On("PLAYER_ENTERING_WORLD", "Style.lua:2115", function() ns.After("Timer Style.lua:2115", 2, CheckLayoutSize) end)
>>>>>>> feature/interface-width


-- Item comparison like Blizzard: Shift (or "always compare") shows the equipped item alongside.
-- Call after filling the tooltip; with owner.UpdateTooltip = OnEnter function, Shift also works
-- when pressed while already hovering (GameTooltip calls it continuously).
function ns.ShowItemCompare(tooltip)
    tooltip = tooltip or GameTooltip
    if IsModifiedClick("COMPAREITEMS") or C_CVar.GetCVarBool("alwaysCompareItems") then
        if GameTooltip_ShowCompareItem then GameTooltip_ShowCompareItem(tooltip) end
    elseif GameTooltip_HideShoppingTooltips then
        GameTooltip_HideShoppingTooltips(tooltip)
    end
end
