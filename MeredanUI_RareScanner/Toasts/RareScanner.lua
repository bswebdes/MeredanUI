-- RareScanner's alert ("rare found") in the toast look, at the top of the toast column (#125).
-- Only the look and the place change: the button stays RareScanner's own secure button, so
-- "click to target" works as before, also in combat. Nothing of its logic is touched.
-- Placed like the buff button (UnitFrames/BuffHelper.lua): anchored to UIParent at the toast
-- holder's position, re-placed out of combat only (a secure button can't move in combat).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
-- integration: only while RareScanner itself is loaded (OptionalDeps loads it first), else stay asleep
if not C_AddOns.IsAddOnLoaded("RareScanner") then return end
ns.RegisterModule("RareScanner") -- module MeredanUI_RareScanner

local NAME = "RARESCANNER_BUTTON"
-- textures of RareScanner's backdrop (BackdropTemplate): hidden, mUI's frame replaces them
local BACKDROP = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center" }

local button

-- needs mUI's toasts (Toasts module) for the column and the look
local function Enabled() return ns.db and ns.db.toasts ~= false and ns.ModuleLoaded("Toasts") end

-- Own height in UIParent units plus the gap: toasts start below it while it shows
local LootReserve -- below, with the loot bar
local function ReserveHeight()
    local scale = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return button:GetHeight() * scale + ns.Snap(ns.TOAST_GAP) + LootReserve()
end

local function UpdateReserve()
    if not ns.SetToastReserve then return end
    ns.SetToastReserve("rarescanner", (button:IsShown() and Enabled()) and ReserveHeight() or 0)
end

-- RareScanner ignores the UI scale and uses its own ("scale" setting): frame, fonts and X came out
-- bigger than the other toasts. In the toast column it takes the UI's scale, like every toast.
local function MatchScale()
    local ui = UIParent:GetEffectiveScale()
    if math.abs(button:GetScale() - ui) > 0.001 then button:SetScale(ui) end
end

-- Toast size, and below the queue entry and the buff button
local function Place() -- mui:needs Toasts
    if not button or not Enabled() or InCombatLockdown() then return end
    local holder = ns.ToastHolder
    if not (holder and holder:GetLeft()) then return end
    MatchScale()
    button:SetSize(ns.Snap(ns.TOAST_WIDTH), ns.Snap(ns.TOAST_HEIGHT))
    local above = (ns.ToastReserveOf("queue") or 0) + (ns.ToastReserveOf("buff") or 0)
    -- same scale as the holder now: its coordinates fit directly (not anchored to the holder: a
    -- secure button anchored to a frame that moves in combat would block it)
    local x, y = holder:GetLeft(), holder:GetTop() - above
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    -- the 3D miniature sat above the button (off screen at the top of the column): beside it now
    if button.ModelView then
        button.ModelView:ClearAllPoints()
        button.ModelView:SetPoint("TOPLEFT", button, "TOPRIGHT", ns.Snap(8), 0)
    end
end

-- Kind of find (rare, treasure, event) as the toast's icon: RareScanner's own vignette atlas
local function UpdateIcon()
    local icon = button.muiIcon
    if not icon then return end
    local atlas = button.atlasName
    if type(atlas) == "string" and C_Texture.GetAtlasInfo(atlas) then
        icon.tex:SetAtlas(atlas)
    else
        icon.tex:SetAtlas("VignetteKill")
    end
end

