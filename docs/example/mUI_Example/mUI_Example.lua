-- mUI Example: a small plugin for MeredanUI. It shows a box in the mUI look with a greeting and
-- adds its own page under "Plugins" in /mui. Copy the folder, rename it and start from here.
local mUI = MeredanUI_API
if not mUI then return end -- MeredanUI is missing or too old

local NAME = "mUI_Example"
local box

local function Update()
    local settings = mUI.GetSettings(NAME)
    if not (box and settings) then return end
    box:SetShown(settings.enabled)
    box.text:SetText(settings.greeting)
end

mUI.RegisterPlugin({
    name = NAME,
    title = "Example",
    apiVersion = 1,
    kind = "module", -- author and version come from mUI_Example.toc
    addon = NAME,
    -- stored per mUI profile, filled in on first use
    defaults = { enabled = true, greeting = "Hello from my plugin" },

    -- runs once after login (and after mUI's modules), out of combat
    init = function(api)
        box = CreateFrame("Frame", "mUI_ExampleBox", UIParent)
        box:SetSize(220, 48)
        box:SetPoint("CENTER", 0, 200)
        api.UI.Box(box, api.Colors().panel, true) -- window background (theme and opacity)
        api.RuneFrame(box)                        -- deep frame in the player's chosen material
        box.text = api.CreateText(box, 13, "CENTER")
        box.text:SetPoint("CENTER")
        box.text:SetTextColor(unpack(api.Colors().heading))
        Update()
    end,

    -- your page in the mUI settings
    build = function(page, api)
        page:AddTitle("Example", "A small plugin that shows a box.")
        page:AddHeader("Box")
        page:AddCheckbox("Show the box",
            function() return api.GetSettings(NAME).enabled end,
            function(value) api.GetSettings(NAME).enabled = value; Update() end)
        page:AddTextField("Greeting",
            function() return api.GetSettings(NAME).greeting end,
            function(value) api.GetSettings(NAME).greeting = value; Update() end, 40)
    end,
})
