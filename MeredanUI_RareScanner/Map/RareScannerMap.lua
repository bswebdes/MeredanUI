-- RareScanner's rares, treasures and events on mUI's world map. RareScanner draws on Blizzard's
-- WorldMapFrame through its own little map layer (RSWorldMap: pin pools, map id, scale), which mUI
-- replaces with its own canvas (Map/WorldMap.lua). Its pins don't fit Blizzard's map canvas system,
-- so a host with the same functions as RSWorldMap sits on mUI's canvas, and a second instance of
-- RareScanner's own data provider (RareScannerDataProviderMixin) fills it: data, filters, icons and
-- tooltips stay RareScanner's. Only these pins get their place and size from mUI's canvas. Its route
-- lines and map buttons stay on Blizzard's map. Nothing of RareScanner itself is changed.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not C_AddOns.IsAddOnLoaded("RareScanner") then return end -- mui:optional (module guard in Toasts/RareScanner.lua)

local canvas, provider
local host = { pinPools = {}, pinTemplateTypes = {}, dataProviders = {} }

-- Size: like RareScanner (RSPinMixin:UpdateScale), with mUI's canvas scale and zoom
local function PinScale(pin)
    if pin.startScale and pin.endScale and canvas.GetCanvasScale then
        local zoom = canvas.GetCanvasZoomPercent and canvas:GetCanvasZoomPercent() or 0
        return (1 / canvas:GetCanvasScale()) * Lerp(pin.startScale, pin.endScale, Saturate((pin.scaleFactor or 1) * zoom))
    end
    return 1
end

local function Place(pin)
    if not (pin.x and pin.y) then return end
    local frame = host.mapFrame
    local scale = pin:GetScale()
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", frame, "TOPLEFT", frame:GetWidth() * pin.x / scale, -frame:GetHeight() * pin.y / scale)
end

-- a new pin: map, size and place from our host (instance methods, these pins only)
local function Adopt(pin)
    pin.GetMap = function() return host end
    pin.UpdateScale = function(self)
        if not (self.x and self.y) then return end
        self:SetScale(PinScale(self))
        Place(self)
    end
    pin.ApplyCurrentPosition = Place
end

-- RSWorldMap's functions, on mUI's canvas ------------------------------------------------------
local function OnPinReleased(_, pin) pin:OnReleased() end

function host:GetMapFrame() return self.mapFrame end
function host:GetMapID() return canvas and canvas:GetMapID() or MapUtil.GetDisplayableMapForPlayer() end
function host:GetPinTemplateType(template)
    local kind = self.pinTemplateTypes[template]
    if not kind then
        local info = C_XMLUtil.GetTemplateInfo(template)
        kind = info and info.type or "FRAME"
        self.pinTemplateTypes[template] = kind
    end
    return kind
end
function host:AcquirePin(template, ...)
    if not template then return end
    if not self.pinPools[template] then
        self.pinPools[template] = CreateFramePool(self:GetPinTemplateType(template), self.mapFrame, template, OnPinReleased)
    end
    local pin, isNew = self.pinPools[template]:Acquire()
    if isNew then
        Adopt(pin)
        pin:OnLoad()
    end
    pin:OnAcquired(...)
    pin.pinTemplate = template
    pin:SetFrameStrata(canvas:GetFrameStrata()) -- RareScanner raises them to HIGH (above other windows)
    pin:Show()
    return pin
end
function host:RemoveAllPinsByTemplate(template)
    if self.pinPools[template] then self.pinPools[template]:ReleaseAll() end
end
function host:RemovePin(pin)
    if pin.pinTemplate and self.pinPools[pin.pinTemplate] then self.pinPools[pin.pinTemplate]:Release(pin) end
end
function host:EnumeratePinsByTemplate(template)
    if self.pinPools[template] then return self.pinPools[template]:EnumerateActive() end
    return nop
end
function host:GetNumActivePinsByTemplate(template)
    return self.pinPools[template] and self.pinPools[template]:GetNumActive() or 0
end
function host:RefreshAllDataProviders(fromOnShow)
    for p in pairs(self.dataProviders) do p:RefreshAllData(fromOnShow) end
end
function host:TriggerEvent(name, ...)
    for p in pairs(self.dataProviders) do
        if p[name] then p[name](p, ...) end
    end
end

local function UpdateAllScales()
    for _, pool in pairs(host.pinPools) do
        for pin in pool:EnumerateActive() do pin:UpdateScale() end
    end
end

local function Shown() return ns.db.rsMapIcons ~= false end -- toggle button on the map (default on)