-- Built like a toast (Toasts/Toasts.lua): icon left, title in Cinzel at the top, the text below it,
-- the close X top right, shown while hovered (like the toasts; right-click closes as well)
local function Style() -- mui:needs Toasts
    local UI = ns.UI
    MatchScale() -- sizes below are toast sizes in UI units
    local U = ns.Snap
    local normal = button:GetNormalTexture()
    if normal then normal:SetAlpha(0) end -- parchment
    for _, key in ipairs(BACKDROP) do
        if button[key] then button[key]:SetAlpha(0) end
    end
    for _, region in ipairs({ button:GetRegions() }) do
        if region:IsObjectType("Texture") and region:GetDrawLayer() == "BORDER" then
            region:SetAlpha(0) -- title band
        elseif region:IsObjectType("FontString") and region ~= button.Title and region ~= button.Description_text then
            region:SetAlpha(0) -- RareScanner's tiny extra line under the band
        end
    end
    local bg = button:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    -- one frame around the alert and its loot strip (two frames made a thick seam between them):
    -- drawn on its own layer that reaches down over the strip while it shows (UpdateLootPanel)
    local frame = CreateFrame("Frame", nil, button)
    frame:SetPoint("TOPLEFT")
    frame:SetPoint("BOTTOMRIGHT")
    frame:EnableMouse(false)
    frame:SetFrameLevel(button:GetFrameLevel() + 20) -- above the strip's background; clicks pass
    ns.RuneFrame(frame, { small = true })
    button.muiFrame = frame
    -- hover: a soft accent glow from the left (it's a button: click targets the rare) instead of
    -- RareScanner's light grey backdrop edge, which it sets on enter and we keep invisible
    local glow = button:CreateTexture(nil, "BACKGROUND", nil, -7)
    glow:SetAllPoints()
    glow:SetColorTexture(1, 1, 1, 1)
    local a = UI.ACCENT
    glow:SetGradient("HORIZONTAL", CreateColor(a[1], a[2], a[3], 0.30), CreateColor(a[1], a[2], a[3], 0.04))
    glow:Hide()
    -- the X and the bell (stop / resume alerts for this one) only while hovered
    local HOVER_ONLY = { "CloseButton", "FilterEntityButton", "UnFilterEntityButton" }
    local function ShowClose(on)
        for _, key in ipairs(HOVER_ONLY) do
            if button[key] then button[key]:SetAlpha(on and 1 or 0) end
        end
    end
    ns.HookScript(button, "OnEnter", "OnEnter RareScanner.lua:118", function(self)
        glow:Show()
        ShowClose(true)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0, 0, 0, 0) end
    end)
    local function Leave()
        if button:IsMouseOver() then return end -- moved onto the X or another child
        glow:Hide()
        ShowClose(false)
    end
    for _, key in ipairs(HOVER_ONLY) do
        if button[key] then ns.HookScript(button[key], "OnLeave", "OnLeave RareScanner.lua:129", Leave) end
    end
    ns.HookScript(button, "OnLeave", "OnLeave RareScanner.lua:131", function(self)
        Leave()
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0, 0, 0, 0) end
    end)

    local size = ns.Snap(ns.TOAST_HEIGHT - 8)
    local icon = CreateFrame("Frame", nil, button)
    icon:SetSize(U(size), U(size))
    icon:SetPoint("TOPLEFT", U(4), -U(4))
    ns.AddSlotBackground(icon)
    ns.AddItemFrame(icon, nil, 2)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetPoint("TOPLEFT", U(4), -U(4))
    icon.tex:SetPoint("BOTTOMRIGHT", -U(4), U(4))
    button.muiIcon = icon

    if button.CloseButton then
        if ns.SkinKit then ns.SkinKit.IconButton(button.CloseButton, "Close", 16) end
        button.CloseButton:ClearAllPoints()
        button.CloseButton:SetSize(U(18), U(18))
        button.CloseButton:SetPoint("TOPRIGHT", -U(4), -U(4))
        button.CloseButton:SetAlpha(0)
    end
    -- filter / unfilter: RareScanner's red stop and green go signs become mUI's bell (crossed out =
    -- stop alerting this one, plain = alert again), left of the X; the text stays in its tooltip
    for key, iconName in pairs({ FilterEntityButton = "BellOff", UnFilterEntityButton = "Bell" }) do
        local b = button[key]
        if b then
            if ns.SkinKit then ns.SkinKit.IconButton(b, iconName, 14) end -- also fades its sign textures
            b:ClearAllPoints()
            b:SetSize(U(18), U(18))
            b:SetPoint("RIGHT", button.CloseButton or button, "LEFT", -U(2), 0)
            b:SetAlpha(0)
        end
    end

    -- the rare's or treasure's name leads (white, larger); RareScanner's hint ("Not targetable",
    -- "Click to target") follows small and muted
    local title = button.Title
    if title then
        title:SetFont(ns.STYLE.font, ns.FontPx(13), "")
        title:SetShadowOffset(1, -1)
        title:SetShadowColor(0, 0, 0, 1)
        title:SetTextColor(unpack(UI.TEXT))
        title:SetJustifyH("LEFT")
        title:SetNonSpaceWrap(false)
        title:SetWordWrap(false)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", icon, "TOPRIGHT", U(8), -1)
        title:SetPoint("RIGHT", button, "RIGHT", -U(44), 0)
    end
    local text = button.Description_text
    if text then
        ns.StyleToastText(text)
        text:SetFont(ns.STYLE.font, ns.FontPx(10), "")
        text:SetTextColor(unpack(UI.MUTED))
        text:SetMaxLines(1)
        text:ClearAllPoints()
        text:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", U(8), 1)
        text:SetPoint("RIGHT", button, "RIGHT", -U(8), 0)
    end
