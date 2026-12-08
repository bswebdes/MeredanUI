-- Pins of plugins (MeredanUI_API.AddMapPin) on mUI's map window: one data provider on the canvas,
-- built like the weapon master pins (Map/WeaponMasters.lua). Each pin shows on its own map only.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local Provider = CreateFromMixins(MapCanvasDataProviderMixin)
local provider

function Provider:RemoveAllData()
    for _, pin in ipairs(self.pins or {}) do pin:Hide() end
    self.used = 0
end

-- pins live in the canvas (zoom with it); counter-scaling keeps them a constant size
function Provider:Place()
    local map = self:GetMap()
    local child = map:GetCanvas()
    local scale = map:GetCanvasScale()
    for i = 1, self.used or 0 do
        local pin = self.pins[i]
        pin:SetScale(1 / scale)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", child, "TOPLEFT", pin.x * child:GetWidth() * scale, -pin.y * child:GetHeight() * scale)
    end
end

local function PinEnter(pin)
    local def = pin.def
    if not (def and def.tooltip) then return end
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    def.tooltip(GameTooltip)
    GameTooltip:Show()
end

local function NewPin(map)
    local pin = CreateFrame("Frame", nil, map:GetCanvas())
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints()
    pin:EnableMouse(true)
    ns.SetScript(pin, "OnEnter", "OnEnter PluginPins.lua:40", PinEnter)
    ns.SetScript(pin, "OnLeave", "OnLeave PluginPins.lua:41", function() GameTooltip:Hide() end)
    ns.SetScript(pin, "OnMouseUp", "OnMouseUp PluginPins.lua:42", function(self, button)
        local def = self.def
        if def and def.onClick then return def.onClick(self, button) end
        if button == "RightButton" then map:NavigateToParentMap() end
    end)
    return pin
end

function Provider:RefreshAllData()
    self:RemoveAllData()
    local map = self:GetMap()
    local mapID = map:GetMapID()
    if not mapID then return end
    self.pins = self.pins or {}
    local level = map:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_DUNGEON_ENTRANCE")
    for _, def in pairs(ns.pluginMapPins or {}) do
        if def.mapID == mapID then
            self.used = self.used + 1
            local pin = self.pins[self.used]
            if not pin then
                pin = NewPin(map)
                self.pins[self.used] = pin
            end
            pin.def, pin.x, pin.y = def, def.x, def.y
            pin.icon:SetTexture(def.icon)
            pin:SetSize(def.size, def.size)
            pin:SetFrameLevel(level)
            pin:Show()
        end
    end
    self:Place()
end

Provider.Place = ns.PerfProbe("Map: plugin pins", Provider.Place) -- runs on every zoom step
function Provider:OnCanvasScaleChanged() self:Place() end
function Provider:OnCanvasSizeChanged() self:Place() end

-- A plugin added, moved or removed a pin
function ns.RefreshPluginMapPins()
    local map = provider and provider:GetMap()
    if map and map:IsShown() then provider:RefreshAllData() end
end

-- Attach to the map canvas (Map/WorldMap.lua)
function ns.AttachPluginPins(canvas)
    provider = CreateFromMixins(Provider)
    canvas:AddDataProvider(provider)
end
