-- Controls for the settings window in mUI style: flat, dark, 1 px border, Surf Green accent.
-- Each page stacks its elements top to bottom (page:Add...).
-- Elements with a value have :Refresh(), which shows the current value from get().
local _, ns = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local UI = {}
ns.UI = UI

-- Brand accent color: Surf Green
UI.ACCENT = { 0.557, 0.796, 0.706 } -- #8ecbb4
UI.ACCENT_HEX = "|cff8ecbb4"

-- Optional class accent: Blizzard class colours brought to Surf Green's lightness and chroma
-- (OKLCH), hue kept. Priest gets a warm grey since white has no hue.
local CLASS_ACCENTS = {
    WARRIOR = "dbb48b", PALADIN = "e1a9c0", HUNTER = "afc594", ROGUE = "c2bf8a", PRIEST = "ccc8c0",
    SHAMAN = "9ebee9", MAGE = "87c7db", WARLOCK = "b3b7e9", DRUID = "e2af93",
}
-- Called once the profile is loaded, before windows are built; changes in place so every
-- reference to UI.ACCENT sees it. Switching back needs a reload.
-- classAccent: false = mUI green, true = muted class colour, "blizzard" = Blizzard's class colour
function UI.ApplyClassAccent()
    if not (ns.db and ns.db.classAccent) then return end
    local _, class = UnitClass("player")
    local hex = class and CLASS_ACCENTS[class]
    if ns.db.classAccent == "blizzard" then
        local c = class and RAID_CLASS_COLORS[class]
        hex = c and ("%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
    end
    if not hex then return end
    for i = 1, 3 do UI.ACCENT[i] = tonumber(hex:sub(i * 2 - 1, i * 2), 16) / 255 end
    UI.ACCENT_HEX = "|cff" .. hex
end
UI.TEXT = { 0.91, 0.9, 0.87 }
UI.MUTED = { 0.6, 0.59, 0.56 }
UI.FIELD = { 0.09, 0.075, 0.05, 1 } -- buttons, inputs: dark warm brown (rune look)
UI.HOVER = { 0.16, 0.13, 0.085, 1 }

UI.TAG = { 0.85, 0.64, 0.25 }  -- "Reload" badge (gold)

local ROW_GAP = 12

-- Set by the window: tracks changes that need a reload (bar at the bottom)
UI.MarkReload = function(_) end
-- Set by the settings preview: a row's value changed
UI.SettingChanged = function() end

-- Background with 1 px border and fixed color (independent of the theme).
-- noBorder: windows in the rune look draw ns.RuneFrame instead of the outline
function UI.Box(frame, color, noBorder)
    -- a plain field (no colour, with border) is a sunk groove (building block B11)
    if not color and not noBorder then return UI.Groove(frame) end
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    -- own windows pass the panel colour: they follow the window rule (Core/Style.lua ns.WindowAlpha)
    if color and color == ns.STYLE.panelColor then color = ns.WindowColor() end
    bg:SetColorTexture(unpack(color or UI.FIELD))
    if not noBorder then ns.AddBorder(frame) end
    return bg
end

-- Settings checkboxes (design): on = the box fills with the accent colour instead of a tick
function UI.CheckFill(frame)
    local fill = frame:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    -- white texture tinted by the vertex colour: callers that recolour it (disabled = muted) with
    -- SetVertexColor get exactly that colour
    fill:SetColorTexture(1, 1, 1, 1)
    fill:SetVertexColor(unpack(UI.ACCENT))
    return fill
end

local function Line(frame, layer, sub)
    local t = frame:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(WHITE)
    t:SetSnapToPixelGrid(false)
    t:SetTexelSnappingBias(0)
    return t
end

-- Groove (B11): dark field sunk into the surface - black top/left edge, lit bottom edge in the
-- frame material, a soft shadow under the top edge. Returns the fill (callers recolour it on hover).
function UI.Groove(frame)
    local px = ns.PixelSize()
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(UI.FIELD))
    local shade = Line(frame, "BACKGROUND", 1)
    shade:SetPoint("TOPLEFT")
    shade:SetPoint("TOPRIGHT")
    shade:SetHeight(ns.Snap(4))
    shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.7))
    local m = ns.Material()
    local top, left, bottom, right = Line(frame, "BORDER"), Line(frame, "BORDER"), Line(frame, "BORDER"), Line(frame, "BORDER")
    top:SetPoint("TOPLEFT") top:SetPoint("TOPRIGHT") top:SetHeight(px)
    left:SetPoint("TOPLEFT") left:SetPoint("BOTTOMLEFT") left:SetWidth(px)
    bottom:SetPoint("BOTTOMLEFT") bottom:SetPoint("BOTTOMRIGHT") bottom:SetHeight(px)
    right:SetPoint("TOPRIGHT") right:SetPoint("BOTTOMRIGHT") right:SetWidth(px)
    top:SetVertexColor(0, 0, 0, 1)
    left:SetVertexColor(0, 0, 0, 1)
    bottom:SetVertexColor(m.item[1], m.item[2], m.item[3], 0.85)
    right:SetGradient("VERTICAL", CreateColor(m.item[1], m.item[2], m.item[3], 0.85), CreateColor(0, 0, 0, 1))
    frame.muiGrooveEdges = { top, bottom, left, right }
    return bg
end

-- Bevel (B9): raised button - black outline, edge lit from above in the frame material, a warm
-- fill shading top to bottom. button.muiBevel(state) with "normal", "hover" or "down".
local BEVEL_FILL = {
    normal = { { 0.235, 0.188, 0.133 }, { 0.149, 0.114, 0.078 } },
    hover = { { 0.329, 0.263, 0.184 }, { 0.2, 0.153, 0.106 } },
    down = { { 0.094, 0.071, 0.047 }, { 0.165, 0.125, 0.086 } },
}
function UI.Bevel(button)
    local px = ns.PixelSize()
    local m = ns.Material()
    local fill = button:CreateTexture(nil, "BACKGROUND")
    fill:SetTexture(WHITE)
    fill:SetPoint("TOPLEFT", 2 * px, -2 * px)
    fill:SetPoint("BOTTOMRIGHT", -2 * px, 2 * px)
    -- outline (black) and lit edge inside it
    for _, e in ipairs(ns.AddBorder(button, true, 1)) do e:SetVertexColor(0, 0, 0, 1) end
    local top, bottom, left, right = Line(button, "BORDER", 1), Line(button, "BORDER", 1), Line(button, "BORDER", 1), Line(button, "BORDER", 1)
    top:SetPoint("TOPLEFT", px, -px) top:SetPoint("TOPRIGHT", -px, -px) top:SetHeight(px)
    bottom:SetPoint("BOTTOMLEFT", px, px) bottom:SetPoint("BOTTOMRIGHT", -px, px) bottom:SetHeight(px)
    left:SetPoint("TOPLEFT", px, -px) left:SetPoint("BOTTOMLEFT", px, px) left:SetWidth(px)
    right:SetPoint("TOPRIGHT", -px, -px) right:SetPoint("BOTTOMRIGHT", -px, px) right:SetWidth(px)
    top:SetVertexColor(unpack(m.lit))
    bottom:SetVertexColor(unpack(m.dark))
    for _, e in ipairs({ left, right }) do e:SetGradient("VERTICAL", CreateColor(unpack(m.dark)), CreateColor(unpack(m.lit))) end
    local shine = Line(button, "BACKGROUND", 1)
    shine:SetPoint("TOPLEFT", 2 * px, -2 * px)
    shine:SetPoint("TOPRIGHT", -2 * px, -2 * px)
    shine:SetHeight(px)
    shine:SetVertexColor(1, 0.9, 0.7, 0.18)
    local function State(state)
        local c = BEVEL_FILL[state] or BEVEL_FILL.normal
        fill:SetGradient("VERTICAL", CreateColor(c[2][1], c[2][2], c[2][3], 1), CreateColor(c[1][1], c[1][2], c[1][3], 1))
        shine:SetShown(state ~= "down")
    end
    State("normal")
    button.muiBevel = State
    ns.HookScript(button, "OnMouseDown", "OnMouseDown Widgets.lua:145", function() State("down") end)
    ns.HookScript(button, "OnMouseUp", "OnMouseUp Widgets.lua:146", function(self) State(self:IsMouseOver() and "hover" or "normal") end)
    return fill
end

-- Tab (B10): a small box with a material edge on top and the sides, open at the bottom. The
-- active tab is lighter, carries a gem and bright text; inactive ones stay muted.
-- opts.count adds a muted counter after the label (tab.count). tab:SetActive(on), tab:Fit().
local TAB_FILL = {
    on = { { 0.227, 0.18, 0.125 }, { 0.11, 0.086, 0.063 } },
    off = { { 0.133, 0.102, 0.071 }, { 0.082, 0.067, 0.047 } },
}
function UI.Tab(parent, label, onClick, opts)
    local px = ns.PixelSize()
    local m = ns.Material()
    local tab = CreateFrame("Button", nil, parent)
    tab:SetHeight(28)
    local fill = tab:CreateTexture(nil, "BACKGROUND")
    fill:SetTexture(WHITE)
    fill:SetPoint("TOPLEFT", px, -px)
    fill:SetPoint("BOTTOMRIGHT", -px, 0)
    local top = Line(tab, "BORDER")
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(px)
    top:SetVertexColor(unpack(m.item))
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local e = Line(tab, "BORDER")
        e:SetPoint("TOP" .. side)
        e:SetPoint("BOTTOM" .. side)
        e:SetWidth(px)
        e:SetGradient("VERTICAL", CreateColor(unpack(m.dark)), CreateColor(unpack(m.item)))
    end
    tab.line = UI.Diamond(tab, 5)
    tab.line:SetPoint("LEFT", 12, 0)
    tab.text = UI.Text(tab, 13, "LEFT")
    tab.text:SetText(label or "")
    if opts and opts.count then
        tab.count = UI.Text(tab, 12, "LEFT", UI.MUTED)
        tab.count:SetPoint("LEFT", tab.text, "RIGHT", 6, 0)
    end
    function tab:Fit()
        local width = self.text:GetUnboundedStringWidth() + 28
        if self.active then width = width + 16 end
        if self.count then width = width + 6 + self.count:GetUnboundedStringWidth() end
        if self.extra then width = width + self.extra end -- room for a badge after the label (BETA)
        self:SetWidth(math.floor(width + 0.5))
    end
    function tab:SetActive(on)
        self.active = on and true or false
        local c = TAB_FILL[self.active and "on" or "off"]
        fill:SetGradient("VERTICAL", CreateColor(c[2][1], c[2][2], c[2][3], 1), CreateColor(c[1][1], c[1][2], c[1][3], 1))
        self.line:SetShown(self.active)
        self.text:ClearAllPoints()
        self.text:SetPoint("LEFT", self.active and 28 or 14, 0)
        self.text:SetTextColor(unpack(self.active and { 0.953, 0.902, 0.769 } or { 0.522, 0.478, 0.4 }))
        self:Fit()
    end
    ns.SetScript(tab, "OnEnter", "OnEnter Widgets.lua:203", function(self) if not self.active then self.text:SetTextColor(unpack(UI.TEXT)) end end)
    ns.SetScript(tab, "OnLeave", "OnLeave Widgets.lua:204", function(self) self:SetActive(self.active) end)
    ns.SetScript(tab, "OnClick", "OnClick Widgets.lua:205", onClick)
    tab:SetActive(false)
    return tab