end

-- Loot bar docked under the alert: a strip in the toast look (same panel and frame), the alert's
-- width, RareScanner's item frames inside it edge to edge with mUI's item frame (quality colour from
-- Uncommon). RareScanner positions the frames by their own width, so only their size changes; the
-- frame and icon sit on a box at UIParent's effective scale (the alert has its own, see MatchScale).
local LOOT_PAD = 6 -- UI units: panel edge to the icons
local ITEM_GAP, ITEM_PAD, MAX_PITCH = 3, 1, 30 -- between icons, icon inside its frame, largest icon
local lootPanel

local function LootRatio(frame) return frame:GetEffectiveScale() / UIParent:GetEffectiveScale() end

-- RareScanner's "items per row" setting (read only)
local function LootPerRow()
    local profile = _G.RareScanner and _G.RareScanner.db and _G.RareScanner.db.profile
    local n = profile and profile.loot and profile.loot.numItemsPerRow
    return (type(n) == "number" and n >= 1) and math.floor(n) or 10
end

-- one icon's share of the row in UI units: the row fills the panel from edge to edge
-- (a full row ends with a gap, so the room counts one gap more); also what is left over on the right
local function LootPitch()
    local room = ns.Snap(ns.TOAST_WIDTH) - 2 * ns.Snap(LOOT_PAD) + ns.Snap(ITEM_GAP)
    local pitch = math.min(math.floor(room / LootPerRow()), MAX_PITCH)
    return pitch, room - pitch * LootPerRow()
end

local function LootActive()
    local bar = button and button.LootBar
    local pool = bar and bar.itemFramesPool
    return bar and pool and bar:IsShown() and pool:GetNumActive() > 0
end

function LootReserve()
    if not (LootActive() and lootPanel) then return 0 end
    return lootPanel:GetHeight() * LootRatio(lootPanel)
end

-- the strip follows the bar: shown with it, as many rows high as it holds
-- the shared frame (Style) reaches over the strip while it shows
local function FrameTo(bottom)
    local frame = button and button.muiFrame
    if not frame then return end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", button, "TOPLEFT")
    frame:SetPoint("BOTTOMRIGHT", bottom, "BOTTOMRIGHT")
end

local function UpdateLootPanel()
    if not lootPanel then return end
    if not LootActive() then
        FrameTo(button)
        return lootPanel:Hide()
    end
    FrameTo(lootPanel)
    local bar = button.LootBar
    local ratio = LootRatio(lootPanel)
    local rows = math.ceil(bar.itemFramesPool:GetNumActive() / LootPerRow())
    local pitch, rest = LootPitch()
    lootPanel:SetHeight((rows * pitch - ns.Snap(ITEM_GAP) + 2 * ns.Snap(LOOT_PAD)) / ratio)
    bar:ClearAllPoints()
    -- the rounding rest split left and right; with capped (large) icons the row starts left
    local left = ns.Snap(LOOT_PAD) + (rest < LootPerRow() and math.floor(rest / 2) or 0)
    bar:SetPoint("TOPLEFT", lootPanel, "TOPLEFT", left / ratio, -ns.Snap(LOOT_PAD) / ratio)
    bar:SetHeight(rows * pitch / ratio)
    lootPanel:Show()
end

local function SizeLootItem(frame)
    local ratio = LootRatio(frame)
    local pitch = LootPitch()
    frame:SetSize(pitch / ratio, pitch / ratio)
    local box = frame.muiBox
    if not box then
        box = CreateFrame("Frame", nil, frame)
        box.edges = ns.AddItemFrame(box, nil, ITEM_PAD)
        frame.muiBox = box
        frame.Icon:ClearAllPoints()
        ns.InsetItemIcon(box, frame.Icon, nil, ITEM_PAD)
        frame.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    local size = pitch - ns.Snap(ITEM_GAP)
    box:SetScale(1 / ratio)
    box:SetSize(size, size)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