local function Call(method, ...)
    if provider and provider[method] then
        local ok, err = pcall(provider[method], provider, ...)
        if not ok and DevLog then DevLog("MeredanUI", "RareScanner map " .. method .. ": " .. tostring(err)) end
        -- developer log only: how many icons RareScanner put on this map
        if ok and DevLog and (method == "OnShow" or method == "OnMapChanged") then
            DevLog("MeredanUI", ("RareScanner map %s: map %s, %d icons, %d groups"):format(method, tostring(host:GetMapID()),
                host:GetNumActivePinsByTemplate("RSEntityPinTemplate"), host:GetNumActivePinsByTemplate("RSGroupPinTemplate")))
        end
    end
end

local function Attach(map)
    if canvas or not (map and map.GetCanvas and RareScannerDataProviderMixin) then return end
    canvas = map
    local child = canvas:GetCanvas()
    host.mapFrame = CreateFrame("Frame", nil, child)
    host.mapFrame:SetAllPoints(child)
    -- above the map's layers (revealed areas, Map/MapExtras.lua) like Blizzard's own pins, below the buttons
    host.mapFrame:SetFrameLevel(2100)
    provider = CreateFromMixins(RareScannerDataProviderMixin)
    provider.GetMap = function() return host end
    host.dataProviders[provider] = true
    Call("OnAdded", host)
    -- the map's life: shown, hidden, another map, zoom
    ns.HookScript(canvas, "OnShow", "OnShow RareScannerMap.lua:128", function() Call("OnShow") end)
    ns.HookScript(canvas, "OnHide", "OnHide RareScannerMap.lua:129", function() Call("OnHide") end)
    if type(canvas.OnMapChanged) == "function" then
        ns.Hook("Hook RareScannerMap.lua:131", canvas, "OnMapChanged", function() Call("OnMapChanged") end)
    end
    for _, method in ipairs({ "OnCanvasScaleChanged", "OnCanvasSizeChanged" }) do
        if type(canvas[method]) == "function" then ns.Hook("Hook RareScannerMap.lua:134", canvas, method, UpdateAllScales) end
    end
    if canvas:IsVisible() then Call("OnShow") Call("OnMapChanged") end
    host.mapFrame:SetShown(Shown())
    -- toggle in the map's top left corner, like Questie's (Map/WorldMap.lua)
    if ns.AddMapButton then
        ns.AddMapButton({
            icon = "Interface\\AddOns\\RareScanner\\Media\\Icons\\OriginalSkull", title = "RareScanner",
            isOn = Shown,
            toggle = function()
                if Shown() then ns.db.rsMapIcons = false else ns.db.rsMapIcons = nil end
                host.mapFrame:SetShown(Shown())
            end,
        })
    end
end

