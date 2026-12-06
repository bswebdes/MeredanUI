-- Optional artwork (Look page): end caps at both ends of the bottom action bars, like the default
-- interface. Classes with their own art (Media/EndCaps) get their creature, everyone else Blizzard's
-- gryphons (Alliance) or wyverns (Horde). Parented to the bottom bar, so they hide and fade with it.
-- Size and position can be tuned in developer mode (/mui endcap) while the art is being designed.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local GRYPHON_ASPECT = 178 / 167 -- atlas size
-- Class animals: drawn facing right (the left cap, looking at the bar), mirrored for the right one. Tight crops at the
-- bottom-left of a 512x512 texture; right/top = tex coords of the art, aspect = art width / height.
-- scale/x/y: tuned in game with /mui endcap; flip: looks away from the bar instead.
local CLASS_ART = {
    WARRIOR = { file = "EndCaps\\Warrior", right = 419 / 512, top = 0, aspect = 419 / 512, scale = 1.15, x = 10 },
    PALADIN = { file = "EndCaps\\Paladin", right = 1, top = 18 / 512, aspect = 512 / 494, scale = 1.05, x = 10 },
    HUNTER = { file = "EndCaps\\Hunter", right = 477 / 512, top = 0, aspect = 477 / 512, scale = 1.15, x = 10, y = 2 },
    ROGUE = { file = "EndCaps\\Rogue", right = 405 / 512, top = 0, aspect = 405 / 512, scale = 1.1, x = 6, y = -1, flip = true },
    PRIEST = { file = "EndCaps\\Priest", right = 1, top = 12 / 512, aspect = 512 / 500, scale = 1, x = 1 },
    SHAMAN = { file = "EndCaps\\Shaman", right = 462 / 512, top = 0, aspect = 462 / 512, scale = 1.2, x = 14 },
    MAGE = { file = "EndCaps\\Mage", right = 388 / 512, top = 0, aspect = 388 / 512, scale = 1.15 },
    WARLOCK = { file = "EndCaps\\Warlock", right = 436 / 512, top = 0, aspect = 436 / 512, scale = 1.1, x = 12 },
    DRUID = { file = "EndCaps\\Druid", right = 328 / 512, top = 0, aspect = 328 / 512, scale = 1.1, x = 4 },
}
local left, right

local function Class() return select(2, UnitClass("player")) end
local function Art() return CLASS_ART[Class()] end

-- developer tuning per class, so fitting one animal doesn't move the others
local function Tune()
    ns.db.endcapTune = ns.db.endcapTune or {}
    local t = ns.db.endcapTune[Class()] or {}
    ns.db.endcapTune[Class()] = t
    return t
end

local function Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    -- over every bar (the bars are LOW strata, each with its own levels), like Blizzard's end caps
    f:SetFrameStrata("MEDIUM")
    f.tex = f:CreateTexture(nil, "OVERLAY")
    ns.StyleOrnament(f.tex) -- iron frames: animals and gryphons desaturated
    f.tex:SetAllPoints()
    return f
end

local function Texture(frame, side, art)
    if art then
        frame.tex:SetTexture(ns.MEDIA .. art.file)
        local r = art.right or 1
        -- the animals look toward the bar, so the right one is mirrored; flip = this one looks outward
        if (side == "left") ~= (art.flip == true) then frame.tex:SetTexCoord(0, r, art.top, 1) else frame.tex:SetTexCoord(r, 0, art.top, 1) end
    else
        local horde = UnitFactionGroup("player") == "Horde"
        frame.tex:SetTexCoord(0, 1, 0, 1)
        frame.tex:SetAtlas(("ui-hud-actionbar-%s-%s"):format(horde and "wyvern" or "gryphon", side))
    end
end