end

-- Line under a tab row (B10), from the first tab to the parent's right edge minus inset
function UI.TabBaseline(parent, firstTab, inset)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(ns.Material().dark[1], ns.Material().dark[2], ns.Material().dark[3], 1)
    line:SetHeight(ns.PixelSize())
    line:SetPoint("BOTTOMLEFT", firstTab, "BOTTOMLEFT", 0, 0)
    line:SetPoint("RIGHT", parent, "RIGHT", -(inset or 0), 0)
    return line
end

-- Inset: a content area set into the window (model stage, detail pane) - fill, a black outline
-- around it and a muted material line just inside. Returns the fill.
function UI.Inset(frame, color)
    local fill = frame:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(unpack(color or { 0.06, 0.05, 0.04, 1 }))
    for _, e in ipairs(ns.AddBorder(frame)) do e:SetVertexColor(0, 0, 0, 1) end
    local m = ns.Material()
    for _, e in ipairs(ns.AddBorder(frame, true)) do e:SetVertexColor(m.item[1], m.item[2], m.item[3], 0.6) end
    return fill
end

-- Card: a list entry (merchant item, mail, trade slot) as a low plate - black outline, a muted
-- material edge lit from above and a warm dark fill. Quieter than a button (B9).
function UI.Card(frame)
    local px = ns.PixelSize()
    local m = ns.Material()
    local fill = frame:CreateTexture(nil, "BACKGROUND")
    fill:SetTexture(WHITE)
    fill:SetPoint("TOPLEFT", px, -px)
    fill:SetPoint("BOTTOMRIGHT", -px, px)
    fill:SetGradient("VERTICAL", CreateColor(0.075, 0.062, 0.047, 1), CreateColor(0.122, 0.1, 0.075, 1))
    for _, e in ipairs(ns.AddBorder(frame, true, 1)) do e:SetVertexColor(0, 0, 0, 1) end
    local top = Line(frame, "BORDER", 1)
    top:SetPoint("TOPLEFT", px, -px)
    top:SetPoint("TOPRIGHT", -px, -px)
    top:SetHeight(px)
    top:SetVertexColor(m.lit[1], m.lit[2], m.lit[3], 0.45)
    local bottom = Line(frame, "BORDER", 1)
    bottom:SetPoint("BOTTOMLEFT", px, px)
    bottom:SetPoint("BOTTOMRIGHT", -px, px)
    bottom:SetHeight(px)
    bottom:SetVertexColor(m.dark[1], m.dark[2], m.dark[3], 0.8)
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local e = Line(frame, "BORDER", 1)
        e:SetPoint("TOP" .. side, frame, "TOP" .. side, side == "LEFT" and px or -px, -px)
        e:SetPoint("BOTTOM" .. side, frame, "BOTTOM" .. side, side == "LEFT" and px or -px, px)
        e:SetWidth(px)
        e:SetGradient("VERTICAL", CreateColor(m.dark[1], m.dark[2], m.dark[3], 0.8), CreateColor(m.lit[1], m.lit[2], m.lit[3], 0.45))
    end
    return fill
end

-- Light tint over a card for hover and selection: the card keeps its warm fill (painting the fill
-- itself replaced it with flat grey). UI.CardTintState(tint, selected, hover) sets it.
function UI.CardTint(frame)
    local px = ns.PixelSize()
    local tint = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    tint:SetPoint("TOPLEFT", px, -px)
    tint:SetPoint("BOTTOMRIGHT", -px, px)
    tint:SetColorTexture(1, 1, 1, 1)
    tint:SetAlpha(0)
    return tint
end
function UI.CardTintState(tint, selected, hover)
    tint:SetAlpha(selected and 0.08 or hover and 0.04 or 0)
end

-- Checkbox: dark fill with a light border so it is visible on dark backgrounds
UI.CHECK_EDGE = { 0.5, 0.4, 0.24, 1 } -- bronze
function UI.CheckBg(frame)
    -- B12: a sunk groove inside a frame-material edge (like a tiny item frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.04, 0.03, 1)
    local shade = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    shade:SetTexture(WHITE)
    shade:SetPoint("TOPLEFT")
    shade:SetPoint("TOPRIGHT")
    shade:SetHeight(ns.Snap(4))
    shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.8))
    -- Border drawn inside: otherwise a checkbox at the far left of a clipped list lost its left edge
    for _, edge in ipairs(ns.AddBorder(frame, true)) do
        edge:SetVertexColor(unpack(ns.Material().item))
        -- In scrolling lists the box often sits on a half pixel; pixel snapping would round the 1 px edge
        -- away (top or bottom missing). Without snapping it stays visible.
        edge:SetSnapToPixelGrid(false)
        edge:SetTexelSnappingBias(0)
    end
    return bg
end

-- Grey texts and everything below 12 get the thinner cut (mUI Medium): half-bold is too heavy
-- there. Headings, names, values and white texts stay half-bold. The weight follows the colour:
-- a text turned grey later (missing reagent, disabled button) gets thin too, and back.
local function IsGrey(r, g, b)
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return false end
    return math.max(r, g, b) < 0.75 and math.max(r, g, b) - math.min(r, g, b) < 0.12
end

function UI.Text(parent, size, justify, color)
    local small = (size or 12) < 12
    local text = ns.CreateText(parent, size or 12, justify, nil, small and "light" or nil)
    if not small then
        ns.Hook("Hook Widgets.lua:314", text, "SetTextColor", function(self, r, g, b)
            ns.SetFontRole(self, IsGrey(r, g, b) and "light" or nil)
        end)
    end
    text:SetTextColor(unpack(color or UI.TEXT))
    return text
end

-- Rune look: section headings in Cinzel and bronze-gold, window titles in Cinzel (UI.Title)
UI.HEADING = { 0.79, 0.67, 0.45 }
UI.TITLE = { 0.94, 0.91, 0.84 }
function UI.Heading(parent, size, justify)
    local text = ns.CreateText(parent, size or 12, justify, nil, "display")
    text:SetTextColor(unpack(UI.HEADING))
    return text
end

function UI.Title(parent, size, justify)
    local text = ns.CreateText(parent, size or 16, justify, nil, "display")
    text:SetTextColor(unpack(UI.TITLE))
    return text
end

-- Divider (rune look): bronze lines fading in towards an accent diamond in the middle.
-- Returns a frame (height 10) for the caller to anchor left and right.
function UI.Divider(parent)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(10)
    local r, g, b = unpack(ns.BRONZE)
    local px = ns.PixelSize()
    local function Half(fromLeft)
        local tex = holder:CreateTexture(nil, "ARTWORK")
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetHeight(px)
        local faded, full = CreateColor(r, g, b, 0), CreateColor(r, g, b, 0.8)
        if fromLeft then
            tex:SetPoint("LEFT")
            tex:SetPoint("RIGHT", holder, "CENTER", -10, 0)
            tex:SetGradient("HORIZONTAL", faded, full)
        else
            tex:SetPoint("LEFT", holder, "CENTER", 10, 0)
            tex:SetPoint("RIGHT")
            tex:SetGradient("HORIZONTAL", full, faded)
        end
    end
    Half(true)
    Half(false)
    UI.Diamond(holder, 7):SetPoint("CENTER")
    return holder
end

-- Small accent diamond, the rune look's mark (a rotated square)
-- Accent mark: a small cut gem in its bezel (B4). Returns the gem texture (tintable); the bezel
-- follows its position and visibility. size = the old diamond size, the gem is drawn larger.
function UI.Diamond(parent, size, color, layer)
    local px = ns.PixelSize()
    local pixels = math.floor((size or 6) * 1.9 / px + 0.5)
    if pixels % 2 == 0 then pixels = pixels + 1 end -- odd: sits centred on a 1 px line
    local bezel = parent:CreateTexture(nil, layer or "OVERLAY", nil, 1)
    bezel:SetTexture(ns.MEDIA .. "GemBezel")
    ns.StyleOrnament(bezel)
    local tex = parent:CreateTexture(nil, layer or "OVERLAY", nil, 2)
    tex:SetTexture(ns.MEDIA .. "Gem")
    tex:SetVertexColor(unpack(color or UI.ACCENT))
    tex:SetSize(pixels * px, pixels * px)
    bezel:SetAllPoints(tex)
    ns.Hook("Hook Widgets.lua:380", tex, "Show", function() bezel:Show() end)
    ns.Hook("Hook Widgets.lua:381", tex, "Hide", function() bezel:Hide() end)
    ns.Hook("Hook Widgets.lua:382", tex, "SetShown", function(_, shown) bezel:SetShown(shown) end)
    ns.Hook("Hook Widgets.lua:383", tex, "SetAlpha", function(_, a) bezel:SetAlpha(a) end)
    tex.muiBezel = bezel
    return tex
end

-- Icon from Media/Icons (authored white), tinted.
function UI.Icon(parent, name, size, color, flat)
    local icon = parent:CreateTexture(nil, "OVERLAY")
    icon:SetSize(size, size)
    ns.SetIcon(icon, name, flat)
    icon:SetVertexColor(unpack(color or UI.TEXT))
    return icon
end

