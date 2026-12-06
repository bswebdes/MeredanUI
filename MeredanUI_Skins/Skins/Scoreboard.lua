-- Battleground scoreboard (PVPMatchScoreboard) and match results (PVPMatchResults), Blizzard_PVPMatch
-- Camelot variant, in mUI style. Both stay Blizzard UI panels (area "center", placed by Blizzard):
-- no mUI window spot, no dragging. We only restyle and re-arrange the inside:
--
--   +-[i] Warsong Gulch / Alliance Wins ------------------------------------------ [x]-+
--   |     12 min / Warsong Gulch                                                       |
--   | [All] [Alliance (10)] [Horde (10)]                                               |
--   | +------------------------------------------------------------------------------+ |
--   | | Name                 KB   HK   Deaths   Damage   Healing   ...    (headers)   | |
--   | | rows, flat faction tint                                                       | |
--   | +------------------------------------------------------------------------------+ |
--   |                                                         [Leave Battleground 1m] |  <- results only
--   +----------------------------------------------------------------------------------+
--
-- Rules as in Skins/Macros.lua: art only via SetAlpha(0) or recolor, no SetScript on Blizzard
-- frames, no fields on Blizzard tables, no ScrollBox view changes. Rows are pooled and recolored by
-- Blizzard (SetVertexColor on their background art), so our flat tint follows that call.
-- The leave button keeps Blizzard's script (it may open a confirm popup); we only restyle/anchor it.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local G = _G --[[@as table<string, any>]] -- Blizzard globals missing from the annotations

local WHITE = "Interface\\Buttons\\WHITE8X8"
local BLACK = ns.BORDER_COLOR -- edge colour; bronze in the rune look (name kept)
local BOX = { 0, 0, 0, 0.25 }
local PAD, ICON = 18, 46
local TOOLBAR_TOP = PAD + ICON + 14   -- 78
local CONTENT_TOP = TOOLBAR_TOP + 28 + 12 -- 118
local FOOTER = 54
local TAB_MIN_W = 120
local TAB_TEXT_PAD = 30 -- per side: room for the gem on the left, symmetric on the right
-- Blizzard's table columns are fixed and sized for its content box (1016 px wide); keep that width
-- inside our padding, otherwise the last column (honor) is cut off.
local WIDTH = 1016 + 2 * PAD

local skinned = setmetatable({}, { __mode = "k" })
local own = setmetatable({}, { __mode = "k" })
local tabParts = setmetatable({}, { __mode = "k" })
local windows = setmetatable({}, { __mode = "k" }) -- frame -> config + our header parts
local hooked = false

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.scoreboardSkin ~= false
end

local function Once(object)
    if type(object) ~= "table" or skinned[object] then return false end
    if object.IsForbidden and object:IsForbidden() then return false end
    skinned[object] = true
    return true
end

local function IsTexture(region)
    return type(region) == "table" and region.IsObjectType and region:IsObjectType("Texture")
end

local function Fade(region)
    if type(region) == "table" and region.SetAlpha then region:SetAlpha(0) end
end

local function FadeRegions(target, keep)
    if type(target) ~= "table" or not target.GetRegions then return end
    for _, region in ipairs({ target:GetRegions() }) do
        if IsTexture(region) and not own[region] and not region.muiKit and not (keep and keep[region]) then region:SetAlpha(0) end
    end
end

local function Tex(parent, layer, sublevel, color)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    if color then tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1) end
    own[tex] = true
    return tex
end