end

local function AfterAddItem(frame, itemID)
    local r, g, b, a = unpack(ns.ITEM_EDGE)
    local quality = itemID and C_Item.GetItemQualityByID(itemID)
    if quality and quality >= Enum.ItemQuality.Uncommon then
        local qr, qg, qb = C_Item.GetItemQualityColor(quality)
        if qr then r, g, b, a = qr, qg, qb, 1 end
    end
    for _, edge in ipairs(frame.muiBox.edges) do edge:SetVertexColor(r, g, b, a) end
    -- RareScanner sizes the bar for 20 px rows and hangs it centred 3 px below: into our strip
    UpdateLootPanel()
    UpdateReserve()
end

local function BuildLootPanel()
    local bar = button.LootBar
    if not bar or lootPanel then return end
    lootPanel = CreateFrame("Frame", nil, button)
    lootPanel:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, 0)
    lootPanel:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, 0)
    lootPanel:SetFrameLevel(math.max(bar:GetFrameLevel() - 1, 0))
    local bg = lootPanel:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    -- a fine line between the alert and its loot (the frame around both is the alert's)
    local m = ns.Material()
    local line = lootPanel:CreateTexture(nil, "BORDER")
    line:SetColorTexture(m.dark[1], m.dark[2], m.dark[3], 1)
    line:SetHeight(ns.PixelSize())
    line:SetPoint("TOPLEFT", ns.Snap(LOOT_PAD), 0)
    line:SetPoint("TOPRIGHT", -ns.Snap(LOOT_PAD), 0)
    lootPanel:Hide()
    ns.HookScript(bar, "OnShow", "OnShow RareScanner.lua:311", function() UpdateLootPanel(); UpdateReserve() end)
    ns.HookScript(bar, "OnHide", "OnHide RareScanner.lua:312", function() UpdateLootPanel(); UpdateReserve() end)
end

local function SkinLootBar()
    local pool = button.LootBar and button.LootBar.itemFramesPool
    if not (pool and pool.Acquire) then return end
    -- RareScanner calls AddItem right after Acquire: the frame has our size by then
    ns.Hook("Hook RareScanner.lua:319", pool, "Acquire", function(p)
        for frame in p:EnumerateActive() do
            if not frame.muiLoot and frame.AddItem then
                frame.muiLoot = true
                ns.Hook("Hook RareScanner.lua:323", frame, "AddItem", function(...) pcall(AfterAddItem, ...) end)
            end
            pcall(SizeLootItem, frame)
        end
    end)
    ns.Hook("Hook RareScanner.lua:328", pool, "ReleaseAll", function() UpdateLootPanel(); UpdateReserve() end)
    BuildLootPanel()
end

local function Setup()
    button = _G[NAME]
    if not button or button.muiToast then return end
    if InCombatLockdown() then return ns.AfterCombat(Setup) end
    button.muiToast = true
    Style()
    pcall(SkinLootBar)
    ns.HookScript(button, "OnShow", "OnShow RareScanner.lua:339", function()
        UpdateIcon()
        Place() -- RareScanner may have set its own place again (out of combat only)
        UpdateReserve()
    end)
    ns.HookScript(button, "OnHide", "OnHide RareScanner.lua:344", UpdateReserve)
    -- RareScanner restores its saved place at PLAYER_LOGIN; ours comes after it
    ns.After("Timer RareScanner.lua:346", 1, Place)
    if ns.OnToastReserve then ns.OnToastReserve(Place) end
    if ns.ToastHolder then ns.Hook("Hook RareScanner.lua:348", ns.ToastHolder, "SetPoint", Place) end
    ns:On("PLAYER_REGEN_ENABLED", "RareScanner.lua:349", Place)
    ns:On("UI_SCALE_CHANGED", "RareScanner.lua:350", function() ns.After("Timer RareScanner.lua:350", 0, Place) end)
    UpdateReserve()
end

ns:On("PLAYER_LOGIN", "RareScanner.lua:354", function()
    if not Enabled() then return end
    if C_AddOns.IsAddOnLoaded("RareScanner") then
        Setup()
    else
        EventUtil.ContinueOnAddOnLoaded("RareScanner", Setup)
    end
end)
