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
    canvas:HookScript("OnShow", function() Call("OnShow") end)
    canvas:HookScript("OnHide", function() Call("OnHide") end)
    if type(canvas.OnMapChanged) == "function" then
        hooksecurefunc(canvas, "OnMapChanged", function() Call("OnMapChanged") end)
    end
    for _, method in ipairs({ "OnCanvasScaleChanged", "OnCanvasSizeChanged" }) do
        if type(canvas[method]) == "function" then hooksecurefunc(canvas, method, UpdateAllScales) end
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

-- mUI item frame around an icon cell (the icon itself is a text texture and can't be framed): a frame
-- on top of the cell, centred on the icon, like the bag slots; hidden when the cell holds text again
local ICON_FRAMES = false -- off: the frame sat in the wrong place (06.12.), to be redone
local function FrameIcon(cell, size)
    local frame = cell.muiItemFrame
    if not ICON_FRAMES then size = nil end
    if not size then
        if frame then frame:Hide() end
        return
    end
    if not frame then
        frame = CreateFrame("Frame", nil, cell)
        frame.edges = ns.AddItemFrame(frame, nil, 1)
        cell.muiItemFrame = frame
    end
    frame:SetFrameLevel(cell:GetFrameLevel() + 2)
    frame:SetSize(size + 2, size + 2)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", cell.fontString, "LEFT", size / 2, 0)
    local m = ns.Material()
    for _, e in ipairs(frame.edges or {}) do e:SetVertexColor(m.item[1], m.item[2], m.item[3], 1) end
    frame:Show()
end

local function ColorIcon(cell, itemID)
    local frame = cell.muiItemFrame
    if not (frame and frame:IsShown() and itemID) then return end
    local quality = C_Item.GetItemQualityByID(itemID)
    local color = quality and quality >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then
        for _, e in ipairs(frame.edges or {}) do e:SetVertexColor(color.r, color.g, color.b, 1) end
    end
end

local function SkinTooltips()
    local qtip = LibStub and LibStub("LibQTip-1.0RS", true)
    if not (qtip and type(qtip.Acquire) == "function") then return end
    hooksecurefunc(qtip, "Acquire", function(lib, key)
        if type(key) ~= "string" or not key:find("^Rs") then return end
        local tooltip = lib.activeTooltips and lib.activeTooltips[key]
        if not tooltip then return end
        if ns.SkinTooltip then pcall(ns.SkinTooltip, tooltip) end
        pcall(ClearBackdrop, tooltip)
        if not tooltip.muiInnerHooked then
            tooltip.muiInnerHooked = true
            hooksecurefunc(tooltip, "AddSeparator", function(self) pcall(StyleSeparator, self) end)
            -- item icons: cropped before RareScanner hands them over (LibQTip lays cells out again
            -- from the stored value, so changing the text afterwards doesn't last)
            local setCell = tooltip.SetCell
            tooltip.SetCell = function(self, lineNum, colNum, value, ...)
                local size = type(value) == "string" and tonumber(value:match("^|T%d+:(%d+)|t$"))
                if size then
                    value = value:gsub("|T(%d+):(%d+)|t", "|T%1:%2:%2:0:0:64:64:6:58:6:58|t")
                end
                local l, c = setCell(self, lineNum, colNum, value, ...)
                local line = self.lines and self.lines[l or lineNum]
                local cell = line and line.cells and line.cells[c or colNum]
                if cell then pcall(FrameIcon, cell, size) end
                return l, c
            end
            -- the item behind an icon (RareScanner's OnEnter data): its quality colours the frame
            local setScript = tooltip.SetCellScript
            tooltip.SetCellScript = function(self, lineNum, colNum, script, func, arg, ...)
                local line = self.lines and self.lines[lineNum]
                local cell = line and line.cells and line.cells[colNum]
                if cell and script == "OnEnter" and type(arg) == "table" then pcall(ColorIcon, cell, tonumber(arg[1])) end
                return setScript(self, lineNum, colNum, script, func, arg, ...)
            end
            hooksecurefunc(tooltip, "Clear", ClearGems)
            -- LibQTip forbids HookScript on its tooltips: hook the Show/Hide methods instead
            hooksecurefunc(tooltip, "Show", function(self) pcall(ClearBackdrop, self) end)
            hooksecurefunc(tooltip, "Hide", ClearGems)
        end
    end)
end

-- mUI's map canvas is built the first time the map opens (Map/WorldMap.lua calls AttachHBDPins)
ns:On("PLAYER_LOGIN", function()
    pcall(SkinTooltips)
    if ns.AttachHBDPins then
        hooksecurefunc(ns, "AttachHBDPins", function(map) pcall(Attach, map) end)
    end
    if ns.ModuleLoaded("Map") then -- map already built (Map module, MeredanUIMapCanvas)
        local existing = _G.MeredanUIMapCanvas
        if existing then pcall(Attach, existing) end
    end
end)