-- 1 px outer border around target (textures on parent)
local function Edges(parent, target, color, layer)
    local px = ns.PixelSize()
    local c = color or BLACK
    local edges = {}
    for i = 1, 4 do
        local edge = parent:CreateTexture(nil, layer or "BORDER")
        edge:SetTexture(WHITE)
        edge:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
        edge:SetSnapToPixelGrid(false)
        edge:SetTexelSnappingBias(0)
        own[edge] = true
        edges[i] = edge
    end
    edges[1]:SetPoint("TOPLEFT", target, "TOPLEFT", -px, px)
    edges[1]:SetPoint("BOTTOMRIGHT", target, "TOPRIGHT", px, 0)
    edges[2]:SetPoint("TOPLEFT", target, "BOTTOMLEFT", -px, 0)
    edges[2]:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", px, -px)
    edges[3]:SetPoint("TOPLEFT", target, "TOPLEFT", -px, 0)
    edges[3]:SetPoint("BOTTOMRIGHT", target, "BOTTOMLEFT", 0, 0)
    edges[4]:SetPoint("TOPLEFT", target, "TOPRIGHT", 0, 0)
    edges[4]:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", px, 0)
    return edges
end

-- Background + border + Surf Green top line
local function Panel(target)
    local c = ns.STYLE.panelColor
    local bg = Tex(target, "BACKGROUND", -8, { c[1], c[2], c[3], ns.WindowAlpha(0.97) })
    bg:SetAllPoints()
    ns.RuneFrame(target)
end

-- Controls ---------------------------------------------------------------------------------------

-- flat button (UIPanelButton / ThreeSlice); hover via HIGHLIGHT layer. ThreeSlice re-sets its atlases
-- on every state change, but SetAtlas keeps our alpha.
local function SkinButton(button) ns.SkinKit.Button(button) end -- rune look (Skins/Kit.lua)

-- flat icon without a box, accent on hover (close, month arrows)
local function SkinIconButton(button, iconName, iconSize)
    return ns.SkinKit.IconButton(button, iconName, iconSize)
end

local function SkinScrollBar(bar) ns.SkinKit.ScrollBar(bar) end

local function HookScrollBox(box, fn)
    if type(box) ~= "table" or not box.ForEachFrame or not Once(box) then return end
    local function Each() if not box.GetView or box:GetView() then box:ForEachFrame(fn) end end -- no view until Blizzard fills the list
    if box.Update then ns.Hook("Hook Scoreboard.lua:124", box, "Update", Each) end
    Each()
end

-- Rows (PVPTableRowTemplate): Blizzard's highlight art is hidden. Ours, painted per Populate:
-- zebra base, faction strip on the left with a fading faction glow, gold band on your own row.
-- Cell texts stay Blizzard's (its font covers Cyrillic names).
local FACTION_RGB = { [0] = { 0.90, 0.22, 0.20 }, [1] = { 0.30, 0.55, 1 } } -- 0 Horde, 1 Alliance
local NEUTRAL_RGB = { 0.6, 0.6, 0.6 }
local GLOW_WIDTH = 360
local function SkinRow(row)
    if type(row) ~= "table" or not row.Backgrounds or not Once(row) then return end
    for _, background in ipairs(row.Backgrounds) do Fade(background) end
    local px = ns.PixelSize()
    local base = Tex(row, "BACKGROUND", -8, { 1, 1, 1, 0.03 })
    base:SetAllPoints()
    local glow = Tex(row, "BACKGROUND", -7)
    glow:SetTexture(WHITE)
    glow:SetPoint("TOPLEFT")
    glow:SetPoint("BOTTOMLEFT")
    glow:SetWidth(GLOW_WIDTH)
    local mine = Tex(row, "BACKGROUND", -6)
    mine:SetTexture(WHITE)
    mine:SetAllPoints()
    local gold = ns.UI.ACCENT
    mine:SetGradient("HORIZONTAL", CreateColor(gold[1], gold[2], gold[3], 0.30), CreateColor(gold[1], gold[2], gold[3], 0.06))
    mine:Hide()
    local strip = Tex(row, "BACKGROUND", -5)
    strip:SetTexture(WHITE)
    strip:SetPoint("TOPLEFT")
    strip:SetPoint("BOTTOMLEFT")
    strip:SetWidth(3 * px)
    local line = Tex(row, "BACKGROUND", -4, { 0, 0, 0, 0.45 })
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(px)

    local function Paint(_, rowData, dataIndex)
        local c = type(rowData) == "table" and FACTION_RGB[rowData.faction] or NEUTRAL_RGB
        strip:SetVertexColor(c[1], c[2], c[3], 1)
        glow:SetGradient("HORIZONTAL", CreateColor(c[1], c[2], c[3], 0.26), CreateColor(c[1], c[2], c[3], 0))
        base:SetColorTexture(1, 1, 1, (dataIndex or 0) % 2 == 0 and 0.045 or 0.012)
        local guid = type(rowData) == "table" and rowData.guid
        -- the GUID is secret in some matches: then no own-row band
        local own = guid and not issecretvalue(guid) and G.IsPlayerGuid and G.IsPlayerGuid(guid)
        mine:SetShown(own and true or false)
    end
    if row.Populate then ns.Hook("Hook Scoreboard.lua:171", row, "Populate", Paint) end
    Paint(nil, nil, 0)
