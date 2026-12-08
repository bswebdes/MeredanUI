-- mUI Example: a small plugin for MeredanUI. It shows a box in the mUI look with a greeting, a
-- toast, a field in the info bar, a line in item tooltips and a badge on bag slots, and adds its own
-- page under "Plugins" in /mui. Copy the folder, rename it and start from here.
local mUI = MeredanUI_API
if not mUI then return end -- MeredanUI is missing or too old

local NAME = "mUI_Example"
local box
local loginTime = GetTime()

local function Settings() return mUI.GetSettings(NAME) end

local function Update()
    local settings = Settings()
    if not (box and settings) then return end
    box:SetShown(settings.enabled)
    box.text:SetText(settings.greeting)
end

mUI.RegisterPlugin({
    name = NAME,
    title = "Example",
    apiVersion = 2, -- toasts, info bar, tooltip lines and bag badges came with API 2
    kind = "module", -- author and version come from mUI_Example.toc
    addon = NAME,
    -- stored per mUI profile, filled in on first use
    defaults = { enabled = true, greeting = "Hello from my plugin", tooltipLine = true, badges = true },

    -- runs once after login (and after mUI's modules), out of combat
    init = function(api)
        -- a box in the mUI look
        box = CreateFrame("Frame", "mUI_ExampleBox", UIParent)
        box:SetSize(220, 48)
        box:SetPoint("CENTER", 0, 200)
        api.UI.Box(box, api.Colors().panel, true) -- window background (theme and opacity)
        api.RuneFrame(box)                        -- deep frame in the player's chosen material
        box.text = api.CreateText(box, 13, "CENTER")
        box.text:SetPoint("CENTER")
        box.text:SetTextColor(unpack(api.Colors().heading))
        Update()

        -- a toast; false means the player switched mUI's toasts off
        if not api.ShowToast({ title = "Example", text = "The example plugin is running", icon = 134400,
            color = api.Colors().accent, key = "hello" }) then
            print("mUI Example is running")
        end

        -- a field in the info bar: the player switches it on in mUI's settings
        api.AddInfoBarField({
            key = "session",
            label = "Example: session",
            icon = 134400,
            live = true, -- read every second
            text = function() return ("%d min"):format((GetTime() - loginTime) / 60) end,
            tooltip = function(tooltip) tooltip:AddLine("Minutes since you logged in") end,
        })

        -- a line in mUI's block on item tooltips
        api.AddItemTooltipLines(function(lines, item)
            if not Settings().tooltipLine then return end
            local count = C_Item.GetItemCount(item.itemID, true)
            if count > 0 then lines:AddDoubleLine("You own", tostring(count), 0.8, 0.8, 0.8, 1, 1, 1) end
        end)

        -- a badge on bag slots: full stacks get a small dot at the top
        api.AddBagBadge(function(item)
            if not Settings().badges then return end
            local stackSize = select(8, C_Item.GetItemInfo(item.itemID))
            if stackSize and stackSize > 1 and item.count >= stackSize then
                return { text = "•", color = api.Colors().accent, position = "TOP" }
            end
        end)
    end,

    -- your page in the mUI settings
    build = function(page, api)
        page:AddTitle("Example", "A small plugin that shows what plugins can do.")
        page:AddHeader("Box")
        page:AddCheckbox("Show the box",
            function() return Settings().enabled end,
            function(value) Settings().enabled = value; Update() end)
        page:AddTextField("Greeting",
            function() return Settings().greeting end,
            function(value) Settings().greeting = value; Update() end, 40)
        page:AddHeader("Items")
        page:AddCheckbox("Item count in tooltips",
            function() return Settings().tooltipLine end,
            function(value) Settings().tooltipLine = value end)
        page:AddCheckbox("Dot on full stacks",
            function() return Settings().badges end,
            function(value) Settings().badges = value; api.RefreshBagBadges() end)
    end,
})