function ns.UpdateGryphons()
    if InCombatLockdown() then return ns.AfterCombat(ns.UpdateGryphons) end
    local bars = ns.actionBars
    local bottom = bars and bars[2] -- Shift bar, the lowest row
    if not bottom then return end
    local mode = ns.db and ns.db.actionBarArt or "none"
    if mode ~= "class" and mode ~= "blizzard" then
        if left then left:Hide(); right:Hide() end
        return
    end
    left = left or Create(bottom)
    right = right or Create(bottom)
    local art = mode == "class" and Art() or nil -- nil = Blizzard's gryphons / wyverns
    Texture(left, "left", art)
    Texture(right, "right", art)
    -- outside the 6 x 2 extra blocks when they are shown
    -- (from the settings, not IsShown: after a reload in combat the bars aren't set up yet)
    local function On(key) return ns.ActionBarMode and ns.ActionBarMode(key) ~= "hidden" end
    -- Shift and Alt can have different button counts: the caps follow the wider row
    local widest = ns.WidestBottomBar and ns.WidestBottomBar() or bottom
    local leftEdge = (bars[7] and On("bar7")) and bars[7] or widest
    local rightEdge = (bars[8] and On("bar8")) and bars[8] or widest
    local size = ns.Snap(36) -- one button row of the bottom bars (ActionBars.lua SIZE)
    -- per-art defaults; developer tuning (/mui endcap) overrides them while new art is fitted
    local tune = Tune()
    local scale = tune.scale or (art and art.scale) or 1
    local dx = tune.x or (art and art.x) or 0
    local dy = tune.y or (art and art.y) or 0
    local h = ns.Snap(size * 2.6 * scale)
    local w = ns.Snap(h * (art and art.aspect or GRYPHON_ASPECT))
    local overlap = ns.Snap(art and size * 0.15 or w * 0.2) -- the cap sits over the bar end
    left:SetSize(w, h)
    right:SetSize(w, h)
    -- caps always stand on the lowest row (Shift), even when the wider Alt row gives the side edge
    local function Drop(edge)
        local a, b = bottom:GetBottom(), edge:GetBottom()
        return (a and b) and (a - b) or 0
    end
    left:ClearAllPoints()
    left:SetPoint("BOTTOMRIGHT", leftEdge, "BOTTOMLEFT", overlap + dx, -ns.Snap(size * 0.15) + dy + Drop(leftEdge))
    right:ClearAllPoints()
    right:SetPoint("BOTTOMLEFT", rightEdge, "BOTTOMRIGHT", -overlap - dx, -ns.Snap(size * 0.15) + dy + Drop(rightEdge))
    left:Show()
    right:Show()
end

-- Developer panel: size and position of the end caps, values saved and printed on close ------------

local panel

local function Current(key)
    local art = Art()
    return Tune()[key] or (art and art[key]) or (key == "scale" and 1 or 0)
end

local function Values()
    return ("%s  scale %.2f  x %d  y %d"):format(Class(), Current("scale"), Current("x"), Current("y"))
end

local function CreatePanel()
    local UI = ns.UI
    panel = CreateFrame("Frame", "MeredanUIEndcapTuner", UIParent)
    panel:SetSize(340, 176)
    panel:SetPoint("CENTER", 0, 120)
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    panel:SetMovable(true)
    panel:RegisterForDrag("LeftButton")
    ns.SetScript(panel, "OnDragStart", "OnDragStart Gryphons.lua:128", panel.StartMoving)
    ns.SetScript(panel, "OnDragStop", "OnDragStop Gryphons.lua:129", panel.StopMovingOrSizing)
    UI.Box(panel, ns.STYLE.panelColor, true)
    ns.RuneFrame(panel, { small = true })
    local title = UI.Title(panel, 14, "LEFT")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText(L["End caps (developer)"])
    UI.IconButton(panel, "Close", function() panel:Hide() end, 22):SetPoint("TOPRIGHT", -10, -10)
    ns.SetScript(panel, "OnHide", "OnHide Gryphons.lua:136", function() ns.Print(L["End caps: %s"], Values()) end)

    local holder = CreateFrame("Frame", nil, panel)
    holder:SetPoint("TOPLEFT", 16, -46)
    holder:SetPoint("BOTTOMRIGHT", -16, 12)
    local page = UI.Page(holder)
    local function Setter(key)
        return function(value)
            Tune()[key] = value
            ns.UpdateGryphons()
        end
    end
    page:AddSlider(L["Size"], 0.3, 2.5, 0.05, function() return Current("scale") end, Setter("scale"), function(v) return ("%.2f"):format(v) end, 1)
    page:AddSlider(L["Horizontal"], -80, 80, 1, function() return Current("x") end, Setter("x"), function(v) return ("%d"):format(v) end, 0)
    page:AddSlider(L["Vertical"], -80, 80, 1, function() return Current("y") end, Setter("y"), function(v) return ("%d"):format(v) end, 0)
    tinsert(UISpecialFrames, "MeredanUIEndcapTuner")
end

ns.AddCommand("endcap", L["End caps: size and position"], function()
    if ns.db.actionBarArt ~= "class" then ns.Print(L["Turn on the action bar art first (Look page)."]) end
    -- a new frame starts shown, so toggling it right away would close it again
    if not panel then CreatePanel() return end
    panel:SetShown(not panel:IsShown())
end, true)

ns:On("PLAYER_LOGIN", "Gryphons.lua:161", function()
    if ns.OnLayout then ns.OnLayout(function() ns.After("Timer Gryphons.lua:162", 0, ns.UpdateGryphons) end) end
    ns.After("Timer Gryphons.lua:163", 0, ns.UpdateGryphons)
end)