end

-- Column headers (sort buttons): built per match by ConstructPVPMatchTable, pooled by the table builder
local function SkinHeaders(categories)
    if type(categories) ~= "table" or not categories.GetChildren then return end
    local UI = ns.UI
    for _, header in ipairs({ categories:GetChildren() }) do
        if header.IsObjectType and header:IsObjectType("Button") and Once(header) then
            local hover = Tex(header, "HIGHLIGHT", 0, { 1, 1, 1, 0.08 })
            hover:SetPoint("TOPLEFT", -4, 2)
            hover:SetPoint("BOTTOMRIGHT", 4, -2)
            if header.text then header.text:SetTextColor(unpack(UI.ACCENT)) end
        end
    end
end

-- Tabs (All / Alliance / Horde): flat buttons in the toolbar; active one Surf Green.
-- Blizzard disables the selected tab and resizes tabs to their text on show.
-- rune-look tab (Skins/Kit.lua), the active one with a gem
-- Blizzard sets the team counts via SetText without resizing, so the text kept the width of the
-- previous label and got truncated ("Alliance (..."): measure the text ourselves.
local function FitTab(tab)
    local text = tab.Text
    if not text then return end
    local emblem = tab.muiEmblem
    local active = tab.muiTabActive
    if emblem then
        emblem:SetDesaturated(not active)
        emblem:SetAlpha(active and 1 or 0.6)
        if tab.muiTabGem then tab.muiTabGem:Hide() end -- the emblem replaces the active gem
    end
    text:SetWidth(0)
    local textWidth = math.ceil(text:GetUnboundedStringWidth())
    local left = emblem and 34 or (active and 28 or 14)
    text:ClearAllPoints()
    text:SetPoint("LEFT", left, 0)
    text:SetWidth(textWidth + 2)
    tab:SetWidth(math.max(TAB_MIN_W, left + textWidth + TAB_TEXT_PAD - 10))
end

local function SkinTab(tab)
    if type(tab) ~= "table" or not Once(tab) then return end
    ns.SkinKit.Tab(tab)
    tabParts[tab] = true
    -- Blizzard's factionEnum key on the tab: 1 Alliance, 0 Horde, -1 all
    local emblem = tab.factionEnum == 1 and "AllianceEmblem" or tab.factionEnum == 0 and "HordeEmblem"
    if emblem then
        local icon = tab:CreateTexture(nil, "ARTWORK")
        icon:SetAtlas(emblem)
        icon:SetSize(20, 20)
        icon:SetPoint("LEFT", 9, 0)
        icon.muiKit = true
        own[icon] = true
        tab.muiEmblem = icon
    end
    ns.Hook("Hook Scoreboard.lua:228", tab, "SetText", FitTab)
end

local function UpdateTabs(window)
    local selected = PanelTemplates_GetSelectedTab(window.frame)
    for i, tab in ipairs(window.tabs) do
        if tabParts[tab] then
            FadeRegions(tab)
            tab:SetHeight(28)
            ns.SkinKit.SetTabActive(tab, selected == i)
            FitTab(tab)
        end
    end
end

-- Header ---------------------------------------------------------------------------------------------

local function FactionEmblem()
    return UnitFactionGroup("player") == "Horde" and "HordeEmblem" or "AllianceEmblem"
