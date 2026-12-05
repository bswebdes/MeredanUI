-- Themes module: every look beyond the base's class colour theme and iron frame. Registered with the
-- base (ns.RegisterTheme / ns.RegisterFrameMaterial, Core/Style.lua); other addons can add their own
-- the same way. With this module off a saved theme or material falls back to class colour / iron.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Themes") -- module MeredanUI_Themes
local L = ns.L

-- Themes: colours only (fields explained at ns.THEMES in Core/Style.lua). Order as in the list.
local THEMES = {
    dark = {
        name = L["Dark"], tip = L["Dark health bars, power in class colour."],
        panelColor = { 0.02, 0.02, 0.02, 0.95 },
        healthColor = { 111 / 255, 181 / 255, 154 / 255 }, -- Surf palette
        emptyColor = { 0.12, 0.12, 0.12 },
        darkHealth = { 0.1, 0.1, 0.1 },
        healthEmpty = { 0.3, 0.3, 0.3 },
        powerClassColor = true,
    },
    blizzard = {
        name = L["Blizzard"], tip = L["Blizzard's frame colours."], -- Blizzard's default frame colours: green health, Blizzard power colours, bronze borders
        panelColor = { 0.086, 0.075, 0.059, 0.93 }, -- rune look: warm dark brown
        healthColor = { 0, 0.8, 0 },
        emptyColor = { 0.1, 0.08, 0.06 },
        blizzardPower = true,
        borderColor = { 0.38, 0.3, 0.18, 1 }, -- = ns.GOLD_BORDER
    },
    lost = {
        name = L["Glass"], tip = L["The bar stays clear, lost health shows in class colour."],
        panelColor = { 0.086, 0.075, 0.059, 0.93 }, -- rune look: warm dark brown
        healthColor = { 111 / 255, 181 / 255, 154 / 255 }, -- Surf palette
        classHealth = true,
        lostHealth = true,
    },
    green = {
        name = L["mUI (sage)"], tip = L["Sage green health bars."], -- single-color sage
        panelColor = { 0.086, 0.075, 0.059, 0.93 }, -- rune look: warm dark brown
        healthColor = { 111 / 255, 181 / 255, 154 / 255 }, -- Surf palette
    },
}
for _, key in ipairs({ "blizzard", "dark", "lost", "green" }) do ns.RegisterTheme(key, THEMES[key]) end