-- Icon-only button (e.g. close); brightens on hover.
function UI.IconButton(parent, name, onClick, size)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size or 24, size or 24)
    -- no box: the icon stands on its own and turns accent on hover
    local icon = UI.Icon(button, name, (size or 24) - 4)
    icon:SetPoint("CENTER")
    button.icon = icon
    ns.SetScript(button, "OnEnter", "OnEnter Widgets.lua:405", function() icon:SetVertexColor(unpack(UI.ACCENT)) end)
    ns.SetScript(button, "OnLeave", "OnLeave Widgets.lua:406", function() icon:SetVertexColor(unpack(UI.TEXT)) end)
    ns.SetScript(button, "OnClick", "OnClick Widgets.lua:407", onClick)
    return button
end

-- Arrow button for paging ("left"/"right"), greyed out when disabled.
function UI.ArrowButton(parent, direction, onClick, size)
    local button = UI.IconButton(parent, "ChevronDown", onClick, size)
    button.icon:SetRotation(direction == "left" and -math.pi / 2 or math.pi / 2)
    ns.Hook("Hook Widgets.lua:415", button, "SetEnabled", function(self, on)
        self.icon:SetAlpha(on and 1 or 0.3)
    end)
    return button
end

-- Own icon (Media/Icons) as inline texture, tinted - instead of special characters like a check
-- mark that our font lacks (tools/check_glyphs.py checks this).
-- yOffset: positive = higher. Next to text, icons otherwise sit too low: for 11-13 px icons and
-- the normal mUI font use 1-2 (13 px clock in the tracker: 1; 0 too low, 2 too high).
function UI.IconMarkup(name, size, color, yOffset)
    local c = color or UI.TEXT
    return ("|T%s:%d:%d:0:%d:64:64:0:64:0:64:%d:%d:%d|t"):format(ns.IconPath(name), size or 12, size or 12,
        yOffset or 0, c[1] * 255, c[2] * 255, c[3] * 255)
end

function UI.ArrowMarkup(size)
    -- 1 px lower: the atlas sits above the text's middle otherwise
    return CreateAtlasMarkup("common-icon-forwardarrow", size or 10, size or 10, 0, -1, 150, 150, 150)
end

-- Help tooltip (the "i" in settings): plain 12 px body text instead of Blizzard's bold, larger
-- title line (SetText uses the header font). The first line gets its header font back on hide,
-- otherwise item titles would be small.
function UI.ShowHelp(owner, text)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 0.91, 0.9, 0.87, 1, true)
    GameTooltipTextLeft1:SetFont(ns.FontFor("text"), ns.FontPx(12), "")
    -- more line spacing: wrapped explanations read more easily
    if not UI.helpSpacing then UI.helpSpacing = GameTooltipTextLeft1:GetSpacing() or 0 end
    GameTooltipTextLeft1:SetSpacing(4)
    GameTooltip:Show()
end
function UI.HideHelp()
    GameTooltip:Hide()
    GameTooltipTextLeft1:SetFontObject(GameTooltipHeaderText)
    GameTooltipTextLeft1:SetSpacing(UI.helpSpacing or 0)
end

-- Plain text button; brightens on hover.
-- BETA: Blizzard's NEW label (glowing, pulsing) with another word, for features still in testing.
-- The label frame is as wide as its glow (20 on each side of the word): anchor it with UI.BetaGap
-- after a text so the word itself sits 6 px behind it.
function UI.BetaBadge(parent, scale)
    local b = CreateFrame("Frame", nil, parent, "NewFeatureLabelTemplate")
    b.Label:SetTextToFit(ns.L["BETA"])
    b.BGLabel:SetTextToFit(ns.L["BETA"])
    b:MarkDirty()
    b:SetScale(scale or 1)
    b:Show()
    return b
end
function UI.BetaGap(scale) return 6 / (scale or 1) - 20 end

-- NEW: Blizzard's own label on settings added in a version (opts.new / page entry new = "0.9.15").
-- It shows until the player has opened the page once, and at the latest until the next big step
-- (0.9.x -> 0.10): ns.root.seenNew[pageKey] = the page's new version once seen, so a later
-- version's settings on the same page show NEW again (old saves hold true = seen 0.9.15).
function UI.NewBadge(parent, scale)
    local b = CreateFrame("Frame", nil, parent, "NewFeatureLabelTemplate")
    b:SetScale(scale or 1)
    b:Show()
    return b