end

local function UpdateHeader(window)
    if not window.subtitle then return end
    window.icon:SetAtlas(FactionEmblem())
    local text = ""
    if window.results then
        text = GetRealZoneText() or ""
    elseif C_PvP and C_PvP.GetActiveMatchDuration and G.PVPMatchUtil and G.PVPMatchUtil.MatchTimeFormatter then
        local seconds = C_PvP.GetActiveMatchDuration()
        if type(seconds) == "number" and not (issecretvalue and issecretvalue(seconds)) and seconds > 0 then
            text = G.PVPMatchUtil.MatchTimeFormatter:Format(seconds)
        end
    end
    window.subtitle:SetText(text)
end

-- Layout ----------------------------------------------------------------------------------------------

local function Place(window)
    local f = window.frame
    -- Not protected today; if Blizzard ever makes it secure, re-anchoring must wait for combat end
    if InCombatLockdown() and f:IsProtected() then return ns.AfterCombat(function() Place(window) end) end
    f:SetSize(window.width, CONTENT_TOP + window.contentH + window.footer)

    local header = window.header
    if header and window.holder then
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", window.holder, "TOPRIGHT", 14, -4)
        header:SetPoint("RIGHT", f, "RIGHT", -PAD - 36, 0)
        header:SetHeight(20)
        if header.Text then
            header.Text:ClearAllPoints()
            header.Text:SetPoint("LEFT")
            header.Text:SetPoint("RIGHT")
            header.Text:SetJustifyH("LEFT")
        end
    end

    local close = window.close
    if close then
        close:SetSize(34, 34)
        close:ClearAllPoints()
        close:SetPoint("TOPRIGHT", -(PAD - 4), -(PAD - 4))
    end

    local previous
    for _, tab in ipairs(window.tabs) do
        tab:ClearAllPoints()
        if previous then
            tab:SetPoint("LEFT", previous, "RIGHT", 6, 0)
        else
            tab:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -TOOLBAR_TOP)
        end
        previous = tab
    end

    local content = window.content
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -CONTENT_TOP)
    content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, window.footer)

    local leave = window.leave
    if leave and not (InCombatLockdown() and leave:IsProtected()) then
        leave:ClearAllPoints()
        leave:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 14)
        leave:SetHeight(28)
    end
    UpdateTabs(window)
end

local function SkinWindow(window)
    local f = window.frame
    if not Once(f) then return end
    local UI = ns.UI
    FadeRegions(f)
    Fade(f.NineSlice)
    Panel(f)

    -- Header like mUI windows; Blizzard's title (map name / outcome) becomes our title line
    local holder = CreateFrame("Frame", nil, f)
    holder:SetSize(ICON, ICON)
    holder:SetPoint("TOPLEFT", PAD, -PAD)
    -- faction emblem, a bit larger than the slot so it reads as a crest
    local icon = holder:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", -5, 5)
    icon:SetPoint("BOTTOMRIGHT", 5, -5)
    -- soft glow behind the crest
    local halo = holder:CreateTexture(nil, "BACKGROUND")
    halo:SetTexture(ns.MEDIA .. "SoftGlow")
    halo:SetPoint("TOPLEFT", -26, 26)
    halo:SetPoint("BOTTOMRIGHT", 26, -26)
    halo:SetVertexColor(1, 0.82, 0.45, 0.35)
    window.holder, window.icon = holder, icon
    local header = window.header
    if header and header.Text then
        ns.SetFont(header.Text, 20, "", "display")
        header.Text:SetTextColor(unpack(UI.ACCENT))
        header.Text:SetWordWrap(false)
    end
    local subtitle = UI.Text(holder, 12, "LEFT", UI.MUTED)
    subtitle:SetPoint("TOPLEFT", holder, "TOPRIGHT", 14, -29)
    subtitle:SetPoint("RIGHT", f, "RIGHT", -PAD - 36, 0)
    subtitle:SetWordWrap(false)
    window.subtitle = subtitle

    SkinIconButton(window.close, "Close", 18)
    for _, tab in ipairs(window.tabs) do SkinTab(tab) end

    -- Table: dark box, flat header band with a bottom line
    local content = window.content
    FadeRegions(content)
    local box = Tex(f, "BACKGROUND", -7, BOX)
    box:SetAllPoints(content)
    Edges(f, box)
    local categories = window.categories
    if categories then
        FadeRegions(categories)
        local band = Tex(f, "BACKGROUND", -6, UI.FIELD)
        band:SetPoint("TOPLEFT", content, "TOPLEFT")
        band:SetPoint("RIGHT", content, "RIGHT")
        band:SetPoint("BOTTOM", categories, "BOTTOM")
        local line = Tex(f, "BACKGROUND", -5, BLACK)
        line:SetPoint("TOPLEFT", band, "BOTTOMLEFT")
        line:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT")
        line:SetHeight(ns.PixelSize())
        SkinHeaders(categories)
    end
    SkinScrollBar(window.scrollBar)
    HookScrollBox(window.scrollBox, SkinRow)

    if window.leave then SkinButton(window.leave) end