-- RareScanner's tooltips in the mUI tooltip look (Tooltip module). RareScanner brings its own renamed
-- copy of LibQTip ("LibQTip-1.0RS"); its tooltip keys start with "Rs".
-- Inside: separators as mUI's divider (thin bronze line, diamond in the middle) instead of the yellow
-- line; item icons cropped (no glossy Blizzard edge), like mUI's flat icons. Fonts already are mUI's
-- (GameTooltipText / GameTooltipHeaderText).
-- divider like mUI's tooltip (Tooltip.lua, B14): material line fading out to both ends, a small gem in
-- the middle; RareScanner's yellow line itself goes transparent
local SEPARATOR_HEIGHT = 9 -- with LibQTip's 3px line gap: 7px above and below the divider
local function StyleSeparator(tooltip)
    local line = tooltip.lines and tooltip.lines[#tooltip.lines]
    if not line then return end
    if line.SetBackdropColor then line:SetBackdropColor(0, 0, 0, 0) end
    tooltip.muiGems = tooltip.muiGems or {}
    tooltip.muiGemCount = (tooltip.muiGemCount or 0) + 1
    local d = tooltip.muiGems[tooltip.muiGemCount]
    if not d then
        d = {}
        local br, bg, bb = unpack(ns.BRONZE)
        for k = 1, 2 do
            local t = tooltip:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(br, bg, bb, 0.6)
            t:SetHeight(ns.PixelSize())
            d[k] = t
        end
        d.gem = ns.UI.Diamond(tooltip, 5)
        tooltip.muiGems[tooltip.muiGemCount] = d
    end
    d[1]:ClearAllPoints()
    d[1]:SetPoint("LEFT", tooltip, "LEFT", ns.Snap(12), 0)
    d[1]:SetPoint("RIGHT", tooltip, "CENTER", -ns.Snap(9), 0)
    d[1]:SetPoint("TOP", line, "CENTER", 0, 0)
    d[2]:ClearAllPoints()
    d[2]:SetPoint("LEFT", tooltip, "CENTER", ns.Snap(9), 0)
    d[2]:SetPoint("RIGHT", tooltip, "RIGHT", -ns.Snap(12), 0)
    d[2]:SetPoint("TOP", line, "CENTER", 0, 0)
    d.gem:ClearAllPoints()
    d.gem:SetPoint("CENTER", d[1], "RIGHT", ns.Snap(9), 0)
    d[1]:Show() d[2]:Show() d.gem:Show()
end

local function ClearGems(tooltip)
    tooltip.muiGemCount = 0
    for _, d in ipairs(tooltip.muiGems or {}) do d[1]:Hide() d[2]:Hide() d.gem:Hide() end
end

-- RareScanner's own backdrop (thin golden edge) goes transparent: mUI's frame is around it
local function ClearBackdrop(tooltip)
    if tooltip.SetBackdropBorderColor then tooltip:SetBackdropBorderColor(0, 0, 0, 0) end
    if tooltip.SetBackdropColor then tooltip:SetBackdropColor(0, 0, 0, 0) end
    if tooltip.NineSlice then tooltip.NineSlice:SetAlpha(0) end
end

-- Item icons in mUI's item frame, like bag slots. RareScanner's icons are text ("|T<file>:24|t") in a
-- cell that is only 20 wide, so the icon overflows the cell and nothing can be anchored to it reliably.
-- So the text icon goes invisible (the cell keeps its size from it) and a real icon with the item frame
-- sits on the cell instead. Hooked in the cell setup of RareScanner's LibQTip copy: it runs for every
-- cell, also reused ones, and turns the overlay off again when a cell holds text.
local ICON_PATTERN = "^|T(%d+):(%d+)|t$"
local ICON_PAD = 2 -- UI units: dark band, like other small mUI icons (toasts, loss of control)

local function IconOverlay(cell)
    local holder = cell.muiIcon
    if holder then return holder end
    holder = CreateFrame("Frame", nil, cell)
    holder.icon = holder:CreateTexture(nil, "ARTWORK")
    holder.icon:SetAllPoints()
    holder.edges = ns.AddItemFrame(holder, nil, ICON_PAD)
    ns.InsetItemIcon(holder, holder.icon, nil, ICON_PAD)
    holder.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cell.muiIcon = holder
    return holder
end

local function EdgeColor(holder, r, g, b, a)
    for _, edge in ipairs(holder.edges) do edge:SetVertexColor(r, g, b, a) end
end

local function SetupIconCell(cell, _, value)
    local file, size
    if type(value) == "string" then file, size = value:match(ICON_PATTERN) end
    local holder = cell.muiIcon
    if not file then
        if holder then holder:Hide() end
        if cell.fontString then cell.fontString:SetAlpha(1) end
        return
    end
    holder = IconOverlay(cell)
    -- LibQTip scales its tooltips by UIParent's scale once more. mUI's pixel lines are measured for
    -- UIParent, so the overlay gets UIParent's effective scale back: crisp 1px edges, same size
    local ratio = cell:GetEffectiveScale() / UIParent:GetEffectiveScale()
    holder:SetScale(1 / ratio)
    local side = ns.Snap(tonumber(size) * ratio)
    holder:SetFrameLevel(cell:GetFrameLevel() + 1)
    holder:SetSize(side, side)
    holder:ClearAllPoints()
    holder:SetPoint("LEFT", cell, "LEFT", 0, 0) -- where the text icon started: in line with the text above
    holder.icon:SetTexture(tonumber(file))
    EdgeColor(holder, unpack(ns.ITEM_EDGE)) -- quality follows once the item is known (SetCellScript)
    holder:Show()
    cell.fontString:SetAlpha(0)
end

-- RareScanner hands the item over with the cell's OnEnter script (arg[1] = item ID): its quality
-- colours the frame from Uncommon up, like the bags
local function ColorIconCell(tooltip, lineNum, colNum, script, _, arg)
    if script ~= "OnEnter" or type(arg) ~= "table" then return end
    local line = tooltip.lines and tooltip.lines[lineNum]
    local cell = line and line.cells and line.cells[colNum]
    local holder = cell and cell.muiIcon
    local itemID = tonumber(arg[1])
    if not (holder and holder:IsShown() and itemID) then return end
    local quality = C_Item.GetItemQualityByID(itemID)
    if quality and quality >= Enum.ItemQuality.Uncommon then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        if r then EdgeColor(holder, r, g, b, 1) end
    end
end

local function SkinTooltips()
    local qtip = LibStub and LibStub("LibQTip-1.0RS", true)
    if not (qtip and type(qtip.Acquire) == "function") then return end
    if qtip.LabelPrototype and type(qtip.LabelPrototype.SetupCell) == "function" then
        ns.Hook("Hook RareScannerMap.lua:273", qtip.LabelPrototype, "SetupCell", function(...) pcall(SetupIconCell, ...) end)
    end
    ns.Hook("Hook RareScannerMap.lua:275", qtip, "Acquire", function(lib, key)
        if type(key) ~= "string" or not key:find("^Rs") then return end
        local tooltip = lib.activeTooltips and lib.activeTooltips[key]
        if not tooltip then return end
        if ns.SkinTooltip then pcall(ns.SkinTooltip, tooltip) end
        pcall(ClearBackdrop, tooltip)
        if not tooltip.muiInnerHooked then
            tooltip.muiInnerHooked = true
            -- RareScanner's separators are 1 high with only LibQTip's 3px line gap around them: mUI's
            -- divider looked squeezed. A taller (invisible) separator line gives it room, like the
            -- divider in mUI's own tooltip; the divider stays centred on it
            local addSeparator = tooltip.AddSeparator
            tooltip.AddSeparator = function(self, height, ...)
                local l, c = addSeparator(self, math.max(height or 1, SEPARATOR_HEIGHT), ...)
                pcall(StyleSeparator, self)
                return l, c
            end
            ns.Hook("Hook RareScannerMap.lua:292", tooltip, "SetCellScript", function(...) pcall(ColorIconCell, ...) end)
            ns.Hook("Hook RareScannerMap.lua:293", tooltip, "Clear", ClearGems)
            -- LibQTip forbids HookScript on its tooltips: hook the Show/Hide methods instead
            ns.Hook("Hook RareScannerMap.lua:295", tooltip, "Show", function(self) pcall(ClearBackdrop, self) end)
            ns.Hook("Hook RareScannerMap.lua:296", tooltip, "Hide", ClearGems)
        end
    end)
end

-- RareScanner's plain game tooltips (minimap and map pins, alert buttons, loot items) only get text, so
-- Blizzard's backdrop hook never dresses them and its golden border stays: dress them like mUI's
-- tooltips, again on every show (the template brings its border back)
local RS_GAME_TOOLTIPS = { "RSGameTooltip", "StopTooltip", "GoTooltip", "LootBarToolTip", "LootBarToolTipComp1",
    "LootBarToolTipComp2", "RSMapItemToolTip", "RSMapItemToolTipComp1", "RSMapItemToolTipComp2", "RSMapInfoToolTip" }

local function SkinGameTooltips()
    if not ns.SkinTooltip then return end -- Tooltip module off: Blizzard's look everywhere
    for _, name in ipairs(RS_GAME_TOOLTIPS) do
        local tooltip = _G[name]
        if tooltip and not tooltip.muiRSHooked then
            tooltip.muiRSHooked = true
            pcall(ns.SkinTooltip, tooltip)
            ns.HookScript(tooltip, "OnShow", "OnShow RareScannerMap.lua:314", function(self) pcall(ns.SkinTooltip, self) end)
        end
    end
end

-- the alert's stop/go tooltips are only created on the first hover: dress them right then
local function HookAlertTooltips()
    local alert = _G.RARESCANNER_BUTTON
    if not alert then return end
    for _, key in ipairs({ "FilterEntityButton", "UnFilterEntityButton" }) do
        local child = alert[key]
        if child then ns.HookScript(child, "OnEnter", "OnEnter RareScannerMap.lua:325", function() pcall(SkinGameTooltips) end) end
    end
end

-- mUI's map canvas is built the first time the map opens (Map/WorldMap.lua calls AttachHBDPins)
ns:On("PLAYER_LOGIN", "RareScannerMap.lua:330", function()
    pcall(SkinTooltips)
    pcall(SkinGameTooltips)
    pcall(HookAlertTooltips)
    if ns.AttachHBDPins then
        ns.Hook("Hook RareScannerMap.lua:335", ns, "AttachHBDPins", function(map) pcall(Attach, map) end)
    end
    if ns.ModuleLoaded("Map") then -- map already built (Map module, MeredanUIMapCanvas)
        local existing = _G.MeredanUIMapCanvas
        if existing then pcall(Attach, existing) end
    end
end)
