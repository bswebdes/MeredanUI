-- Bagnon in the mUI look, through Bagnon's own skin API (Bagnon.Skins:Register, see the BagBrother
-- wiki "Skins API"): mUI's window frame (ns.RuneFrame) around the panel, Cinzel titles, item frames
-- like mUI's bags, and the inventory where mUI's bags sit (bottom right above the micro menu).
-- Bagnon's frames get visual regions only; the profile values (skin, colours, position) are
-- Bagnon's own settings.
-- Switch: ns.db.bagnonStyle (Skins > Other addons, only while Bagnon is active). Like mUI's own windows the
-- inventory has a fixed spot: set on every login and locked with Bagnon's own lock option.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
-- integration: only while Bagnon itself is loaded (OptionalDeps loads it first), else stay asleep
if not C_AddOns.IsAddOnLoaded("Bagnon") then return end
ns.RegisterModule("Bagnon") -- module MeredanUI_Bagnon

local SKIN = "MeredanUI"
local FRAMES = { "inventory", "bank", "vault", "guild" }
local SPACING = 5          -- gap between item buttons (Bagnon's default is 2)
local CROP = { 0.08, 0.92, 0.08, 0.92 }
local BAG_CROP = { 0.12, 0.88, 0.12, 0.88 } -- bag icons have a wide bevel baked in
local HEADER_PAD = 10      -- header buttons: distance to the frame edge
local HEADER_STEP = 26     -- header buttons: 22 px + 4 px gap
local INSET = 6            -- Bagnon's content inset for this skin
local FOOTER_LIFT = 12     -- footer (gold, currencies) 10 px above the bottom edge instead of -2

local titleFont, titleFontH

local function Fonts()
    if titleFont then return end
    titleFont = CreateFont("MeredanUIBagnonTitle")
    titleFont:SetFont(ns.FontFor("display"), ns.FontPx(15), "") -- like mUI's window titles
    titleFont:SetTextColor(unpack(ns.UI.TITLE or ns.UI.TEXT))
    titleFont:SetShadowOffset(1, -1)
    titleFont:SetShadowColor(0, 0, 0, 1)
    titleFontH = CreateFont("MeredanUIBagnonTitleHighlight")
    titleFontH:CopyFontObject(titleFont)
    titleFontH:SetTextColor(unpack(ns.UI.ACCENT))
end

-- Bagnon's colour pickers are ignored on purpose: the mUI panel colour wins, the window frame
-- (added once per frame in load) replaces the template's 1 px edges
local function Paint(bg)
    bg.Center:SetColorTexture(unpack(ns.WindowColor())) -- a window: stays readable at "Transparent"
    for _, key in ipairs({ "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }) do
        if bg[key] then bg[key]:SetColorTexture(0, 0, 0, 0) end
    end
end

-- Items and buttons ------------------------------------------------------------------------------
-- Visual regions only (textures, colours); no secure attribute or bag/slot ID is touched.

local function Styled() return ns.db and ns.db.bagnonStyle ~= false end

local function FlatHighlight(button)
    local hl = button.GetHighlightTexture and button:GetHighlightTexture()
    if hl then
        hl:SetColorTexture(1, 1, 1, 0.12)
        hl:SetAllPoints()
    end
    local pushed = button.GetPushedTexture and button:GetPushedTexture()
    if pushed then
        pushed:SetColorTexture(1, 1, 1, 0.08)
        pushed:SetAllPoints()
    end
end

-- Item frame like mUI's bags: fine edge, dark band, icon inside; quality items get a second, inner
-- edge in their colour (ColorItem). The inner edge sits above the cooldown swipe.
local function StyleItem(b)
    if b.muiStyled or not Styled() then return end
    b.muiStyled = true
    local normal = b:GetNormalTexture()
    if normal then normal:SetAlpha(0) end
    if b.IconBorder then b.IconBorder:SetAlpha(0) end
    if b.IconGlow then b.IconGlow:SetAlpha(0) end
    ns.AddSlotBackground(b) -- same empty-slot art as mUI's bags and action bars
    b.muiEdges = ns.AddItemFrame(b)
    local icon = b.icon or b.Icon
    if icon then ns.InsetItemIcon(b, icon) end
    FlatHighlight(b)
end

local function ColorItem(b)
    if not b.muiEdges then return end
    local r, g, bl = unpack(ns.ITEM_EDGE)
    local strong = false
    if b.IconBorder and b.IconBorder:IsShown() then
        local qr, qg, qb = b.IconBorder:GetVertexColor()
        -- grey and white items keep the plain frame
        if qr and not (math.abs(qr - qg) < 0.05 and math.abs(qg - qb) < 0.05) then
            r, g, bl, strong = qr, qg, qb, true
        end
    end
    local a = strong and 1 or (ns.ITEM_EDGE[4] or 1) -- plain edge: material alpha (Air: fine faint line)
    for _, edge in ipairs(b.muiEdges) do edge:SetVertexColor(r, g, bl, a) end
    -- inner edge only made for buttons that ever show a quality item (the bank has 100+ slots)
    if strong and not b.muiInner then
        local inner = CreateFrame("Frame", nil, b)
        inner:SetAllPoints()
        inner:SetFrameLevel((b.Cooldown and b.Cooldown:GetFrameLevel() or b:GetFrameLevel()) + 1)
        b.muiInner = ns.AddBorder(inner, true, 2)
    end
    for _, edge in ipairs(b.muiInner or {}) do
        edge:SetVertexColor(r, g, bl, 1)
        edge:SetShown(strong)
    end
end

local function UpdateItem(b)
    StyleItem(b)
    if not b.muiStyled then return end
    local icon = b.icon or b.Icon
    if icon then
        if b.hasItem then
            icon:SetTexCoord(unpack(CROP))
        else
            icon:SetTexture(nil) -- empty slot: the slot background shows
        end
    end
    ColorItem(b)
end

-- Header buttons that get an mUI icon instead of Blizzard's (class = Bagnon class name)
local HEADER_ICONS = { BagToggle = "Bag", SortButton = "Sort", SearchToggle = "Search", OptionsToggle = "Settings" }

local function HeaderIcon(b)
    local Bagnon = _G.Bagnon
    for class, icon in pairs(HEADER_ICONS) do
        local c = Bagnon and Bagnon[class]
        if c and rawget(c, "OnClick") and b.OnClick == rawget(c, "OnClick") then return icon end
    end
end

-- Bagnon's small icon buttons (bag toggle, sort, search, options ...) and bag slots
local function StyleButton(b)
    if b.muiStyled then return end
    b.muiStyled = true
    local mui = HeaderIcon(b)
    if mui then
        -- flat mUI symbol on the dark field, accent on hover
        b:SetSize(22, 22)
        b.Icon:SetAlpha(0)
        local glyph = ns.UI.Icon(b, mui, 14, ns.UI.TEXT)
        glyph:SetPoint("CENTER")
        ns.HookScript(b, "OnEnter", "OnEnter BagnonSkin.lua:143", function() glyph:SetVertexColor(unpack(ns.UI.ACCENT)) end)
        ns.HookScript(b, "OnLeave", "OnLeave BagnonSkin.lua:144", function() glyph:SetVertexColor(unpack(ns.UI.TEXT)) end)
    end
    local normal = b:GetNormalTexture()
    if normal then normal:SetAlpha(0) end
    if b.Bg then b.Bg:SetColorTexture(unpack(mui and { 0, 0, 0, 0 } or ns.UI.FIELD)) end
    local icon = b.Icon or b.icon
    if not mui and icon then -- header symbols stand on their own (like mUI's icon buttons)
        icon:SetTexCoord(unpack(b.FilterIcon and BAG_CROP or CROP))
        ns.AddItemFrame(b, nil, 2)
        ns.InsetItemIcon(b, icon, nil, 2)
    end
    FlatHighlight(b)
    local checked = b.GetCheckedTexture and b:GetCheckedTexture()
    if checked then
        local a = ns.UI.ACCENT
        checked:SetColorTexture(a[1], a[2], a[3], 0.25)
        checked:SetAllPoints()
    end
end

-- Close button: mUI's flat X instead of Blizzard's red one
local function StyleClose(close)
    if not close or close.muiStyled then return end
    close.muiStyled = true
    for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
        local tex = close[get] and close[get](close)
        if tex then tex:SetAlpha(0) end
    end
    -- like mUI's own window close button (ns.UI.IconButton): the X on its own, accent on hover
    close:SetSize(24, 24)
    local icon = ns.UI.Icon(close, "Close", 18, ns.UI.TEXT)
    icon:SetPoint("CENTER")
    ns.HookScript(close, "OnEnter", "OnEnter BagnonSkin.lua:176", function() icon:SetVertexColor(unpack(ns.UI.ACCENT)) end)
    ns.HookScript(close, "OnLeave", "OnLeave BagnonSkin.lua:177", function() icon:SetVertexColor(unpack(ns.UI.TEXT)) end)
end

-- Search field: flat mUI input instead of the tooltip backdrop
local function StyleSearch(box)
    if box.muiStyled or not Styled() then return end
    box.muiStyled = true
    if box.NineSlice then box.NineSlice:SetAlpha(0) end
    local bg = box:CreateTexture(nil, "BACKGROUND", nil, -7)
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.UI.FIELD))
    ns.AddBorder(box)
    box:SetTextInsets(8, 8, 0, 0)
    local font = box:GetFontObject()
    if font then box:SetFont(ns.FontFor(), ns.FontPx(12), "") end
end

-- Walk a Bagnon frame once it shows: header buttons and the close button
local function StyleFrame(frame)
    if not Styled() then return end
    StyleClose(frame.CloseButton)
    local function Walk(parent, depth)
        for _, child in ipairs({ parent:GetChildren() }) do
            if child.IconBorder then
                UpdateItem(child)
            elseif child.Icon and (child.Border or child.FilterIcon) and child:IsObjectType("Button") then
                StyleButton(child) -- header buttons and bag slots
            elseif child:IsObjectType("EditBox") and child.NineSlice then
                StyleSearch(child)
            end
            if depth < 4 then Walk(child, depth + 1) end
        end
    end
    Walk(frame, 1)
end

local function HookClasses(Bagnon)
    local Bag, Search = Bagnon.Bag, Bagnon.SearchBar
    if Bag and rawget(Bag, "Update") then
        ns.Hook("Hook BagnonSkin.lua:216", Bag, "Update", function(self)
            if not Styled() then return end
            StyleButton(self)
            if self.Icon then self.Icon:SetTexCoord(unpack(BAG_CROP)) end
        end)
    end
    -- Header layout (Bagnon/src/frame.lua): no character portrait, roomier spacing, search field
    -- as tall as the buttons. Wrapped once; each wrapper falls back to Bagnon when switched off.
    local F = Bagnon.Frame
    if F and F.PlaceMenuButtons and F.HasOfflineSelector then
        local hasOffline, placeMenu = F.HasOfflineSelector, F.PlaceMenuButtons
        local placeOptions, placeSearch = F.PlaceOptionsToggle, F.PlaceSearchBar
        F.HasOfflineSelector = function(self)
            if Styled() then return false end
            return hasOffline(self)
        end
        F.PlaceMenuButtons = function(self)
            local w, h = placeMenu(self)
            if not Styled() then return w, h end
            for i, button in ipairs(self.MenuButtons) do
                button:ClearAllPoints()
                button:SetPoint("TOPLEFT", self, "TOPLEFT", HEADER_PAD + (i - 1) * HEADER_STEP, -HEADER_PAD)
            end
            return HEADER_STEP * #self.MenuButtons + 4, 22
        end
        if placeOptions then
            F.PlaceOptionsToggle = function(self)
                local w, h = placeOptions(self)
                if Styled() and self.OptionsToggle and self.OptionsToggle:IsShown() then
                    self.OptionsToggle:ClearAllPoints()
                    self.OptionsToggle:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(HEADER_PAD + 24 + 6), -HEADER_PAD)
                end
                return w, h
            end
        end
        if placeSearch then
            F.PlaceSearchBar = function(self)
                placeSearch(self)
                if Styled() then self.SearchBar:SetHeight(22) end
            end
        end
    end
    if Search and rawget(Search, "OnShow") then ns.Hook("Hook BagnonSkin.lua:258", Search, "OnShow", StyleSearch) end
    for _, class in ipairs({ Bagnon.Item, Bagnon.ContainerItem }) do
        if class and rawget(class, "Update") then ns.Hook("Hook BagnonSkin.lua:260", class, "Update", UpdateItem) end
        if class and rawget(class, "UpdateBorder") then ns.Hook("Hook BagnonSkin.lua:261", class, "UpdateBorder", ColorItem) end
    end
end

local function Register(Bagnon)
    Fonts()
    Bagnon.Skins:Register({
        id = SKIN,
        template = "BagnonOnePixelTemplate", -- ships with Bagnon: Center + four 1 px edges
        font = titleFont, fontH = titleFontH,
        x = 1, y = 1, x1 = -1, y1 = -1, margin = 2,
        inset = INSET, -- more room between header, items and footer
        -- after each Bagnon layout: taller frame and the footer lifted by the same amount
        layout = function(bg)
            local frame = bg:GetParent()
            if not (frame and frame.Footer) then return end
            frame:SetHeight(frame:GetHeight() + FOOTER_LIFT)
            frame.Footer:ClearAllPoints()
            frame.Footer:SetPoint("BOTTOMLEFT", INSET, 4 - INSET + FOOTER_LIFT)
            frame.Footer:SetPoint("BOTTOMRIGHT", -INSET, 4 - INSET + FOOTER_LIFT)
        end,
        closeX = -(HEADER_PAD - 2), closeY = -(HEADER_PAD - 2), -- Bagnon adds -2 itself
        load = function(bg)
            Paint(bg)
            local frame = bg:GetParent()
            if frame and not frame.muiRune then
                frame.muiRune = true
                ns.RuneFrame(frame, { target = bg })
            end
            if frame and not frame.muiHooked then
                frame.muiHooked = true
                ns.HookScript(frame, "OnShow", "OnShow BagnonSkin.lua:292", function(self) ns.After("Timer BagnonSkin.lua:292", 0, function() StyleFrame(self) end) end)
            end
            if frame then ns.After("Timer BagnonSkin.lua:294", 0, function() StyleFrame(frame) end) end
        end,
        centerColor = Paint,
        borderColor = Paint,
    })
end

-- Profiles in use: the account-wide one plus the current character's own (if it has one). Bagnon
-- resolves that itself (Bagnon.player.profile): on Forever its profiles are keyed by ruleset
-- ("PvE", "RP-PvP" ...), not by realm name.
local function Profiles(Bagnon)
    local global = Bagnon.sets and Bagnon.sets.global
    local list = { global }
    local own = Bagnon.player and Bagnon.player.profile
    if own and own ~= global then list[#list + 1] = own end
    return list
end

-- mUI profile for Bagnon: set once (Bagnon.sets.muiProfile), afterwards the player's changes stay.
-- One clean grid like mUI's bags: no gaps between bags, newest items first, no sidebar or broker.
local PROFILE_VERSION = 3
local PROFILE = {
    inventory = { bagBreak = 0, reverseSlots = true, sidebar = false, broker = false },
    -- bank: compact (Bagnon's 22 columns run across half the screen), filled slots first
    -- no money line: in Forever it is the Warband (account) money, which has no account bank there
    bank = { bagBreak = 0, reverseSlots = false, sidebar = false, broker = false, columns = 12,
        money = not ns.IS_FOREVER },
    vault = { broker = false },
    guild = { broker = false },
}
local function ApplyProfileOnce(Bagnon, profile)
    for id, values in pairs(PROFILE) do
        local frame = profile[id]
        if type(frame) == "table" then
            for key, value in pairs(values) do frame[key] = value end
        end
    end
end

-- Fixed spots like mUI's windows: inventory bottom right above the micro menu (where mUI's bags
-- are), bank, vault and guild bank where mUI's bank opens (left, 90 px above the chat)
local function Place(profile)
    local margin = ns.Snap(ns.SCREEN_MARGIN)
    local reach = ns.WindowFrameReach() -- the window frame's outer edge sits on the margin
    local inv = profile.inventory
    if type(inv) == "table" then inv.point, inv.x, inv.y = "BOTTOMRIGHT", -margin - reach, margin + 72 + reach end
    local chat = ChatFrame1
    local left, top = chat and chat:GetLeft(), chat and chat:GetTop()
    if not (left and top) then return end
    for _, id in ipairs({ "bank", "vault", "guild" }) do
        local frame = profile[id]
        if type(frame) == "table" then
            frame.point, frame.x, frame.y = "BOTTOMLEFT", ns.Snap(left) + reach, ns.Snap(top + 90) + reach
        end
    end
end

local function Apply(Bagnon, on)
    for _, profile in ipairs(Profiles(Bagnon)) do
        for _, id in ipairs(FRAMES) do
            local frame = profile[id]
            if type(frame) == "table" then
                if on then
                    frame.skin, frame.spacing = SKIN, SPACING
                elseif frame.skin == SKIN then
                    frame.skin = Bagnon.Skins.Default
                    if frame.spacing == SPACING then frame.spacing = 2 end
                end
            end
        end
        if on then
            if (Bagnon.sets.muiProfile or 0) < PROFILE_VERSION then ApplyProfileOnce(Bagnon, profile) end
            Place(profile)
        end
    end
    if on then
        Bagnon.sets.locked = true
        if (Bagnon.sets.muiProfile or 0) < PROFILE_VERSION then
            Bagnon.sets.slotBackground = 1
            Bagnon.sets.muiProfile = PROFILE_VERSION
        end
    end
    if Bagnon.Frames and Bagnon.Frames.Update then Bagnon.Frames:Update() end
end

function ns.ApplyBagnonStyle()
    local Bagnon = _G.Bagnon
    if not (Bagnon and Bagnon.Skins and Bagnon.sets) then return end
    Apply(Bagnon, ns.db.bagnonStyle ~= false)
end

-- Bagnon's inventory window while it is open (the tooltip goes above it, like above mUI's bags)
function ns.BagnonInventory()
    local Bagnon = _G.Bagnon
    local frame = Bagnon and Bagnon.Frames and Bagnon.Frames.Get and Bagnon.Frames:Get("inventory")
    if frame and frame[0] and frame:IsShown() then return frame end
end

local function Setup()
    local Bagnon = _G.Bagnon
    if not (Bagnon and Bagnon.Skins and Bagnon.Skins.Register) then return end
    Register(Bagnon)
    HookClasses(Bagnon)
    -- Bagnon reads its settings on load; ours apply once both are ready
    ns.After("Timer BagnonSkin.lua:396", 1, ns.ApplyBagnonStyle) -- after mUI has placed the chat (bank spot)
end

ns:On("PLAYER_LOGIN", "BagnonSkin.lua:399", function()
    if C_AddOns.IsAddOnLoaded("Bagnon") then Setup() end
end)