end

local function Try(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
end

local function Setup(frame, config)
    if type(frame) ~= "table" or windows[frame] then return end
    config.frame = frame
    windows[frame] = config
    Try(SkinWindow, config)
    Try(Place, config)
    Try(UpdateHeader, config)
    ns.HookScript(frame, "OnShow", "OnShow Scoreboard.lua:393", function()
        Place(config)
        UpdateHeader(config)
        SkinHeaders(config.categories)
    end)
    if frame.UpdateTable then ns.Hook("Hook Scoreboard.lua:398", frame, "UpdateTable", function() UpdateHeader(config) end) end
end

local function Apply()
    if not Enabled() then return end
    local board = G.PVPMatchScoreboard
    if type(board) == "table" and board.Content then
        local content = board.Content
        local group = content.TabContainer and content.TabContainer.TabGroup
        Setup(board, {
            width = WIDTH, contentH = 392, footer = PAD,
            content = content, categories = content.ScrollCategories,
            scrollBox = content.ScrollBox, scrollBar = content.ScrollBar,
            tabs = group and { group.Tab1, group.Tab2, group.Tab3 } or {},
            close = board.ClosePanelButton, header = board.HeaderContainer,
        })
    end
    local results = G.PVPMatchResults
    if type(results) == "table" and results.content then
        local content = results.content
        local group = content.tabContainer and content.tabContainer.tabGroup
        Setup(results, {
            width = WIDTH, contentH = 442, footer = FOOTER, results = true,
            content = content, categories = content.scrollCategories,
            scrollBox = content.scrollBox, scrollBar = content.scrollBar,
            tabs = group and { group.tab1, group.tab2, group.tab3 } or {},
            close = results.CloseButton, header = results.HeaderContainer,
            leave = results.buttonContainer and results.buttonContainer.leaveButton,
        })
    end

    if hooked or not next(windows) then return end
    hooked = true
    ns.Hook("Hook Scoreboard.lua:431", "PanelTemplates_UpdateTabs", function(owner)
        local window = windows[owner]
        if window then UpdateTabs(window) end
    end)
    ns.Hook("Hook Scoreboard.lua:435", "PanelTemplates_TabResize", function(tab)
        if tabParts[tab] then
            tab:SetHeight(28)
            ns.SkinKit.SetTabActive(tab, tab.muiTabActive)
            FitTab(tab)
        end
    end)
    if G.ConstructPVPMatchTable then
        ns.Hook("Hook Scoreboard.lua:443", "ConstructPVPMatchTable", function()
            for _, window in pairs(windows) do SkinHeaders(window.categories) end
        end)
    end
end

ns:On("ADDON_LOADED", "Scoreboard.lua:449", function(_, name)
    if name == "Blizzard_PVPMatch" then Apply() end
end)

ns:On("PLAYER_LOGIN", "Scoreboard.lua:453", function()
    if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_PVPMatch") then Apply() end
end)