-- Frame materials (fields explained at ns.FRAME_MATERIALS in Core/Style.lua)
local MATERIALS = {
    air = { -- no metal: one fine light line (ns.IsAirFrame); skins using these colours get it too
        lit = { 0.91, 0.9, 0.87, 0.22 }, dark = { 0.91, 0.9, 0.87, 0.22 },
        band = { 0, 0, 0, 0 },
        item = { 0.91, 0.9, 0.87, 0.22 },
        accentLine = { 0.6, 0.6, 0.6 },
        rim = { 0, 0, 0, 0 },
        ornament = { desaturate = 1, tint = { 0.9, 0.9, 0.9 } },
    },
    obsidian = { -- the dark counterpart of air: near-black volcanic glass with a faint cool sheen on
        -- the lit edge; also turns every background black-grey (panel), whatever the theme
        lit = { 0.30, 0.31, 0.36, 1 }, dark = { 0.025, 0.025, 0.03, 1 },
        band = { 0.018, 0.018, 0.021, 0.95 },
        item = { 0.19, 0.195, 0.22, 1 },
        accentLine = { 0.27, 0.275, 0.31 },
        rim = { 0, 0, 0, 0.6 },
        ornament = { desaturate = 1, tint = { 0.38, 0.39, 0.44 } },
        panel = { 0.043, 0.044, 0.05 },
    },
    bronze = {
        lit = { 0.86, 0.70, 0.44, 1 }, dark = { 0.36, 0.25, 0.13, 1 },   -- edge lit from above
        band = { 0.075, 0.062, 0.045, 0.92 },                          -- warm dark band
        item = { 0.627, 0.447, 0.267, 1 },                             -- item frame edge (#A07244)
        accentLine = { 0.72, 0.59, 0.36 },                             -- thin lines and dividers
        rim = { 0.03, 0.024, 0.016, 0.55 },                            -- translucent outer rim
        ornament = { desaturate = 0, tint = { 1, 1, 1 } },             -- painted bronze art as is
    },
}

-- "Class" material: a muted metal per class, hand-tuned (deriving it from the class colour alone made
-- rogue olive and druid indistinguishable from bronze). lit/dark: edge, band: dark band, item: item
-- frame edge, accentLine: dividers. Ornaments are desaturated and tinted towards the metal.
local CLASS_METALS = {
    WARRIOR     = { lit = "c9b27a", dark = "4a3c22", band = "110f0a", item = "8f7a4c", accent = "a8925e" }, -- brass
    PALADIN     = { lit = "e0a08e", dark = "5a3028", band = "130d0c", item = "a8695a", accent = "c48474" }, -- rose gold
    HUNTER      = { lit = "8fbfa4", dark = "22423a", band = "0b100e", item = "5a8c78", accent = "74a690" }, -- verdigris
    ROGUE       = { lit = "e0c560", dark = "5a4818", band = "13110a", item = "a8903c", accent = "c4aa50" }, -- old gold
    PRIEST      = { lit = "c4c8ce", dark = "34373c", band = "0c0d0e", item = "8a8e95", accent = "a4a8ae" }, -- silver
    SHAMAN      = { lit = "6f9ad8", dark = "1a2d52", band = "0a0d13", item = "3f639e", accent = "5680bc" }, -- cobalt
    MAGE        = { lit = "86c3d6", dark = "1f4450", band = "0a1012", item = "4f8a9c", accent = "68a6b8" }, -- arcane steel
    WARLOCK     = { lit = "9a8ad6", dark = "2c2350", band = "0d0b13", item = "63549c", accent = "7e6eba" }, -- violet steel
    DRUID       = { lit = "e08a5c", dark = "5a2a16", band = "130c0a", item = "a85a34", accent = "c47248" }, -- copper
    DEATHKNIGHT = { lit = "d07070", dark = "4a1a1e", band = "120a0b", item = "963c42", accent = "b45458" }, -- blood iron
    MONK        = { lit = "7fd0b0", dark = "1c4a3a", band = "0a110e", item = "4a9478", accent = "62b094" }, -- jade
    DEMONHUNTER = { lit = "b07ad0", dark = "38204a", band = "0f0b12", item = "7a4c96", accent = "9462b4" }, -- fel violet
    EVOKER      = { lit = "6fc0b4", dark = "1a4440", band = "0a1110", item = "408a80", accent = "58a69c" }, -- bronze-teal
}

local function MetalColor(hex, alpha)
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, alpha }
end

local classMaterial
local function ClassMaterial()
    if classMaterial then return classMaterial end
    local metal = CLASS_METALS[UnitClassBase and UnitClassBase("player") or select(2, UnitClass("player"))]
    if not metal then return nil end
    local lit = MetalColor(metal.lit, 1)
    local band = MetalColor(metal.band, 0.92)
    -- tint keeps ornaments bright: the lit colour lifted towards white
    local tint = { lit[1] * 0.6 + 0.4, lit[2] * 0.6 + 0.4, lit[3] * 0.6 + 0.4 }
    classMaterial = {
        lit = lit, dark = MetalColor(metal.dark, 1), band = band,
        item = MetalColor(metal.item, 1),
        accentLine = MetalColor(metal.accent),
        rim = { band[1] * 0.3, band[2] * 0.3, band[3] * 0.3, 0.55 },
        ornament = { desaturate = 0.85, tint = tint },
    }
    return classMaterial
end

ns.RegisterFrameMaterial("bronze", L["Bronze"], MATERIALS.bronze)
ns.RegisterFrameMaterial("class", L["Class metal"], function() return ClassMaterial() end)
ns.RegisterFrameMaterial("air", L["Air"], MATERIALS.air)
ns.RegisterFrameMaterial("obsidian", L["Obsidian"], MATERIALS.obsidian)
