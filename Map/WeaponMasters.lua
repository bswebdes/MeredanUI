-- Weapon masters (#51, Forever): who teaches which weapon, the nearest one in the item tooltip
-- (Upgrades/Upgrades.lua) and their own markers on the world map.
--
-- Data: the Questie Forever database (github.com/Questie/QuestieDB, data/Forever/foreverNpcDB.lua,
-- reviewed for Forever build 1.60.1), used as a fact reference only: spawn per NPC on the Forever
-- city maps (UiMap). Weapon lists cross-checked with warcraft.wiki.gg (Classic weapon masters).
-- Skills are item weapon subclasses (Enum.ItemWeaponSubclass): 0 1H axe, 1 2H axe, 2 bow, 3 gun,
-- 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword, 8 2H sword, 10 staff, 13 fist, 15 dagger,
-- 16 thrown, 18 crossbow.
--
-- With Questie showing its own weapon masters (its map menu, "Weapon Master" on), mUI draws no
-- markers of its own, only the tooltip line stays. Questie's setting is only read.
local _, ns = ...
if not ns.IS_FOREVER then return end
local L = ns.L

local MASTERS = {
    -- Alliance
    { id = 11867, name = "Woo Ping", faction = "Alliance", map = 1453, x = 63.88, y = 69.09, skills = { 18, 15, 7, 8, 6, 10 } },
    { id = 13084, name = "Bixi Wobblebonk", faction = "Alliance", map = 1455, x = 62.23, y = 89.62, skills = { 18, 15, 16 } },
    { id = 11865, name = "Buliwyf Stonehand", faction = "Alliance", map = 1455, x = 61.17, y = 89.52, skills = { 3, 0, 1, 4, 5, 13 } },
    { id = 11866, name = "Ilyenia Moonfire", faction = "Alliance", map = 1457, x = 57.56, y = 46.73, skills = { 2, 15, 13, 10, 16 } },
    -- Horde
    { id = 2704, name = "Hanashi", faction = "Horde", map = 1454, x = 81.53, y = 19.63, skills = { 2, 16, 0, 1, 10 } },
    { id = 11868, name = "Sayoc", faction = "Horde", map = 1454, x = 81.70, y = 19.55, skills = { 2, 16, 15, 13, 0, 1 } },
    { id = 11869, name = "Ansekhwa", faction = "Horde", map = 1456, x = 40.93, y = 62.73, skills = { 3, 4, 5, 10 } },
    { id = 11870, name = "Archibald", faction = "Horde", map = 1458, x = 57.31, y = 32.77, skills = { 18, 15, 7, 8, 6 } },
}

-- weapon subclass -> skill line (C_SkillInfo), to see what is already learned
local SKILL_OF_SUBCLASS = {
    [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54, [5] = 160, [6] = 229, [7] = 43, [8] = 55,
    [10] = 136, [13] = 473, [15] = 173, [16] = 176, [18] = 226,
}

local function MyMasters()
    local faction = UnitFactionGroup("player")
    local list = {}
    for _, m in ipairs(MASTERS) do if m.faction == faction then list[#list + 1] = m end end
    return list
end

local function Teaches(m, subclass)
    for _, s in ipairs(m.skills) do if s == subclass then return true end end
    return false
end

local function Known(subclass)
    local skillID = SKILL_OF_SUBCLASS[subclass]
    if not skillID then return false end
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local info = C_SkillInfo.GetSkillLineInfo(i)
        if info and not info.isHeader and info.skillID == skillID then return true end
    end
    return false
end

-- Weapon skill learned? nil when the subclass has no skill line here (wand 19): the caller decides
-- by the class (Upgrades/BisRank.lua)
function ns.KnowsWeaponSkill(subclass)
    if not SKILL_OF_SUBCLASS[subclass] then return nil end
    return Known(subclass)
end

-- The weapon skills learned, as one string of skill line IDs (same set, same string). The BiS rank
-- compares it to tell a new skill from a skill point (Upgrades/BisRank.lua).
function ns.KnownWeaponSkills()
    local weapon = {}
    for _, skillID in pairs(SKILL_OF_SUBCLASS) do weapon[skillID] = true end
    local known = {}
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local info = C_SkillInfo.GetSkillLineInfo(i)
        if info and not info.isHeader and weapon[info.skillID] then known[#known + 1] = info.skillID end
    end
    table.sort(known)
    return table.concat(known, ",")
end

-- world position of a master (continent ID + vector), computed once
local function WorldPos(m)
    if m.world == nil then
        local continent, pos = C_Map.GetWorldPosFromMapPos(m.map, CreateVector2D(m.x / 100, m.y / 100))
        m.world = (continent and pos) and { continent, pos } or false
    end
    return m.world or nil
end

local function CityName(m)
    local info = C_Map.GetMapInfo(m.map)
    return info and info.name or ""
end

-- Nearest master of the player's faction who teaches this weapon subclass: same continent first.
-- Returns name, city.
function ns.WeaponMasterFor(subclass)
    local playerMap = C_Map.GetBestMapForUnit("player")
    local here = playerMap and C_Map.GetWorldPosFromMapPos(playerMap, CreateVector2D(0.5, 0.5))
    local best
    for _, m in ipairs(MyMasters()) do
        if Teaches(m, subclass) then
            local world = WorldPos(m)
            if not best or (world and here and world[1] == here and not best.sameContinent) then
                best = { m = m, sameContinent = world and here and world[1] == here }
            end
        end
    end
    if best then return best.m.name, CityName(best.m) end
end

-- Questie draws its own weapon masters when its map menu has them on: then mUI stays out
local function QuestieShows()
    if not (C_AddOns.IsAddOnLoaded("Questie")) then return false end
    local questie = _G["Questie"]
    local ok, on = pcall(function() return questie.db.profile.townsfolkConfig["Weapon Master"] end)
    return ok and on and true or false
end

-- Map pins ----------------------------------------------------------------------------------------

-- Own map icon (Media/Map/WeaponMaster.tga): short crossed sword and axe with a dark outline, in
-- the style of the map's own markers. Flat one-colour icons vanish on the parchment map.
local PIN_SIZE = 24
local PIN_ICON = ns.MEDIA .. "Map\\WeaponMaster"
local Provider = CreateFromMixins(MapCanvasDataProviderMixin)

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

-- One pin can stand for several masters in the same shop (Ironforge, Orgrimmar): each with the
-- weapons he can still teach you (green) and those you already know (grey); weapons your class can
-- never use are left out.
local function PinEnter(pin)
    local UI = ns.UI
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Weapon Master"], 1, 1, 1)
    for _, master in ipairs(pin.masters) do
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(master.name, UI.HEADING[1], UI.HEADING[2], UI.HEADING[3])
        local learn, known = {}, {}
        for _, subclass in ipairs(master.skills) do
            if ns.ClassCanUseWeapon and ns.ClassCanUseWeapon(subclass) then
                local name = C_Item.GetItemSubClassInfo(Enum.ItemClass.Weapon, subclass) or "?"
                if Known(subclass) then known[#known + 1] = name else learn[#learn + 1] = name end
            end
        end
        for _, name in ipairs(learn) do GameTooltip:AddLine(name, UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3]) end
        for _, name in ipairs(known) do GameTooltip:AddDoubleLine(name, L["learned"], 0.6, 0.59, 0.56, 0.6, 0.59, 0.56) end
        if #learn == 0 and #known == 0 then GameTooltip:AddLine(L["Nothing for your class."], 0.6, 0.59, 0.56) end
    end
    GameTooltip:Show()
end

-- masters closer than this (map percent) share one pin: a 24 px pin would cover the other anyway
local SAME_SPOT = 2.5

function Provider:RefreshAllData()
    self:RemoveAllData()
    if QuestieShows() then return end
    local map = self:GetMap()
    local mapID = map:GetMapID()
    if not mapID then return end
    self.pins = self.pins or {}
    local level = map:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_DUNGEON_ENTRANCE")
    -- only on the city map itself (Benny: the big maps don't need them); masters in the same shop
    -- are grouped into one pin
    local groups = {}
    for _, m in ipairs(MyMasters()) do
        if m.map == mapID then
            local group
            for _, g in ipairs(groups) do
                if math.abs(g.x - m.x) < SAME_SPOT and math.abs(g.y - m.y) < SAME_SPOT then group = g end
            end
            if group then
                group.masters[#group.masters + 1] = m
            else
                groups[#groups + 1] = { x = m.x, y = m.y, masters = { m } }
            end
        end
    end
    for _, g in ipairs(groups) do
        local x, y = g.x / 100, g.y / 100
        self.used = self.used + 1
        local pin = self.pins[self.used]
        if not pin then
            pin = CreateFrame("Frame", nil, map:GetCanvas())
            pin.icon = pin:CreateTexture(nil, "ARTWORK")
            pin.icon:SetAllPoints()
            pin.icon:SetTexture(PIN_ICON)
            pin:EnableMouse(true)
            pin:SetScript("OnEnter", PinEnter)
            pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
            local provider = self
            pin:SetScript("OnMouseUp", function(_, button)
                if button == "RightButton" then provider:GetMap():NavigateToParentMap() end
            end)
            self.pins[self.used] = pin
        end
        local size = PIN_SIZE
        pin:SetSize(size, size)
        pin:SetFrameLevel(level)
        pin.masters, pin.x, pin.y = g.masters, x, y
        pin:Show()
    end
    self:Place()
end

Provider.Place = ns.PerfProbe("Map: weapon master pins", Provider.Place) -- runs on every zoom step
function Provider:OnCanvasScaleChanged() self:Place() end
function Provider:OnCanvasSizeChanged() self:Place() end

-- Attach to a map canvas (Map/WorldMap.lua)
function ns.AttachWeaponMasters(canvas)
    local provider = CreateFromMixins(Provider)
    canvas:AddDataProvider(provider)
    -- Questie's "Weapon Master" can be ticked while the map is open: look every half second
    -- and redraw when it changed (only reads Questie's setting)
    local watcher = CreateFrame("Frame", nil, canvas)
    local elapsed, last = 0, nil
    watcher:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.5 then return end
        elapsed = 0
        local now = QuestieShows()
        if last ~= nil and now ~= last then provider:RefreshAllData() end
        last = now
    end)
end