end
local function Newer(a, b) -- a > b, "0.9.16" style
    local x, y = {}, {}
    for n in tostring(a):gmatch("%d+") do x[#x + 1] = tonumber(n) end
    for n in tostring(b):gmatch("%d+") do y[#y + 1] = tonumber(n) end
    for i = 1, math.max(#x, #y) do
        if (x[i] or 0) ~= (y[i] or 0) then return (x[i] or 0) > (y[i] or 0) end
    end
    return false
end
local function MajorMinor(version)
    local major, minor = tostring(version or ""):match("(%d+)%.(%d+)")
    return tonumber(major), tonumber(minor)
end
function ns.NewBadgeShows(version, pageKey)
    if not version then return false end
    local seen = pageKey and ns.root and ns.root.seenNew and ns.root.seenNew[pageKey]
    if seen == true then seen = "0.9.15" end
    if seen and not Newer(version, seen) then return false end
    local major, minor = MajorMinor(version)
    local curMajor, curMinor = MajorMinor(ns.VERSION)
    if not (major and curMajor) then return true end -- dev build: always show
    return curMajor < major or (curMajor == major and curMinor <= minor)
end
function ns.MarkNewSeen(pageKey, version)
    if not (pageKey and ns.root) then return end
    ns.root.seenNew = ns.root.seenNew or {}
    ns.root.seenNew[pageKey] = version or true
end

function UI.Button(parent, label, onClick, width)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width or 160, 26)
    UI.Bevel(button)
    local text = UI.Text(button, 12, "CENTER")
    text:SetPoint("CENTER")
    text:SetText(label)
    button.Text = text
    -- longer translations (French, Spanish ...): the button grows instead of the label running past it
    local need = math.ceil((text:GetStringWidth() or 0) + 12) -- only when the text would touch the edges
    if label and label ~= "" and need > button:GetWidth() then button:SetWidth(need) end
    ns.SetScript(button, "OnEnter", "OnEnter Widgets.lua:517", function(self) self.muiBevel("hover") text:SetTextColor(1, 0.95, 0.84) end)
    ns.SetScript(button, "OnLeave", "OnLeave Widgets.lua:518", function(self) self.muiBevel("normal") text:SetTextColor(unpack(UI.TEXT)) end)
    ns.SetScript(button, "OnClick", "OnClick Widgets.lua:519", onClick)
    return button
end

-- Flat edit box; focus shows a Surf Green border.
function UI.EditBox(parent, height)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetHeight(height or 24)
    box:SetAutoFocus(false)
    box:SetTextInsets(8, 8, 0, 0)
    box:SetFont(ns.STYLE.font, ns.FontPx(12), "")
    box:SetTextColor(unpack(UI.TEXT))
    UI.Box(box)
    local focus = ns.AddBorder(box, true)
    for _, edge in ipairs(focus) do
        edge:SetVertexColor(unpack(UI.ACCENT))
        edge:Hide()
    end
    ns.HookScript(box, "OnEditFocusGained", "OnEditFocusGained Widgets.lua:537", function() for _, edge in ipairs(focus) do edge:Show() end end)
    ns.HookScript(box, "OnEditFocusLost", "OnEditFocusLost Widgets.lua:538", function() for _, edge in ipairs(focus) do edge:Hide() end end)
    ns.SetScript(box, "OnEscapePressed", "OnEscapePressed Widgets.lua:539", box.ClearFocus)
    return box
end

-- Small X inside the right end of an edit box, shown while it holds text; a click empties the box
-- (onClear runs afterwards, e.g. to refresh a list)
function UI.AddClearButton(box, onClear)
    local left, _, top, bottom = box:GetTextInsets()
    box:SetTextInsets(left, 26, top, bottom)
    local clear = UI.IconButton(box, "Close", function()
        box:SetText("")
        if onClear then onClear(box) end
    end, 16)
    clear:SetPoint("RIGHT", -6, 0)
    clear:Hide()
    ns.HookScript(box, "OnTextChanged", "OnTextChanged Widgets.lua:554", function(self) clear:SetShown(self:GetText() ~= "") end)
    return clear
end

-- mUI-style scrollbar for all lists (also for accessibility): arrows top/bottom, thin track
-- with a Surf Green thumb. Drag the thumb, click the track to page, hover widens and brightens
-- the thumb; hit areas are 14 px wide.
-- opts: GetRange() (max offset), GetOffset() (0 = top), SetOffset(v), GetRatio() (visible
-- fraction 0-1), step (arrow step), page (page step)
function UI.Scrollbar(parent, opts)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetWidth(14)
    local function Arrow(rotation)
        local button = CreateFrame("Button", nil, bar)
        button:SetSize(14, 16)
        button.icon = UI.Icon(button, "ChevronDown", 14, UI.MUTED)
        button.icon:SetPoint("CENTER")
        button.icon:SetRotation(rotation)
        ns.SetScript(button, "OnEnter", "OnEnter Widgets.lua:572", function(self) self.icon:SetVertexColor(unpack(UI.ACCENT)) end)
        ns.SetScript(button, "OnLeave", "OnLeave Widgets.lua:573", function(self) self.icon:SetVertexColor(unpack(UI.MUTED)) end)
        return button
    end
    local up, down = Arrow(math.pi), Arrow(0)
    up:SetPoint("TOP")
    down:SetPoint("BOTTOM")
    local track = CreateFrame("Button", nil, bar)
    track:SetPoint("TOP", up, "BOTTOM", 0, -2)
    track:SetPoint("BOTTOM", down, "TOP", 0, 2)
    track:SetWidth(14)
    -- B13: narrow groove with a frame-material grip
    local groove = CreateFrame("Frame", nil, track)
    groove:SetPoint("TOP")
    groove:SetPoint("BOTTOM")
    groove:SetWidth(ns.Snap(6))
    UI.Groove(groove)
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(14)
    local grip = thumb:CreateTexture(nil, "ARTWORK")
    grip:SetTexture(WHITE)
    grip:SetPoint("TOP")
    grip:SetPoint("BOTTOM")
    grip:SetWidth(ns.Snap(6))
    local gm = ns.Material()
    grip:SetGradient("HORIZONTAL", CreateColor(unpack(gm.dark)), CreateColor(unpack(gm.lit)))
    local hovered, dragging = false, nil
    local function Highlight()
        local on = hovered or dragging ~= nil
        grip:SetAlpha(on and 1 or 0.8)
    end
    for _, region in ipairs({ thumb, track }) do
        ns.HookScript(region, "OnEnter", "OnEnter Widgets.lua:604", function() hovered = true Highlight() end)
        ns.HookScript(region, "OnLeave", "OnLeave Widgets.lua:605", function() hovered = false Highlight() end)
    end

    local function Range() return math.max(opts.GetRange() or 0, 0) end
    local function Set(value)
        opts.SetOffset(math.min(math.max(value, 0), Range()))
        bar:Update()
    end
    function bar:Update()
        local range = Range()
        self:SetShown(range > 0)
        if range <= 0 then return end
        local height = track:GetHeight()
        local size = math.max(height * math.min(math.max(opts.GetRatio() or 0.5, 0), 1), 20)
        local offset = math.min(math.max(opts.GetOffset() or 0, 0), range)
        thumb:SetHeight(size)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", 0, -(height - size) * offset / range)
    end

    local function CursorY() return select(2, GetCursorPosition()) / track:GetEffectiveScale() end
    ns.SetScript(thumb, "OnMouseDown", "OnMouseDown Widgets.lua:626", function(self, button)
        if button ~= "LeftButton" then return end
        dragging = { y = CursorY(), offset = opts.GetOffset() or 0 }
        Highlight()
        ns.SetOnUpdate(self, "OnUpdate Widgets.lua:630", function()
            local free = track:GetHeight() - thumb:GetHeight()
            if free <= 0 then return end
            Set(dragging.offset + (dragging.y - CursorY()) / free * Range())
        end)
    end)
    ns.SetScript(thumb, "OnMouseUp", "OnMouseUp Widgets.lua:636", function(self)
        dragging = nil
        ns.SetOnUpdate(self, "OnUpdate Widgets.lua:638", nil)
        Highlight()
    end)
    ns.SetScript(track, "OnClick", "OnClick Widgets.lua:641", function()
        local page = opts.page or 120
        local thumbMid = (thumb:GetTop() + thumb:GetBottom()) / 2
        Set((opts.GetOffset() or 0) + (CursorY() < thumbMid and page or -page))
    end)
    ns.SetScript(up, "OnClick", "OnClick Widgets.lua:646", function() Set((opts.GetOffset() or 0) - (opts.step or 40)) end)
    ns.SetScript(down, "OnClick", "OnClick Widgets.lua:647", function() Set((opts.GetOffset() or 0) + (opts.step or 40)) end)
    ns.SetScript(bar, "OnSizeChanged", "OnSizeChanged Widgets.lua:648", function(self) self:Update() end)
    return bar
end

-- Area with mouse wheel scrolling and mUI scrollbar on the right (only shown when the content
-- doesn't fit). area.child holds the content; call area:SetContentHeight(h) after filling.
function UI.ScrollArea(parent)
    local area = CreateFrame("ScrollFrame", nil, parent)
    local child = CreateFrame("Frame", nil, area)
    child:SetSize(1, 1)
    area:SetScrollChild(child)
    area.child = child

    local function Range() return math.max(child:GetHeight() - area:GetHeight(), 0) end
    local scrollbar = UI.Scrollbar(area, {
        GetRange = Range,
        GetOffset = function() return area:GetVerticalScroll() end,
        SetOffset = function(value) area:SetVerticalScroll(value) end,
        GetRatio = function()
            local total = child:GetHeight()
            return total > 0 and area:GetHeight() / total or 1
        end,
        step = 40,
        page = 200,
    })
    scrollbar:SetPoint("TOPLEFT", area, "TOPRIGHT", 3, 0)
    scrollbar:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", 3, 0)
    area.scrollbar = scrollbar

    local function Update()
        area:SetVerticalScroll(math.min(area:GetVerticalScroll(), Range()))
        scrollbar:Update()
    end

    function area:SetContentHeight(height)
        child:SetHeight(math.max(height, 1))
        Update()
    end

    function area:ScrollToTop()
        self:SetVerticalScroll(0)
        Update()
    end

    -- jump to a position in the content (clamped to the scroll range)
    function area:ScrollTo(offset)
        self:SetVerticalScroll(math.min(math.max(offset, 0), Range()))
        Update()
    end

    area:EnableMouseWheel(true)
    ns.SetScript(area, "OnMouseWheel", "OnMouseWheel Widgets.lua:699", function(self, delta)
        UI.CloseList() -- otherwise the list would drift away from the field
        self:SetVerticalScroll(math.min(math.max(self:GetVerticalScroll() - delta * 40, 0), Range()))
        Update()
    end)
    ns.SetScript(area, "OnSizeChanged", "OnSizeChanged Widgets.lua:704", function(self, width)
        -- room for the 1px borders that sit outside right-aligned fields (else clipped by the scroll frame)
        child:SetWidth(width - 2)
        Update()
    end)
    return area
end

-- Page: elements are stacked vertically.
function UI.Page(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    page.y = 0
    page.items = {}
    page.twoColumns = true -- checkboxes in pairs (see AddCheckbox); page:Break() ends a pair early

    -- page.columns (set before building): sections flow into two columns like the design (header and
    -- its rows stay together, LayoutColumns places them after building). Rows then are one column wide.
    local COLUMN_GAP = 32
    local LABEL_SHARE = 0.42 -- in a column the control starts here (label left, wider field right)
    function page:ColumnWidth()
        local width = self:GetParent():GetWidth()
        width = width > 1 and width or 760
        return self.columns and math.floor((width - COLUMN_GAP) / 2) or width
    end
    -- where a row's control starts: middle of the row, or 42 % of the column in two-column pages
    function page:ControlLeft(control, row)
        if self.columns and not self.wideRows then -- page.wideRows: rows spanning both columns start in the middle
            control:SetPoint("LEFT", row, "LEFT", math.floor(self:ColumnWidth() * LABEL_SHARE), 0)
        else
            control:SetPoint("LEFT", row, "CENTER")
        end
    end
    -- a label that may wrap: the row grows by the extra lines (and everything below moves down)
    local function FitHeight(self, row, text, minHeight)
        local height = math.max(math.ceil(text:GetStringHeight()) + 4, minHeight)
        if height > row:GetHeight() then
            self.y = self.y + height - row:GetHeight()
            row:SetHeight(height)
        end
    end

    -- Reserve space for an element and return its frame.
    function page:Row(height)
        local row = CreateFrame("Frame", nil, self)
        row:SetPoint("TOPLEFT", 0, -self.y)
        row:SetPoint("TOPRIGHT", 0, -self.y)
        row:SetHeight(height)
        row.muiY = self.y -- original place, for LayoutColumns
        self.y = self.y + height + ROW_GAP
        self.items[#self.items + 1] = row
        self.openHalf = nil -- any new row ends a half-filled checkbox pair
        return row
    end

    -- Rows first..last (page.items indices) greyed out and not clickable, e.g. while another addon
    -- does the job; a mouse-catching layer on top explains why (reason = tooltip text)
    function page:LockRows(first, last, reason)
        for i = first, math.min(last or #self.items, #self.items) do
            local row = self.items[i]
            row:SetAlpha(0.35)
            local shield = CreateFrame("Frame", nil, row)
            shield:SetAllPoints()
            shield:SetFrameLevel(row:GetFrameLevel() + 60) -- above checkboxes, dropdowns and "i"
            shield:EnableMouse(true)
            if reason then
                ns.SetScript(shield, "OnEnter", "OnEnter Widgets.lua:770", function(self) UI.ShowHelp(self, reason) end)
                ns.SetScript(shield, "OnLeave", "OnLeave Widgets.lua:771", function() UI.HideHelp() end)
            end
        end
    end

    -- Extras after a label: "Reload" badge (gold) and an "i" with an explanation tooltip.
    -- opts = { reload = true, help = "..." }
    local function Decorate(row, after, opts, page)
        if not opts then return end
        local anchor = after
        if opts.reload then
            -- a small gold dot instead of a "RELOAD" tag on every row: the bar at the bottom says the rest
            local tag = UI.Text(row, 12, "LEFT", UI.TAG)
            tag:SetPoint("LEFT", anchor, "RIGHT", 5, 0)
            tag:SetText("•")
            anchor = tag
        end
        if opts.help then
            local info = CreateFrame("Frame", nil, row)
            info:SetSize(14, 14)
            info:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
            info:SetFrameLevel(row:GetFrameLevel() + 10) -- above checkbox button, slider and dropdown
            UI.Box(info)
            local i = UI.Text(info, 10, "CENTER", UI.MUTED)
            i:SetPoint("CENTER", 0, 0)
            i:SetText("i")
            info:EnableMouse(true)
            ns.SetScript(info, "OnEnter", "OnEnter Widgets.lua:798", function(self)
                i:SetTextColor(unpack(UI.ACCENT))
                UI.ShowHelp(self, opts.help)
            end)
            ns.SetScript(info, "OnLeave", "OnLeave Widgets.lua:802", function()
                i:SetTextColor(unpack(UI.MUTED))
                UI.HideHelp()
            end)
            anchor = info
        end
        if opts.new and ns.NewBadgeShows(opts.new, page and page.key) then
            local badge = UI.NewBadge(row, 0.8)
            badge:SetPoint("LEFT", anchor, "RIGHT", UI.BetaGap(0.8), 0)
            badge:SetFrameLevel(row:GetFrameLevel() + 10)
        end
    end

    -- Search and the view switch: every setting row lands in page.index (label, row). Rows above the
    -- current view are not built; Skip returns a hidden stand-in so callers can still anchor to or
    -- hook "the row".
    -- Views (Essentials / Comfort / Complete): page.viewRank 1-3, page.tierLabels label -> rank 2 or 3
    -- (Config/Options.lua TIERS); opts.tier = "comfort"/"complete" marks a row directly. A row whose
    -- rank is above the view is not built.
    local TIER_RANK = { essentials = 1, comfort = 2, complete = 3 }
    ns.TIER_RANK = TIER_RANK
    local function Rank(self, label, opts)
        if opts and opts.tier then return TIER_RANK[opts.tier] or 1 end
        if opts and opts.advanced then return 3 end
        return self.tierLabels and self.tierLabels[label] or 1
    end
    local function Advanced(self, label, opts) return Rank(self, label, opts) > (self.viewRank or 3) end
    function page:Visible(tier) return (TIER_RANK[tier] or 1) <= (self.viewRank or 3) end
    local function Index(self, label, row, advanced, opts)
        self.index = self.index or {}
        self.index[#self.index + 1] = { label = label, row = row, advanced = advanced, rank = Rank(self, label, opts) }
    end
    local function Skip(self, label, opts)
        Index(self, label, nil, true, opts)
        local stand = CreateFrame("Frame", nil, self)
        stand:Hide()
        stand.Refresh = function() end
        stand.dropdown = stand
        return stand
    end
    function page:SkipAdvanced(label, opts)
        if Advanced(self, label, opts) then return Skip(self, label, opts) end
    end
    function page:Indexed(label, row, opts) Index(self, label, row, Advanced(self, label, opts), opts) return row end

    -- every set(): a reload badge records the change for the bar at the bottom; the settings
    -- preview (Config/SettingsPreview.lua) redraws
    local function Wrap(set, label, opts)
        local reload = opts and opts.reload
        return function(value)
            set(value)
            if reload then UI.MarkReload(label) end
            UI.SettingChanged()
        end
    end

    -- One row per setting: name on the left half, control from the middle to the right
    local function RowLabel(row, label, opts, page)
        local name = UI.Text(row, 12, "LEFT")
        name:SetPoint("LEFT")
        name:SetText(label)
        if page and page.columns then
            -- the control starts in the middle of the column: a long name wraps instead of running into it
            local room = math.floor(page:ColumnWidth() * LABEL_SHARE) - 12 - ((opts and opts.reload) and 12 or 0) - ((opts and opts.help) and 20 or 0) - ((opts and opts.new) and 34 or 0)
            name:SetWordWrap(true)
            name:SetWidth(math.min(name:GetUnboundedStringWidth() + 2, room))
            FitHeight(page, row, name, row:GetHeight())
        else
            name:SetWordWrap(false)
            name:SetWidth(math.min(name:GetStringWidth() + 2, 300))
        end
        Decorate(row, name, opts, page)
        return name
    end

    -- Page title with one sentence below: what is it, where is it?
    function page:AddTitle(title, subtitle)
        local row = self:Row(subtitle and 40 or 22)
        row.muiTitle = true
        local text = UI.Text(row, 17, "LEFT")
        text:SetPoint("TOPLEFT")
        text:SetText(title)
        if subtitle then
            local sub = UI.Text(row, 11, "LEFT", UI.MUTED)
            sub:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -4)
            sub:SetPoint("RIGHT")
            sub:SetWordWrap(true)
            sub:SetText(subtitle)
            local height = 22 + 4 + math.max(sub:GetStringHeight(), 12)
            row:SetHeight(height)
            self.y = self.y - 40 + height
        end
        return row
    end

    function page:Refresh()
        for _, item in ipairs(self.items) do
            if item.Refresh then item:Refresh() end
        end
    end

    -- rune look: diamond, Cinzel heading, bronze line running to the right
    function page:AddHeader(text)
        local row = self:Row(22)
        row.muiHeader = true
        local label = UI.Heading(row, 12, "LEFT")
        label:SetPoint("BOTTOMLEFT", 14, 0)
        local diamond = UI.Diamond(row, 5)
        diamond:SetPoint("RIGHT", label, "LEFT", -4, 0) -- LEFT/RIGHT anchor: centred on the text
        label:SetText(text:upper())
        local line = row:CreateTexture(nil, "ARTWORK")
        local br, bg, bb = unpack(ns.BRONZE)
        line:SetColorTexture(br, bg, bb, 0.3)
        line:SetPoint("LEFT", label, "RIGHT", 8, 0)
        line:SetPoint("RIGHT", row, "RIGHT")
        line:SetHeight(ns.PixelSize())
        return row
    end

    function page:AddNote(text)
        local label = UI.Text(self, 11, "LEFT", UI.MUTED)
        label:SetWordWrap(true)
        label:SetWidth(self:ColumnWidth()) -- content area (or one column) width, fixed
        label:SetText(text)
        local row = self:Row(math.max(label:GetStringHeight(), 14))
        label:SetParent(row)
        label:SetPoint("TOPLEFT")
        label:SetPoint("TOPRIGHT")
        return row
    end

    function page:RawAddButton(label, onClick)
        local row = self:Row(24)
        row.button = UI.Button(row, label, onClick, 200)
        row.button:SetPoint("LEFT")
        return row
    end

    -- Text input with a button; Enter or click calls onSubmit(text). If onSubmit returns true,
    -- the field is cleared.
    function page:RawAddInput(label, buttonLabel, onSubmit, opts)
        local row = self:Row(24)
        RowLabel(row, label, opts, self)

        local box = UI.EditBox(row)
        self:ControlLeft(box, row)
        box:SetPoint("RIGHT", -128, 0)
        box:SetMaxLetters(32)

        local function Submit()
            if onSubmit(box:GetText()) then box:SetText("") end
            box:ClearFocus()
        end
        ns.SetScript(box, "OnEnterPressed", "OnEnterPressed Widgets.lua:953", Submit)
        UI.Button(row, buttonLabel, Submit, 120):SetPoint("RIGHT")
        return row
    end

    -- Text field with a stored value: Enter or leaving the field saves (set(text)).
    function page:RawAddTextField(label, get, set, maxLetters)
        local row = self:Row(24)
        RowLabel(row, label, nil, self)

        local box = UI.EditBox(row)
        self:ControlLeft(box, row)
        box:SetPoint("RIGHT")
        box:SetMaxLetters(maxLetters or 32)
        ns.SetScript(box, "OnEnterPressed", "OnEnterPressed Widgets.lua:967", box.ClearFocus)
        ns.HookScript(box, "OnEditFocusLost", "OnEditFocusLost Widgets.lua:968", function() set(strtrim(box:GetText() or "")) end)

        function row:Refresh() box:SetText(get() or "") end
        return row
    end

    -- Checkbox with text; click toggles.
    -- Many short checkboxes side by side (e.g. emotes): `columns` per row, equal-width columns.
    -- entries = { { label = ..., get = fn, set = fn, disabled = fn? }, ... }; disabled() greys an
    -- entry out and ignores clicks (e.g. a limit is reached)
    function page:AddCheckboxGrid(entries, columns, inColumn, tier)
        if tier and not self:Visible(tier) then return Skip(self, "", { tier = tier }) end
        columns = columns or 3
        local wide = self.columns and not inColumn and #entries > 8
        if self.columns and not wide and columns < 3 then columns = 1 end -- 3 short ones still fit a column
        for first = 1, #entries, columns do
            local row = self:Row(20)
            local refreshers = {}
            for col = 0, columns - 1 do
                local entry = entries[first + col]
                if entry then
                    local set = Wrap(entry.set, entry.label, entry.opts)
                    local button = CreateFrame("Button", nil, row)
                    button:SetHeight(20)
                    button:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
                    button:SetPoint("RIGHT", row, "LEFT", 0, 0)
                    -- Column: fraction of the row width (the row may have no width yet while building)
                    ns.HookScript(row, "OnSizeChanged", "OnSizeChanged Widgets.lua:995", function(_, width)
                        local w = width / columns
                        button:ClearAllPoints()
                        button:SetPoint("TOPLEFT", row, "TOPLEFT", col * w, 0)
                        button:SetSize(w - 8, 20)
                    end)
                    local box = CreateFrame("Frame", nil, button)
                    box:SetSize(16, 16)
                    box:SetPoint("LEFT")
                    UI.CheckBg(box) -- same box as AddCheckbox
                    local check = UI.CheckFill(box)
                    local text = UI.Text(button, 12, "LEFT")
                    text:SetPoint("LEFT", box, "RIGHT", 8, 0)
                    text:SetPoint("RIGHT", button, "RIGHT", 0, 0)
                    text:SetWordWrap(false)
                    text:SetText(entry.label)
                    if entry.new and ns.NewBadgeShows(entry.new, self.key) then -- right after the label
                        local badge = UI.NewBadge(button, 0.8)
                        badge:SetPoint("LEFT", text, "LEFT", text:GetUnboundedStringWidth() / 0.8 + UI.BetaGap(0.8), 0)
                        badge:SetFrameLevel(button:GetFrameLevel() + 10)
                    end
                    local function Refresh()
                        check:SetShown(entry.get() and true or false)
                        button:SetAlpha(entry.disabled and entry.disabled() and 0.35 or 1)
                    end
                    refreshers[#refreshers + 1] = Refresh
                    Index(self, entry.label, row, false) -- grids are found by the search too
                    ns.SetScript(button, "OnClick", "OnClick Widgets.lua:1022", function()
                        if entry.disabled and entry.disabled() then return end
                        set(not entry.get())
                        Refresh()
                    end)
                end
            end
            function row:Refresh() for _, refresh in ipairs(refreshers) do refresh() end end
            row.muiWide = wide
            if row:GetWidth() and row:GetWidth() > 0 then
                row:GetScript("OnSizeChanged")(row, row:GetWidth(), row:GetHeight())
            end
        end
    end

    -- The next checkbox starts a new row (e.g. before a range LockRows will grey out)
    function page:Break() self.openHalf = nil end

    -- page.twoColumns = true: consecutive checkboxes share a row (left/right half); headers and any
    -- other element start a new row
    function page:RawAddCheckbox(label, get, set, opts)
        set = Wrap(set, label, opts)
        local row, half = self.openHalf, "right"
        if not row then
            row = self:Row(20)
            half = self.twoColumns and "left" or nil
        end
        local button = CreateFrame("Button", nil, row)
        if half == "left" then
            button:SetPoint("TOPLEFT")
            button:SetPoint("BOTTOMRIGHT", row, "BOTTOM", -8, 0)
        elseif half == "right" then
            button:SetPoint("TOPLEFT", row, "TOP", 8, 0)
            button:SetPoint("BOTTOMRIGHT")
        else
            button:SetAllPoints()
        end
        local box = CreateFrame("Frame", nil, button)
        box:SetSize(16, 16)
        box:SetPoint("LEFT")
        UI.CheckBg(box)
        local check = UI.CheckFill(box)
        local text = UI.Text(button, 12, "LEFT")
        text:SetPoint("LEFT", box, "RIGHT", 8, 0)
        text:SetText(label)
        if self.columns then
            local room = self:ColumnWidth() - 26 - ((opts and opts.reload) and 12 or 0) - ((opts and opts.help) and 20 or 0) - ((opts and opts.new) and 34 or 0)
            text:SetWordWrap(true)
            text:SetWidth(math.min(text:GetUnboundedStringWidth() + 2, room))
            FitHeight(self, row, text, 20)
        else
            text:SetWidth(math.min(text:GetStringWidth() + 2, half and 300 or 440))
        end
        Decorate(button, text, opts, self)
        local function Refresh() check:SetShown(get() and true or false) end
        row.refreshers = row.refreshers or {}
        row.refreshers[#row.refreshers + 1] = Refresh
        function row:Refresh() for _, refresh in ipairs(self.refreshers) do refresh() end end
        ns.SetScript(button, "OnClick", "OnClick Widgets.lua:1080", function()
            set(not get())
            Refresh()
        end)
        self.openHalf = half == "left" and row or nil -- right half filled: the next one starts a new row
        return row
    end

    -- Slider: name on the left, bar from the middle, value on the right. Mouse wheel steps.
    -- format(value) optional for display (e.g. 0 -> "Auto"). The value can be clicked and typed;
    -- with default, a button next to it resets to the default value.
    function page:RawAddSlider(label, minValue, maxValue, step, get, set, format, default, opts)
        set = Wrap(set, label, opts)
        local row = self:Row(20)
        RowLabel(row, label, opts, self)

        local reset
        if default ~= nil then
            reset = UI.IconButton(row, "Reset", nil, 20)
            reset:SetPoint("RIGHT")
        end

        local value = UI.EditBox(row, 20)
        value:SetWidth(56)
        value:SetJustifyH("RIGHT")
        value:SetTextInsets(6, 6, 0, 0)
        value:SetTextColor(unpack(UI.ACCENT))
        value:SetPoint("RIGHT", reset or row, reset and "LEFT" or "RIGHT", reset and -6 or 0, 0)

        local slider = CreateFrame("Slider", nil, row)
        slider:SetOrientation("HORIZONTAL")
        slider:SetHeight(16)
        self:ControlLeft(slider, row)
        slider:SetPoint("RIGHT", value, "LEFT", -10, 0)
        slider:SetMinMaxValues(minValue, maxValue)
        slider:SetValueStep(step)
        slider:SetObeyStepOnDrag(true)
        -- no mouse wheel: scrolling the settings page over a slider turned it instead of the page
        -- (bar 8 went from 8 to 2 buttons "by itself", #121). The wheel now always scrolls the page.
        slider:EnableMouseWheel(false)
        slider:SetHitRectInsets(0, 0, -4, -4)

        -- Bar as textures below the thumb (a separate frame would sit on top)
        -- B12: groove track, filled part in the frame material, a gem as the thumb
        local trackFrame = CreateFrame("Frame", nil, slider)
        trackFrame:SetPoint("LEFT")
        trackFrame:SetPoint("RIGHT")
        trackFrame:SetHeight(ns.Snap(6))
        trackFrame:SetFrameLevel(math.max(slider:GetFrameLevel() - 1, 0))
        UI.Groove(trackFrame)
        local track = trackFrame

        slider:SetThumbTexture(ns.MEDIA .. "GemBezel")
        local thumb = slider:GetThumbTexture()
        thumb:SetDrawLayer("OVERLAY", 1)
        local tpx = ns.PixelSize()
        local tsize = (math.floor(17 / tpx) % 2 == 0 and math.floor(17 / tpx) + 1 or math.floor(17 / tpx)) * tpx
        thumb:SetSize(tsize, tsize)
        ns.StyleOrnament(thumb)
        local gem = slider:CreateTexture(nil, "OVERLAY", nil, 2)
        gem:SetTexture(ns.MEDIA .. "Gem")
        gem:SetVertexColor(unpack(UI.ACCENT))
        gem:SetAllPoints(thumb)

        local fill = slider:CreateTexture(nil, "ARTWORK") -- filled part up to the thumb
        fill:SetTexture(WHITE)
        fill:SetPoint("LEFT", track, "LEFT", tpx, 0)
        fill:SetPoint("RIGHT", thumb, "CENTER")
        fill:SetHeight(ns.Snap(4))
        local fm = ns.Material()
        fill:SetGradient("VERTICAL", CreateColor(unpack(fm.dark)), CreateColor(unpack(fm.lit)))

        local updating = false
        local function Round(v)
            return math.floor(v / step + 0.5) * step
        end
        local function Show(v)
            value:SetText(format and format(v) or tostring(v))
            if reset then reset:SetAlpha(v == default and 0.35 or 1) end
        end
        local function Apply(v)
            v = math.min(math.max(Round(v), minValue), maxValue)
            slider:SetValue(v)
            Show(v) -- OnValueChanged doesn't fire if the value doesn't change
        end
        ns.SetScript(slider, "OnValueChanged", "OnValueChanged Widgets.lua:1165", function(_, v)
            v = Round(v)
            Show(v)
            if not updating then set(v) end
        end)

        ns.SetScript(value, "OnEnterPressed", "OnEnterPressed Widgets.lua:1171", function()
            local v = tonumber((value:GetText():gsub(",", ".")))
            Apply(v or slider:GetValue())
            value:ClearFocus()
        end)
        ns.HookScript(value, "OnEditFocusGained", "OnEditFocusGained Widgets.lua:1176", function() value:HighlightText() end)
        ns.HookScript(value, "OnEditFocusLost", "OnEditFocusLost Widgets.lua:1177", function() Show(Round(slider:GetValue())) end)

        if reset then
            ns.SetScript(reset, "OnClick", "OnClick Widgets.lua:1180", function() Apply(default) end)
        end

        function row:Refresh()
            updating = true
            slider:SetValue(get())
            Show(get())
            updating = false
        end
        return row
    end

    -- Dropdown: button with the current entry, click opens a list.
    -- items() returns { { value = ..., label = ..., font = path?, texture = path? }, ... }.
    function page:RawAddDropdown(label, items, get, set, opts)
        set = Wrap(set, label, opts)
        local row = self:Row(24)
        RowLabel(row, label, opts, self)

        -- opts.default: a reset arrow at the end, dimmed while the value is the default
        local reset
        if opts and opts.default ~= nil then
            reset = UI.IconButton(row, "Reset", nil, 20)
            reset:SetPoint("RIGHT")
        end
        local button = CreateFrame("Button", nil, row)
        self:ControlLeft(button, row)
        button:SetPoint("RIGHT", reset and -26 or 0, 0)
        button:SetHeight(24)
        local bg = UI.Box(button)
        local current = UI.Text(button, 12, "LEFT")
        current:SetPoint("LEFT", 8, 0)
        current:SetPoint("RIGHT", -24, 0)
        local arrow = UI.Icon(button, "ChevronDown", 16, UI.ACCENT)
        arrow:SetPoint("RIGHT", -6, 0)
        ns.SetScript(button, "OnEnter", "OnEnter Widgets.lua:1209", function() bg:SetColorTexture(unpack(UI.HOVER)) end)
        ns.SetScript(button, "OnLeave", "OnLeave Widgets.lua:1210", function() bg:SetColorTexture(unpack(UI.FIELD)) end)

        function row:Refresh()
            local value = get()
            current:SetText(value)
            for _, item in ipairs(items()) do
                if item.value == value then current:SetText(item.label) end
            end
            if reset then reset:SetAlpha(value == opts.default and 0.35 or 1) end
        end
        if reset then
            ns.SetScript(reset, "OnClick", "OnClick Widgets.lua:DropdownReset", function()
                set(opts.default)
                row:Refresh()
            end)
        end
        ns.SetScript(button, "OnClick", "OnClick Widgets.lua:1186", function()
            UI.OpenList(button, items(), get(), function(value)
                set(value)
                row:Refresh()
            end)
        end)
        row.dropdown = button -- e.g. to make room for an icon button beside it
        return row
    end

    -- A label with a few checkboxes side by side where a dropdown would sit (loot rolls: "Where"
    -- Dungeons / Raids / Outdoors). entries = { { label, get, set }, ... }
    function page:RawAddChecksRow(label, entries, opts)
        local row = self:Row(24)
        RowLabel(row, label, opts, self)
        local area = CreateFrame("Frame", nil, row)
        self:ControlLeft(area, row)
        area:SetPoint("RIGHT")
        area:SetHeight(24)
        local refreshers, previous = {}, nil
        for _, entry in ipairs(entries) do
            local set = Wrap(entry.set, entry.label, opts)
            local button = CreateFrame("Button", nil, area)
            button:SetHeight(20)
            if previous then button:SetPoint("LEFT", previous, "RIGHT", 12, 0) else button:SetPoint("LEFT") end
            local box = CreateFrame("Frame", nil, button)
            box:SetSize(16, 16)
            box:SetPoint("LEFT")
            UI.CheckBg(box) -- same box as AddCheckbox
            local check = UI.CheckFill(box)
            local text = UI.Text(button, 12, "LEFT")
            text:SetPoint("LEFT", box, "RIGHT", 6, 0)
            text:SetText(entry.label)
            button:SetWidth(22 + math.ceil(text:GetUnboundedStringWidth()))
            local function Refresh() check:SetShown(entry.get() and true or false) end
            refreshers[#refreshers + 1] = Refresh
            Index(self, entry.label, row, false)
            ns.SetScript(button, "OnClick", "OnClick Widgets.lua:1256", function()
                set(not entry.get())
                Refresh()
            end)
            previous = button
        end
        function row:Refresh() for _, fn in ipairs(refreshers) do fn() end end
        return row
    end

    -- A label with small number fields side by side where a dropdown would sit (unit frames: Buffs |
    -- Debuffs per row). fields = { { label, items() -> list, get(), set(value) }, ... }
    function page:RawAddCountPair(label, fields, opts)
        local row = self:Row(24)
        row.muiWide = self.columns -- two fields need the full width
        RowLabel(row, label, opts, self)
        -- fields with isDefault/reset: a reset arrow at the end (dimmed while all are default)
        local resettable = fields[1] and fields[1].reset
        local reset
        if resettable then
            reset = UI.IconButton(row, "Reset", nil, 20)
            reset:SetPoint("RIGHT")
        end
        local area = CreateFrame("Frame", nil, row)
        self:ControlLeft(area, row)
        area:SetPoint("RIGHT", reset and -26 or 0, 0)
        area:SetHeight(24)
        local refreshers, previous = {}, nil
        for _, field in ipairs(fields) do
            local set = Wrap(field.set, label, opts)
            local caption = UI.Text(area, 12, "LEFT")
            caption:SetText(field.label)
            if previous then caption:SetPoint("LEFT", previous, "RIGHT", 18, 0) else caption:SetPoint("LEFT") end
            local button = CreateFrame("Button", nil, area)
            button:SetSize(64, 24)
            button:SetPoint("LEFT", caption, "RIGHT", 8, 0)
            local bg = UI.Box(button)
            local current = UI.Text(button, 12, "LEFT")
            current:SetPoint("LEFT", 8, 0)
            current:SetPoint("RIGHT", -20, 0)
            local arrow = UI.Icon(button, "ChevronDown", 14, UI.ACCENT)
            arrow:SetPoint("RIGHT", -4, 0)
            ns.SetScript(button, "OnEnter", "OnEnter Widgets.lua:CountPair", function() bg:SetColorTexture(unpack(UI.HOVER)) end)
            ns.SetScript(button, "OnLeave", "OnLeave Widgets.lua:CountPair", function() bg:SetColorTexture(unpack(UI.FIELD)) end)
            local function Refresh() current:SetText(tostring(field.get())) end
            ns.SetScript(button, "OnClick", "OnClick Widgets.lua:CountPair", function()
                UI.OpenList(button, field.items(), field.get(), function(value)
                    set(value)
                    row:Refresh() -- one field may change the other (shared row)
                end)
            end)
            refreshers[#refreshers + 1] = Refresh
            previous = button
        end
        function row:Refresh()
            for _, fn in ipairs(refreshers) do fn() end
            if reset then
                local default = true
                for _, field in ipairs(fields) do
                    if field.isDefault and not field.isDefault() then default = false end
                end
                reset:SetAlpha(default and 0.35 or 1)
            end
        end
        if reset then
            ns.SetScript(reset, "OnClick", "OnClick Widgets.lua:CountPairReset", function()
                for _, field in ipairs(fields) do if field.reset then field.reset() end end
                UI.SettingChanged()
                row:Refresh()
            end)
        end
        return row
    end

    -- Two dropdowns in one row (action bars: visibility + texts).
    -- Left a normal one (items/get/set), right one with checkboxes: multi = function() ->
    -- { { value, label, checked }, ... }, toggle(value) toggles a checkbox, summary() = short text.
    function page:RawAddDualDropdown(label, items, get, set, multi, toggle, summary, opts)
        set = Wrap(set, label, opts)
        local row = self:Row(24)
        row.muiWide = self.columns -- two fields need the full width
        RowLabel(row, label, opts, self)
        local function Field()
            local button = CreateFrame("Button", nil, row)
            button:SetHeight(24)
            local bg = UI.Box(button)
            button.current = UI.Text(button, 12, "LEFT")
            button.current:SetPoint("LEFT", 8, 0)
            button.current:SetPoint("RIGHT", -24, 0)
            button.current:SetWordWrap(false)
            local arrow = UI.Icon(button, "ChevronDown", 16, UI.ACCENT)
            arrow:SetPoint("RIGHT", -6, 0)
            ns.SetScript(button, "OnEnter", "OnEnter Widgets.lua:1284", function() bg:SetColorTexture(unpack(UI.HOVER)) end)
            ns.SetScript(button, "OnLeave", "OnLeave Widgets.lua:1285", function() bg:SetColorTexture(unpack(UI.FIELD)) end)
            return button
        end
        local left, right = Field(), Field()
        left:SetPoint("LEFT", row, "CENTER")
        left:SetPoint("RIGHT", row, "RIGHT", -100 - 6, 0) -- leave room for the second field on the right
        right:SetPoint("LEFT", left, "RIGHT", 6, 0)
        right:SetPoint("RIGHT")
        -- left field slightly wider: visibility has the longer words
        ns.HookScript(row, "OnSizeChanged", "OnSizeChanged Widgets.lua:1294", function(_, width)
            local half = width / 2
            left:SetPoint("RIGHT", row, "RIGHT", -math.floor((half - 6) * 0.45) - 6, 0)
        end)

        function row:Refresh()
            local value = get()
            left.current:SetText(value)
            for _, item in ipairs(items()) do
                if item.value == value then left.current:SetText(item.label) end
            end
            right.current:SetText(summary())
        end
        ns.SetScript(left, "OnClick", "OnClick Widgets.lua:1307", function()
            UI.OpenList(left, items(), get(), function(value)
                set(value)
                row:Refresh()
            end)
        end)
        ns.SetScript(right, "OnClick", "OnClick Widgets.lua:1313", function()
            UI.OpenList(right, multi(), nil, function(value)
                toggle(value)
                row:Refresh()
            end, { multi = multi })
        end)
        return row
    end

    -- Two columns (page.columns): every header starts a section (header + its rows), rows before the
    -- first header form one too; titles stay full width on top. Sections go into the shorter column, in
    -- order; a section with a wide row (grid, two fields) spans both columns. Offsets inside a section
    -- are kept, so rows that share a place (emote groups) still do.
    function page:LayoutColumns()
        if not self.columns then return end
        local sections, current = {}, nil
        local top = 0
        for _, row in ipairs(self.items) do
            if row.muiTitle and not current then
                top = row.muiY + row:GetHeight() + ROW_GAP
            else
                if row.muiHeader or not current then
                    current = { rows = {}, top = row.muiY, bottom = row.muiY, wide = false, column = row.muiColumn }
                    sections[#sections + 1] = current
                end
                current.rows[#current.rows + 1] = row
                current.bottom = math.max(current.bottom, row.muiY + row:GetHeight())
                if row.muiWide then current.wide = true end
            end
        end
        local half = COLUMN_GAP / 2
        local function Place(section, column, y)
            for _, row in ipairs(section.rows) do
                local offset = -(y + row.muiY - section.top)
                row:ClearAllPoints()
                if column == 1 then
                    row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, offset)
                    row:SetPoint("TOPRIGHT", self, "TOP", -half, offset)
                elseif column == 2 then
                    row:SetPoint("TOPLEFT", self, "TOP", half, offset)
                    row:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, offset)
                else
                    row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, offset)
                    row:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, offset)
                end
            end
        end
        local columnY = { top, top }
        for index = #sections, 1, -1 do -- a header whose rows are all hidden (Simple view): drop it
            local section = sections[index]
            if #section.rows == 1 and section.rows[1].muiHeader then
                section.rows[1]:Hide()
                table.remove(sections, index)
            end
        end
        for _, section in ipairs(sections) do
            local height = section.bottom - section.top + ROW_GAP + 6 -- a little air between sections
            if section.wide then
                local y = math.max(columnY[1], columnY[2])
                Place(section, 0, y)
                columnY[1], columnY[2] = y + height, y + height
            else
                local column = section.column or (columnY[1] <= columnY[2] and 1 or 2)
                Place(section, column, columnY[column])
                columnY[column] = columnY[column] + height
            end
        end
        self.y = math.max(columnY[1], columnY[2])
    end

    -- Public row functions: skip rows above the current view, index all of them for the search
    local function Wrapper(raw, optsAt)
        return function(self, label, ...)
            local opts = optsAt and select(optsAt, ...) or nil
            local skipped = self:SkipAdvanced(label, opts)
            if skipped then return skipped end
            return self:Indexed(label, raw(self, label, ...), opts)
        end
    end
    -- position of opts among the arguments after label
    page.AddCheckbox = Wrapper(page.RawAddCheckbox, 3)
    page.AddSlider = Wrapper(page.RawAddSlider, 8)
    page.AddDropdown = Wrapper(page.RawAddDropdown, 4)
    page.AddChecksRow = Wrapper(page.RawAddChecksRow, 2)
    page.AddDualDropdown = Wrapper(page.RawAddDualDropdown, 7)
    page.AddCountPair = Wrapper(page.RawAddCountPair, 2)
    page.AddTextField = Wrapper(page.RawAddTextField, nil)
    page.AddInput = Wrapper(page.RawAddInput, 3)
    page.AddButton = Wrapper(page.RawAddButton, nil)

    return page
end

-- Dropdown list (one shared by all dropdowns). Shows up to MAX_ROWS entries, mouse wheel scrolls.
-- Entries with font render in that font, with texture on a preview bar.
-- inert = heading (no hover, no click); actions = small icons on the right of the row
-- ({ icon = media name or atlas = atlas, tooltip, onClick }), e.g. rename/delete.
local MAX_ROWS = 16 -- talent advisor: categories with headings
local ROW_HEIGHT = 22
local list

local function CreateList()
    list = CreateFrame("Frame", nil, UIParent)
    list:SetFrameStrata("FULLSCREEN_DIALOG")
    list:EnableMouse(true)
    list:EnableMouseWheel(true)
    UI.Box(list, { 0.06, 0.06, 0.07, 0.98 })
    -- Context menu: accent line on top like mUI windows
    list.accent = ns.RuneFrame(list, { small = true })
    list.accent:SetShown(false)
    list.rows = {}
    list.pad = 0
    for i = 1, MAX_ROWS do
        local rowButton = CreateFrame("Button", nil, list)
        rowButton:SetHeight(ROW_HEIGHT)
        local hover = rowButton:CreateTexture(nil, "BACKGROUND")
        hover:SetAllPoints()
        hover:SetColorTexture(unpack(UI.HOVER))
        hover:Hide()
        rowButton.preview = rowButton:CreateTexture(nil, "BORDER")
        rowButton.preview:SetPoint("TOPLEFT", 4, -3)
        rowButton.preview:SetPoint("BOTTOMRIGHT", -4, 3)
        -- Icon on the left (item.icon = media name), vertically centered in the row
        rowButton.icon = rowButton:CreateTexture(nil, "OVERLAY")
        rowButton.icon:SetSize(14, 14)
        rowButton.icon:SetPoint("LEFT", 8, 0)
        rowButton.icon:Hide()
        -- chevron on the right for an entry that opens a sub-list (item.submenu)
        rowButton.more = rowButton:CreateTexture(nil, "OVERLAY")
        rowButton.more:SetSize(12, 12)
        rowButton.more:SetPoint("RIGHT", -8, 0)
        ns.SetIcon(rowButton.more, "ChevronDown")
        rowButton.more:SetRotation(math.pi / 2)
        rowButton.more:SetVertexColor(unpack(UI.MUTED))
        rowButton.more:Hide()
        rowButton.text = rowButton:CreateFontString(nil, "OVERLAY")
        rowButton.text:SetPoint("LEFT", 8, 0)
        rowButton.text:SetPoint("RIGHT", -8, 0)
        rowButton.text:SetJustifyH("LEFT")
        rowButton.text:SetWordWrap(false)
        rowButton.text:SetShadowOffset(1, -1)
        ns.SetScript(rowButton, "OnEnter", "OnEnter Widgets.lua:1453", function(self)
            hover:SetShown(not self.inert)
            if self.tip then UI.ShowHelp(self, self.tip) end -- short explanation of this one entry
        end)
        ns.SetScript(rowButton, "OnLeave", "OnLeave Widgets.lua:1457", function(self)
            hover:Hide()
            if self.tip then UI.HideHelp() end
        end)
        ns.SetScript(rowButton, "OnClick", "OnClick Widgets.lua:1461", function(self)
            if self.inert then return end
            list.onSelect(self.value)
            if list.multi then -- checkbox list stays open, re-read entries
                list.items = list.multi()
                list:Render()
                return
            end
            list:Hide()
        end)
        rowButton.hover = hover
        -- Divider above the entry (separator = true), e.g. before "Abandon"
        rowButton.sep = rowButton:CreateTexture(nil, "ARTWORK")
        rowButton.sep:SetPoint("TOPLEFT", 8, 0)
        rowButton.sep:SetPoint("TOPRIGHT", -8, 0)
        rowButton.sep:SetHeight(ns.PixelSize())
        rowButton.sep:SetColorTexture(1, 1, 1, 0.1)
        rowButton.sep:Hide()
        rowButton.actions = {}
        for a = 1, 2 do
            local action = CreateFrame("Button", nil, rowButton)
            action:SetSize(16, 16)
            action:SetPoint("RIGHT", -6 - (a - 1) * 20, 0)
            action.icon = action:CreateTexture(nil, "OVERLAY")
            action.icon:SetAllPoints()
            ns.SetScript(action, "OnEnter", "OnEnter Widgets.lua:1486", function(self)
                hover:Show()
                self.icon:SetVertexColor(unpack(UI.ACCENT))
                if self.tooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(self.tooltip)
                    GameTooltip:Show()
                end
            end)
            ns.SetScript(action, "OnLeave", "OnLeave Widgets.lua:1495", function(self)
                hover:Hide()
                self.icon:SetVertexColor(unpack(UI.MUTED))
                GameTooltip:Hide()
            end)
            ns.SetScript(action, "OnClick", "OnClick Widgets.lua:1500", function(self)
                list:Hide()
                GameTooltip:Hide()
                if self.onClick then self.onClick() end
            end)
            rowButton.actions[a] = action
        end
        list.rows[i] = rowButton
    end

    function list:Render()
        -- Rows stacked; titles (item.title) get more height, context menu gets top/bottom padding
        local y = 1 + self.pad
        for i, rowButton in ipairs(self.rows) do
            local item = self.items[self.offset + i]
            local h = item and item.title and (ROW_HEIGHT + 6) or ROW_HEIGHT
            rowButton:SetHeight(h)
            rowButton:ClearAllPoints()
            rowButton:SetPoint("TOPLEFT", 1, -y)
            rowButton:SetPoint("TOPRIGHT", -1, -y)
            if item then y = y + h end
        end
        self.contentHeight = y - 1 - self.pad
        for i, rowButton in ipairs(self.rows) do
            local item = self.items[self.offset + i]
            rowButton:SetShown(item ~= nil)
            if item then
                rowButton.value = item.value
                if not (item.font and rowButton.text:SetFont(item.font, 13, "")) then
                    rowButton.text:SetFont(ns.STYLE.font, ns.FontPx(13), "")
                end
                rowButton.text:SetText(item.label)
                local selected = item.value == self.selected
                rowButton.text:SetTextColor(unpack(selected and UI.ACCENT or UI.TEXT))
                rowButton.preview:SetShown(item.texture ~= nil)
                if item.texture then
                    rowButton.preview:SetTexture(item.texture)
                    rowButton.preview:SetVertexColor(0.19, 0.6, 0.15)
                end
                rowButton.inert = item.inert
                rowButton.tip = item.tip
                rowButton.sep:SetShown(item.separator and true or false)
                if item.color then rowButton.text:SetTextColor(unpack(item.color)) end
                rowButton.icon:SetShown(item.icon ~= nil)
                if item.icon then
                    ns.SetIcon(rowButton.icon, item.icon)
                    rowButton.icon:SetVertexColor(unpack(item.iconColor or item.color or UI.MUTED))
                end
                if list.multi then -- checkbox on the left, text always indented the same
                    rowButton.icon:SetShown(item.checked and true or false)
                    ns.SetIcon(rowButton.icon, "Check")
                    rowButton.icon:SetVertexColor(unpack(UI.ACCENT))
                    rowButton.text:SetTextColor(unpack(item.checked and UI.TEXT or UI.MUTED))
                end
                -- opts.indent: every entry (not the title) indented as if it had an icon, so rows with and
                -- without icons line up (e.g. ticks only on some entries)
                local indent = item.icon or list.multi or (list.indent and not item.title)
                rowButton.text:SetPoint("LEFT", indent and 30 or 8, 0)
                for a, action in ipairs(rowButton.actions) do
                    local info = item.actions and item.actions[a]
                    action:SetShown(info ~= nil)
                    if info then
                        if info.atlas then
                            action.icon:SetAtlas(info.atlas)
                        else
                            ns.SetIcon(action.icon, info.icon)
                            action.icon:SetTexCoord(0, 1, 0, 1) -- reset atlas tex coords from a previous row
                        end
                        action.icon:SetDesaturated(true)
                        action.icon:SetVertexColor(unpack(UI.MUTED))
                        action.tooltip, action.onClick = info.tooltip, info.onClick
                    end
                end
                rowButton.more:SetShown(item.submenu and true or false)
                rowButton.text:SetPoint("RIGHT", -8 - (item.actions and #item.actions * 20 or 0) - (item.submenu and 16 or 0), 0)
            end
        end
    end

    ns.SetScript(list, "OnMouseWheel", "OnMouseWheel Widgets.lua:1579", function(self, delta)
        local maxOffset = math.max(#self.items - MAX_ROWS, 0)
        self.offset = math.min(math.max(self.offset - delta * 3, 0), maxOffset)
        self:Render()
    end)

    -- Clicking outside closes the list
    list:RegisterEvent("GLOBAL_MOUSE_DOWN")
    ns.SetScript(list, "OnEvent", "OnEvent Widgets.lua:1587", function(self)
        if self:IsShown() and not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then
            self:Hide()
        end
    end)
end

-- opts.menu = context menu (right-click): at the cursor instead of below the owner, width fits
-- content, accent line on top; opts.title = heading (e.g. quest name) with a line below.
function UI.OpenList(owner, items, selected, onSelect, opts)
    if not list then CreateList() end
    if opts and opts.title then
        local withTitle = { { value = "__title", inert = true, title = true, label = opts.title, color = UI.ACCENT,
            icon = opts.titleIcon } }
        for index, item in ipairs(items) do
            withTitle[#withTitle + 1] = item
            if index == 1 then item.separator = true end
        end
        items = withTitle
    end
    if list:IsShown() and list.owner == owner then
        list:Hide()
        return
    end
    list.owner, list.items, list.selected, list.onSelect = owner, items, selected, onSelect
    list.multi = opts and opts.multi or nil
    list.indent = opts and opts.indent or nil
    list.offset = 0
    for index, item in ipairs(items) do -- scroll the selection into view
        if item.value == selected then list.offset = math.max(math.min(index - 3, #items - MAX_ROWS), 0) end
    end
    -- at least as wide as the owner, otherwise as wide as the longest entry (never truncate names)
    if not list.measure then
        -- invisible but not hidden: hidden font strings sometimes measure 0 (the list stayed as narrow
        -- as the owner and truncated long names)
        list.measure = list:CreateFontString(nil, "OVERLAY")
        list.measure:SetAlpha(0)
        list.measure:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
    end
    local menu = opts and opts.menu
    local width = menu and 160 or owner:GetWidth()
    for _, item in ipairs(items) do
        if not (item.font and list.measure:SetFont(item.font, 13, "")) then list.measure:SetFont(ns.STYLE.font, ns.FontPx(13), "") end
        list.measure:SetText(item.label or "")
        -- margin: 1 px border + 8 px text inset per side + rounding buffer (else names get truncated)
        local needed = list.measure:GetUnboundedStringWidth() + 28 + (item.actions and #item.actions * 20 or 0)
            + (item.submenu and 16 or 0)
            + ((item.icon or (opts and (opts.multi or opts.indent))) and 22 or 0)
            + (#items > MAX_ROWS and 6 or 0)
        if needed > width then width = needed end
    end
    list:ClearAllPoints()
    if menu then
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        list:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 4, y / scale - 4)
    else
        list:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    end
    list.accent:SetShown(menu and true or false)
    list.pad = menu and 4 or 0
    list:SetWidth(math.ceil(width))
    list:SetClampedToScreen(true)
    list:Render()
    list:SetHeight(list.contentHeight + 2 + 2 * list.pad)
    -- A FULLSCREEN_DIALOG window (Config/WeightsEditor.lua) is toplevel: the click that opens the
    -- list raises the window again, and Raise() still left the list behind it. One strata up there.
    local ownerStrata = owner:GetFrameStrata()
    list:SetFrameStrata((ownerStrata == "FULLSCREEN_DIALOG" or ownerStrata == "TOOLTIP") and "TOOLTIP"
        or "FULLSCREEN_DIALOG")
    list:Show()
    list:Raise()
end

function UI.CloseList()
    if list then list:Hide() end
end

-- Checkbox with text (e.g. auction house "Buyout mode")
function UI.LabelCheck(parent, label, onClick)
    local UI = ns.UI
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(20)
    local box = CreateFrame("Frame", nil, button)
    box:SetSize(14, 14)
    box:SetPoint("LEFT")
    UI.CheckBg(box)
    local tick = UI.CheckFill(box) -- filled box when on, like the settings
    button.Text = UI.Text(button, 13, "LEFT")
    button.Text:SetPoint("LEFT", box, "RIGHT", 8, 0)
    button.Text:SetText(label or "")
    button:SetWidth(22 + button.Text:GetUnboundedStringWidth())
    function button:SetChecked(on)
        self.checked = on and true or false
        tick:SetShown(self.checked)
    end
    function button:GetChecked() return self.checked end
    button:SetMotionScriptsWhileDisabled(true)
    ns.Hook("Hook Widgets.lua:1685", button, "SetEnabled", function(self, on)
        self:SetAlpha(on and 1 or 0.45)
    end)
    ns.SetScript(button, "OnClick", "OnClick Widgets.lua:1688", function(self)
        self:SetChecked(not self.checked)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        if onClick then onClick(self, self.checked) end
    end)
    button:SetChecked(false)
    return button
end
