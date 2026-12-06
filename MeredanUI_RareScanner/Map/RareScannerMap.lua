-- RareScanner's rares, treasures and events on mUI's world map. RareScanner draws on Blizzard's
-- WorldMapFrame through its own map layer, which mUI replaces with its own canvas (Map/WorldMap.lua).
-- So a second instance of RareScanner's own data provider (RareScannerDataProviderMixin) is added to
-- mUI's canvas: its data, filters, icons and tooltips stay RareScanner's. Only the pins on mUI's map
-- get their place and size from mUI's canvas (RareScanner's own pins measure Blizzard's map). Its
-- route lines and map buttons stay on Blizzard's map. Nothing of RareScanner itself is changed.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not C_AddOns.IsAddOnLoaded("RareScanner") then return end -- mui:optional (module guard in Toasts/RareScanner.lua)

local TEMPLATES = { "RSEntityPinTemplate", "RSGroupPinTemplate", "RSGuideTemplate", "RSOverlayTemplate" }
local canvas, provider

-- Size: like RareScanner (RSPinMixin:UpdateScale), but with mUI's canvas scale and zoom
local function PinScale(pin)
    if pin.startScale and pin.endScale and canvas.GetCanvasScale then
        local zoom = canvas.GetCanvasZoomPercent and canvas:GetCanvasZoomPercent() or 0
        return (1 / canvas:GetCanvasScale()) * Lerp(pin.startScale, pin.endScale, Saturate((pin.scaleFactor or 1) * zoom))
    end
    return 1
end

local function Place(pin)
    if not (pin.x and pin.y) then return end
    local child = canvas:GetCanvas()
    local scale = pin:GetScale()
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", child, "TOPLEFT", child:GetWidth() * pin.x / scale, -child:GetHeight() * pin.y / scale)
end

-- A pin on mUI's canvas: map, size and place from mUI's canvas (instance methods, this pin only)
local function Adopt(pin)
    if pin.muiAdopted then return end
    pin.muiAdopted = true
    pin.GetMap = function() return canvas end
    pin.UpdateScale = function(self)
        if not (self.x and self.y) then return end
        self:SetScale(PinScale(self))
        Place(self)
    end
    pin.ApplyCurrentPosition = Place
end

local function AdoptAll()
    for _, template in ipairs(TEMPLATES) do
        for pin in canvas:EnumeratePinsByTemplate(template) do
            Adopt(pin)
            pin:SetFrameStrata(canvas:GetFrameStrata()) -- RareScanner raises them to HIGH (above other windows)
            pin:UpdateScale()
        end
    end
end

local function Attach(map)
    if canvas or not (map and RareScannerDataProviderMixin) then return end
    canvas = map
    -- what RareScanner's provider asks its map for, beyond Blizzard's map canvas
    if not canvas.GetMapFrame then canvas.GetMapFrame = function(self) return self end end
    provider = CreateFromMixins(RareScannerDataProviderMixin)
    provider.GetMap = function() return canvas end
    -- every pin RareScanner places on our canvas: adopt it right after (also overlays and guides)
    hooksecurefunc(canvas, "AcquirePin", function(_, template)
        for _, t in ipairs(TEMPLATES) do
            if t == template then return AdoptAll() end
        end
    end)
    for _, method in ipairs({ "OnCanvasScaleChanged", "OnCanvasSizeChanged" }) do
        if type(canvas[method]) == "function" then hooksecurefunc(canvas, method, AdoptAll) end
    end
    local ok, err = pcall(canvas.AddDataProvider, canvas, provider)
    if not ok and DevLog then DevLog("MeredanUI", "RareScanner map: " .. tostring(err)) end
end

-- mUI's map canvas is built the first time the map opens (Map/WorldMap.lua calls AttachHBDPins)
ns:On("PLAYER_LOGIN", function()
    if ns.AttachHBDPins then
        hooksecurefunc(ns, "AttachHBDPins", function(map) pcall(Attach, map) end)
    end
    if ns.ModuleLoaded("Map") then -- map already built (Map module, MeredanUIMapCanvas)
        local existing = _G.MeredanUIMapCanvas
        if existing then pcall(Attach, existing) end
    end
end)
