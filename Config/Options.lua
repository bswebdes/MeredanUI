-- mUI settings window: navigation with grouped sections on the left, the page on the right.
-- Opened via /mui, the minimap addon menu or the button in Blizzard's settings.
--
-- Page layout: title + one sentence, then the module's on/off toggle (if any), then the options.
-- Explanations live in the "i" tooltip on the label, not as paragraphs. Options that need a reload
-- carry a "RELOAD" badge; a "Reload UI" bar then appears at the bottom. The button top right
-- starts the preview.
--
-- Every element keeps its own setting, but only as a toggle, a few steps or a small dropdown -
-- no sliders for looks. Pure visual numbers (fonts, textures, spacing, group frame sizes ...)
-- are fixed.
local _, ns = ...
local L = ns.L
local UI = ns.UI

local WIDTH, HEIGHT = 880, 600
local CONTENT_WIDTH = WIDTH - 24 - 28 - 16 -- left padding, room for the scrollbar on the right
local window

-- Dropdown choices ----------------------------------------------------------------------

local function ThemeItems()
    local items = {}
    for _, key in ipairs(ns.THEME_ORDER) do items[#items + 1] = { value = key, label = ns.THEMES[key].name, tip = ns.THEMES[key].tip } end
    return items
end

-- Steps Small/Medium/Large (Small/Normal/Large for unit frames)
local function StageItems()
    return {
        { value = "small", label = L["Small"] },
        { value = "medium", label = L["Standard"] }, -- the default is called Standard (Benny 05.12.2026)
        { value = "large", label = L["Large"] },
    }
end
local function FrameStageItems()
    return {
        { value = "small", label = L["Small"] },
        { value = "medium", label = L["Standard"] },
        { value = "large", label = L["Large"] },
    }
end

-- Visibility (bars): Always / Mouseover / Off
local function VisibilityItems()
    return {
        { value = "always", label = L["Always"] },
        { value = "mouseover", label = L["Mouseover"] },
        { value = "hidden", label = L["Hidden"] },
    }
end

-- Action bars: additionally "In combat" (hidden outside, visible on mouseover)
local function BarVisibilityItems()
    return {
        { value = "always", label = L["Always"] },
        { value = "combat", label = L["In combat"] },
        { value = "mouseover", label = L["Mouseover"] },
        { value = "hidden", label = L["Hidden"] },
    }
end

local function AlwaysOrHover()
    return { { value = "always", label = L["Always"] }, { value = "mouseover", label = L["Mouseover"] } }
end

local function TooltipAnchorItems()
    return { { value = "corner", label = L["Bottom right"] }, { value = "cursor", label = L["At the mouse"] } }
end

local function ForcesItems()
    return {
        { value = "detail", label = L["Percent with 2 decimals and count"] },
        { value = "percent", label = L["Percent only (Blizzard)"] },
    }
end

local function LinesPositionItems()
    return { { value = "top", label = L["Top"] }, { value = "bottom", label = L["Bottom"] } }
end

local function UpgradeModeItems()
    return {
        { value = "damage", label = L["Total damage"] },
        { value = "item", label = L["Compared to equipped item (like Pawn)"] },
        { value = "off", label = L["Off"] },
    }
end

-- Forever weights: name of the mUI profile in use
local function WeightProfileName() -- mui:needs Upgrades
    local id = ns.WeightProfiles.Selected()
    local profile = id and ns.WeightProfiles.Get((select(2, UnitClass("player"))), id)
    return profile and profile.name or L["mUI default"]
end

-- Forever weight sources. An addon that is not loaded is greyed out. A wanted source mUI cannot use
-- right now names the profile it uses instead, also on the closed dropdown.
local SOURCE_ADDONS = { pawn = "Pawn", flbis = "ForeverLevelingBiS" }
local function SourceItems() -- mui:needs Upgrades
    local items = {
        { value = "mui", label = L["mUI weights"] },
        { value = "pawn", label = "Pawn" },
        { value = "flbis", label = "Forever Leveling BiS" },
    }
    local wanted = ns.WantedWeightSource()
    local fallback = wanted ~= ns.WeightSource()
    for _, item in ipairs(items) do
        local addon = SOURCE_ADDONS[item.value]
        local missing = addon and not C_AddOns.IsAddOnLoaded(addon)
        if fallback and item.value == wanted then
            item.label = L["%s (not active, using %s)"]:format(item.label, WeightProfileName())
        elseif missing then
            item.label = item.label .. " " .. L["(not active)"]
        end
        if missing then item.inert, item.color = true, UI.MUTED end
    end
    return items
end

-- Pawn's scales, visible ones first (Pawn sorts them). Without Pawn one "(not active)" entry; its nil
-- value matches the nil scale name, so the closed dropdown shows it. Every entry is grey and cannot
-- be picked unless Pawn is the wanted source.
local function PawnScaleItems() -- mui:needs Upgrades
    local items = ns.PawnScales()
    local open = #items > 0 and ns.WantedWeightSource() == "pawn"
    if #items == 0 then items[1] = { label = L["(not active)"] } end
    if not open then
        for _, item in ipairs(items) do item.inert, item.color = true, UI.MUTED end
    end
    return items
end

-- The class's weight profiles; the first entry has no value, the mUI default (Selected() is nil)
local function ProfileItems() -- mui:needs Upgrades
    local items = { { label = L["mUI default"] } }
    for _, profile in ipairs(ns.WeightProfiles.List((select(2, UnitClass("player"))))) do
        items[#items + 1] = { value = profile.id, label = profile.name }
    end
    return items
end

local function AuraTimeItems()
    return { { value = "below", label = L["Below the icon"] }, { value = "inside", label = L["Inside the icon"] } }
end

local function QuestXPItems()
    return {
        { value = "all", label = L["Completed and open"] },
        { value = "complete", label = L["Completed only"] },
        { value = "none", label = L["Off"] },
    }
end

-- Read/write a value in ns.db, optionally run something afterwards
local function Getter(key) return function() return ns.db[key] end end
local function On(key) return function() return ns.db[key] ~= false end end -- default on
local function Setter(key, after)
    return function(value)
        ns.db[key] = value
        if after then after() end
    end
end
local RELOAD = { reload = true }
-- unit frames page: the frames of the preview's switch (search results name them)
local UNIT_VIEW_NAMES = { General = L["General"], Player = L["Player"], Target = L["Target"], ToT = L["Target of target"], Focus = L["Focus"],
    Boss = L["Boss frames"], BG = L["Battleground"] }
-- opts plus the profile's default value: dropdowns then show a reset arrow
local function WithDefault(key, opts)
    local copy = {}
    for k, v in pairs(opts or {}) do copy[k] = v end
    copy.default = ns.DEFAULTS and ns.DEFAULTS[key]
    return copy
end
local function Help(text, reload) return { help = text, reload = reload } end
-- Settings of a module another addon has taken over: greyed out, tooltip names the addon
local function LockForOther(page, key, first, last)
    local other = ns.OtherAddonFor and ns.OtherAddonFor(key)
    if not other or first > (last or #page.items) then return end
    page:LockRows(first, last, L["%s does this job right now. These settings apply again when you switch back to mUI on the Modules page."]:format(ns.OtherAddonTitle(other)))
end

-- Module label + grey "<Addon> active" while another addon does the job (Core/OtherAddons.lua)
local function ModuleLabel(label, key)
    local other = ns.OtherAddonFor and ns.OtherAddonFor(key)
    if not other then return label end
    return label .. "  |cff8a918e" .. L["%s active"]:format(ns.OtherAddonTitle(other)) .. "|r"
end

-- Own windows (Forever): key in ns.db, label, explanation
local WINDOWS = {
    { "trainerWindow", "mUI trainer window", "Own trainer window for class, profession and pet trainers: list with categories, details with Blizzard's profession art, learn all." },
    { "gossipWindow", "mUI conversation window", "Greeting, quests and conversation options when you talk to an NPC." },
    { "questWindow", "mUI quest window", "Accept, progress and rewards (pick one with a click)." },
    { "mailWindow", "mUI mailbox", "Inbox with selection, open all (everything, gold only, auction house), address book and quick attach – the best of Postal." },
    { "legacyWindow", "mUI legacy window", "Legacy rewards, challenges and the three legacy trees in one window, tabs on the right." },
    { "talentWindow", "mUI talent window", "Three trees side by side on Blizzard's art, search, hide passives, show ranks, primary and secondary talents." },
    { "tradeWindow", "mUI trade window", "Trading with players in the mUI look: both sides as cards, gold fields, ready marker." },
    { "skinDialogs", "Confirmation dialogs in mUI look", "Blizzard's confirmation dialogs (destroy item, gold trade timer, invitations …) with mUI frame, buttons and timer bar." },
    { "professionWindow", "mUI profession window", "Recipes with search, filter and favorites, reagents from your bags, create (all); overview of all professions with their spells; tabs on the right." },
    { "spellbookWindow", "mUI spellbook", "Spells on parchment, tabs per tree on the right, search, passives and lower ranks on demand; cast, drag onto bars." },
    { "mapWindow", "mUI map", "World map with Blizzard's markers, breadcrumbs, coordinates and map pin, plus your own quest log next to it." },
    { "flightWindow", "mUI flight map", "Flight master map as a large, centered window: zoom with the mouse wheel, drag to move." },
    { "friendsWindow", "mUI friends window", "Friends, recent allies, friend requests and raid in the mUI look: status, BattleTag, search and filter, game icons, invite; Blizzard's menus and dialogs." },
    { "guildSkin", "Guild window in mUI look", "Blizzard's guild & communities window in the mUI look: chat, members, info, settings and all sub-windows; functions stay Blizzard's." },
    { "guildOverview", "Guild overview tab", "Extra tab in the guild window: members per class and per level range, plus members, online and average level." },
    { "guildInactive", "Mark inactive guild members", "Members offline for 14 days or more get a faint red background. Alt ranks (“Twink” or “Alt” in the name) are ignored." },
    { "characterWindow", "mUI character window", "Character, reputation, skills, PvP, currencies and statistics in the mUI look." },
    { "auctionWindow", "mUI auction house", "Auction house in the mUI look: buy with categories and favorites, sell with price suggestion and net breakdown, your auctions and bids, plus a history with income, expenses and fees." },
    { "readyCheckWindow", "mUI ready check", "Ready check in the mUI look: who asked, time bar, ready / not ready." },
    { "addonListWindow", "mUI addon list", "Addon list in the mUI look: search, groups, this character or all, reload marker; opens from the game menu." },
    { "dressUpSkin", "Dressing room in mUI look", "Blizzard's dressing room in the mUI look, at the fixed window spot next to the other windows; functions stay Blizzard's." },
    { "collectionsWindow", "mUI collections", "Mounts, pets, toys, heirlooms and wardrobe in one mUI window with search, favorites and 3D preview; replaces Blizzard's collections." },
    { "calendarSkin", "Calendar in mUI look", "Blizzard's calendar in the mUI look: flat day grid, event windows on the right; functions stay Blizzard's." },
    { "stableSkin", "Stable in mUI look", "Blizzard's hunter stable in the mUI look at the fixed window spot; functions stay Blizzard's." },
    { "scoreboardSkin", "Scoreboard in mUI look", "Blizzard's battleground scoreboard and match results in the mUI look; position and functions stay Blizzard's." },
    { "socketSkin", "Item socketing in mUI look", "Blizzard's socketing window in the mUI look: gem slots in socket colors; functions stay Blizzard's." },
    { "tabardSkin", "Tabard designer in mUI look", "Blizzard's tabard designer in the mUI look: model left, emblem choices and crest right; functions stay Blizzard's." },
    { "petitionSkin", "Guild charter in mUI look", "Guild registrar and guild charter in the mUI look on parchment; functions stay Blizzard's." },
    { "clockSkin", "Clock in mUI look", "Blizzard's clock (alarm, time format) and stopwatch in the mUI look; functions stay Blizzard's." },
    { "deathRecapSkin", "Death recap in mUI look", "Blizzard's death recap in the mUI look, killing blow in the header; functions stay Blizzard's." },
    { "questieSkin", "Questie settings in mUI look", "Questie's settings window in the mUI look (only with Questie installed); functions stay Questie's." },
    { "macroSkin", "Macros in mUI look", "Blizzard's macro window in the mUI look: macros on the left, large edit area on the right; functions stay Blizzard's." },
    { "groupFinderSkin", "Group finder in mUI look", "Blizzard's group finder in the mUI look: list your group, browse groups, who list; at the fixed window spot, functions stay Blizzard's." },
    { "lossOfControlSkin", "Loss of control in mUI look", "Blizzard's stun, fear and silence alert in the mUI look: box with the small rune frame, icon in an item frame; position and timing stay Blizzard's." },
    { "merchantWindow", "mUI merchant window", "Own merchant window in the bag look instead of Blizzard's: cards in two columns, search, buyback, repair and sell junk." },
}
local WINDOW_BY_KEY = {}
for _, entry in ipairs(WINDOWS) do WINDOW_BY_KEY[entry[1]] = entry end
-- mUI's own windows (own logic, Blizzard's window is replaced): Modules page. Pure looks for
-- Blizzard's windows (functions stay Blizzard's): Skins page. (Benny 05.12.2026: the map is a module)
local WINDOW_GROUPS = {
    { L["Character"], { "characterWindow", "spellbookWindow", "talentWindow", "professionWindow", "legacyWindow", "collectionsWindow" } },
    { L["World"], { "mapWindow", "flightWindow" } },
    { L["NPCs"], { "merchantWindow", "trainerWindow", "gossipWindow", "questWindow", "mailWindow", "tradeWindow", "auctionWindow" } },
    { L["Social"], { "friendsWindow", "readyCheckWindow", "addonListWindow" } },
}
local SKIN_GROUPS = {
    { L["Character"], { "dressUpSkin", "stableSkin", "socketSkin", "tabardSkin" } },
    { L["Social"], { "guildSkin", "groupFinderSkin", "scoreboardSkin", "petitionSkin", "skinDialogs", "guildOverview", "guildInactive" } },
    { L["Combat"], { "lossOfControlSkin" } },
    { L["System"], { "macroSkin", "calendarSkin", "clockSkin", "deathRecapSkin", "questieSkin" } },
}

-- Checkbox entries for one group of windows/skins (with a notice when another addon does the job)
local function WindowEntries(keys, setter, help)
    local entries = {}
    for _, key in ipairs(keys) do
        local entry = WINDOW_BY_KEY[key]
        if entry then
            local label = L[entry[2]]
            local other = (key == "auctionWindow" and ns.OtherAddon(ns.AUCTION_ADDONS))
                or (key == "mailWindow" and ns.OtherAddon(ns.MAIL_ADDONS))
                or ((key == "gossipWindow" or key == "questWindow") and ns.OtherAddon(ns.NPC_ADDONS))
            if other then label = label .. "  |cffd9b25b" .. L["%s active"]:format(other) .. "|r" end
            entries[#entries + 1] = { label = label, get = function() return ns.db[key] ~= false end,
                set = setter(key), opts = help(L[entry[3]], true) }
        end
    end
    return entries
end

-- Pages --------------------------------------------------------------------------------
-- key stays stable (ShowSettings(key)); group = heading in the navigation;
-- bottom = bottom of the navigation. Preview: one button top right for everything (Core/Preview.lua).

-- One row per action bar: visibility on the left, button texts on the right (+ button count)
local function BarRows(page, keys) -- mui:needs ActionBars
    local previousHadCount = false
    for _, key in ipairs(keys) do
        -- visibility on the left, button text checkboxes on the right
        local function Shown(what) return not ns.ActionBarTextShown or ns.ActionBarTextShown(key, what) end
        local barRow = page:AddDualDropdown(L["MOVER_" .. key], BarVisibilityItems,
            function() return ns.ActionBarMode and ns.ActionBarMode(key) or ns.VisibilityMode(ns.db.actionBars[key]) end,
            function(value)
                ns.db.actionBars[key] = value
                ns.ApplyActionBarVisibility()
            end,
            function()
                return {
                    { value = "hotkey", label = L["Key binding"], checked = Shown("hotkey") },
                    { value = "macro", label = L["Macro name"], checked = Shown("macro") },
                }
            end,
            function(what)
                ns.db.actionBarTexts[key] = ns.db.actionBarTexts[key] or {}
                ns.db.actionBarTexts[key][what] = not Shown(what)
                if ns.ApplyActionBarTexts then ns.ApplyActionBarTexts() end
            end,
            function()
                local hotkey, macro = Shown("hotkey"), Shown("macro")
                if hotkey and macro then return L["Key, macro"] end
                if hotkey then return L["Key"] end
                if macro then return L["Macro"] end
                return L["No texts"]
            end)
        local lastRow = barRow
        if key == "bar2" or key == "bar3" or key == "bar7" or key == "bar8" then
            page.wideRows = true -- full-width section: slider starts in the middle, under the fields
            lastRow = page:AddSlider(L["Buttons"], 2, 12, 2, Getter(key .. "Buttons"),
                Setter(key .. "Buttons", function() if ns.ApplyBarButtons then ns.ApplyBarButtons() end end), nil, 12)
            lastRow.muiWide = true
            page.wideRows = nil
        end
        -- a bar with a button count: a thin line above and below its two rows (no double line between
        -- two such bars)
        if lastRow ~= barRow then
            local br, bg, bb = unpack(ns.BRONZE)
            local function Line(anchorRow, point, y)
                local line = anchorRow:CreateTexture(nil, "ARTWORK")
                line:SetColorTexture(br, bg, bb, 0.3)
                line:SetHeight(ns.PixelSize())
                line:SetPoint("LEFT", anchorRow, point .. "LEFT", 0, y)
                line:SetPoint("RIGHT", anchorRow, point .. "RIGHT", 0, y)
            end
            if not previousHadCount then Line(barRow, "TOP", 6) end
            Line(lastRow, "BOTTOM", -6)
            page.y = page.y + 4 -- room for the line
        end
        previousHadCount = lastRow ~= barRow
    end
end

local PAGES = {
    {
        key = "appearance", label = L["Appearance"], new = "0.9.22", -- interface width
        build = function(page)
            page:AddTitle(L["Appearance"], L["Size, font size and colours of everything mUI draws."])
            page:AddHeader(L["Size & font"])
            -- UI size (account-wide, Core/Style.lua); 1 px borders need a reload
            page:AddDropdown(L["Size"], StageItems, function() return ns.root.uiSize or "medium" end, function(value)
                ns.root.uiSize = value ~= "medium" and value or nil
                ns.ApplyUIScale()
                ns.Relayout()
            end, RELOAD)
            -- Interface width (account-wide, Core/Style.lua): stages that change nothing on this screen are
            -- greyed out; on 16:9 and narrower the whole row
            local widthTip = L["How wide mUI spreads across your screen. Only on wide screens."]
            page:AddDropdown(L["Interface width"], function()
                local items = { { value = "standard", label = L["Standard"] } }
                for _, stage in ipairs({ { "wide", L["Wide"] }, { "narrow", L["Narrow"] } }) do
                    local item = { value = stage[1], label = stage[2] }
                    if not ns.InterfaceWidthAvailable(stage[1]) then
                        item.inert, item.color = true, UI.MUTED
                        item.tip = L["Your screen is 21:9 already, so Wide would look like Standard."]
                    end
                    items[#items + 1] = item
                end
                return items
            end, ns.InterfaceWidthStage, function(value)
                ns.root.interfaceWidth = value ~= "standard" and value or nil
                ns.Relayout()
            end, { reload = true, help = widthTip, new = "0.9.22" })
            if not ns.InterfaceWidthAvailable("narrow") then page:LockRows(#page.items, #page.items, widthTip) end
            -- Font size of all mUI texts (per profile); some (tooltip, toasts ...) only after a reload
            page:AddDropdown(L["Font size"], StageItems, function() return ns.db.fontSize or "medium" end, function(value)
                ns.db.fontSize = value
                ns.RefreshStyle()
            end, RELOAD)
            page:AddDropdown(L["Heading font"], function() return { { value = "cinzel", label = "Cinzel" }, { value = "mui", label = "mUI" } } end,
                ns.DisplayFontChoice, Setter("displayFont", ns.RefreshStyle),
                Help(L["Window titles, headings and names above the unit frames."], true))
            page:AddCheckbox(L["Use the mUI font in Blizzard windows too"], On("fontEverywhere"),
                Setter("fontEverywhere", ns.ApplyGlobalFonts),
                Help(L["Windows, menus and tooltips. Turning it off needs a reload."], true))
            page:AddDropdown(L["Screen margin"], StageItems, Getter("screenMargin"), Setter("screenMargin"),
                Help(L["Distance of everything to the screen edge. The bars at the bottom centre keep room for the info bar when it sits there."], true))
            page:AddHeader(L["Colours & material"])
            page:AddDropdown(L["Background opacity"], function()
                return {
                    { value = "normal", label = L["Standard"] },
                    { value = "light", label = L["See-through"] },
                    { value = "transparent", label = L["Transparent"] },
                }
            end, function() return ns.db.panelOpacity or "normal" end, function(value)
                ns.db.panelOpacity = value
                ns.RefreshStyle()
            end, Help(L["All mUI backgrounds: windows, unit frames, bars, minimap and meters. Tooltips and menus stay readable."], true))
            -- a saved theme/material whose module is off shows what is really in use (class colour / iron)
            page:AddDropdown(L["Theme"], ThemeItems, function() return ns.THEMES[ns.db.theme] and ns.db.theme or "class" end,
                Setter("theme", ns.RefreshStyle))
            page:AddDropdown(L["Icons"], function() return { { value = "3d", label = "3D" }, { value = "flat", label = L["Flat"] } } end,
                function() return ns.db.iconStyle == "flat" and "flat" or "3d" end, Setter("iconStyle", ns.ApplyIconStyle),
                Help(L["Status and role icons on the unit and group frames."]))
            page:AddDropdown(L["Frame material"], function()
                local items = {}
                for _, m in ipairs(ns.MATERIAL_ORDER) do items[#items + 1] = { value = m[1], label = m[2] } end
                return items
            end,
                function() return ns.FRAME_MATERIALS[ns.db.frameMaterial] and ns.db.frameMaterial or "iron" end,
                Setter("frameMaterial"), RELOAD)
            page:AddDropdown(L["Action bar end caps"], function()
                return {
                    { value = "none", label = L["None"] },
                    { value = "blizzard", label = L["Blizzard original"] },
                    { value = "class", label = L["Class animals (mUI)"] },
                }
            end, Getter("actionBarArt"), Setter("actionBarArt", function() if ns.UpdateGryphons then ns.UpdateGryphons() end end),
                Help(L["Ornaments at both ends of the bottom action bars: Blizzard's gryphons (Horde: wyverns) or a painted animal for your class."]))
            page:AddDropdown(L["Accent colour"], function()
                return {
                    { value = "mui", label = L["mUI green"] },
                    { value = "class", label = L["Class colour (muted)"] },
                    { value = "blizzard", label = L["Class colour (Blizzard)"] },
                }
            end, function()
                local v = ns.db.classAccent
                return v == "blizzard" and "blizzard" or v and "class" or "mui"
            end, function(value)
                ns.db.classAccent = value == "blizzard" and "blizzard" or value == "class"
            end, Help(L["Lines, headings and selections."], true))
            if not ns.ModuleLoaded("Extras") then return end -- AFK screen and hardcore mode: Extras module
            page:AddHeader(L["Extras"])
            page:AddCheckbox(L["Cinema screen while AFK"], On("afkScreen"), Setter("afkScreen"),
                Help(L["Cinema bars slide in, the interface fades out and the camera slowly circles your character. Move or click to come back."]))
            if not (C_GameRules and C_GameRules.IsHardcoreActive and C_GameRules.IsHardcoreActive()) then
                page:Break() -- own row: the Test button sits at its right end
                local row = page:AddCheckbox(L["Hardcore mode (just for fun)"], Getter("hardcoreMode"), Setter("hardcoreMode"),
                    Help(L["When you die: dark screen, \"Try again\" logs you out after 20 seconds. \"Keep playing\" bottom right lets you carry on."]))
                local testButton = ns.UI.Button(row, L["Test"], function() ns.HardcoreTest() end, 80)
                testButton:SetHeight(20)
                testButton:SetPoint("RIGHT")
                testButton:SetFrameLevel(row:GetFrameLevel() + 5) -- above the checkbox's full-row click area
            end
        end,
    },
    {
        key = "unitframes", label = L["Unit frames"], group = L["Frames"], module = "UnitFrames", beta = true,
        build = function(page)
            page:AddTitle(L["Unit frames"], L["Player, target, target of target, focus, boss and battleground frames."])
            if ns.SettingsPreview then ns.SettingsPreview.Add(page, "unitframes") end
            -- the frame picked in the preview's switch: below are only its settings
            local view = ns.SettingsPreview and ns.SettingsPreview.UnitView and ns.SettingsPreview.UnitView() or "General"

            local AURA_FRAMES = {
                Player = { key = "Player", label = L["Player"], buffs = true },
                Target = { key = "Target", label = L["Target"], buffs = true, own = true },
                ToT = { key = "ToT", label = L["Target of target"], own = true },
                Focus = { key = "Focus", label = L["Focus"], buffs = 3, own = true },
                Boss = { key = "Boss", label = L["Boss frames"], buffs = 3, own = true },
                BG = { key = "BG", label = L["Battleground"], buffs = 3, own = true },
            }
            -- buffs and debuffs per row, each its own count; the fitting count stays "automatic" (nil)
            -- side frames (focus, boss, battleground): buffs and debuffs share one row of at most 12
            local ROW_MAX = 12
            local function Field(frame, kind, first, last)
                local key = frame.key
                local shared = frame.buffs == 3
                local function Auto()
                    local _, debuffs, buffs = 0, 7, 7
                    if ns.AuraRowInfo then _, debuffs, buffs = ns.AuraRowInfo(key) end
                    return kind == "Buffs" and buffs or debuffs
                end
                return {
                    isDefault = function() return ns.db["auraCount" .. kind .. key] == nil and ns.db["auraCount" .. key] == nil end,
                    reset = function()
                        ns.db["auraCount" .. kind .. key], ns.db["auraCount" .. key] = nil, nil
                        if ns.ApplyAuraCounts then ns.ApplyAuraCounts() end
                    end,
                    label = kind == "Buffs" and L["Buffs"] or L["Debuffs"],
                    items = function()
                        local top = last
                        if shared and kind == "Debuffs" and ns.AuraCountFor then
                            top = math.min(last, ROW_MAX - ns.AuraCountFor(key, "Buffs"))
                        end
                        local list = {}
                        for n = first, top do list[#list + 1] = { value = n, label = tostring(n) } end
                        return list
                    end,
                    get = function() return ns.AuraCountFor and ns.AuraCountFor(key, kind) or Auto() end,
                    set = function(value)
                        -- an old single count (both rows): keep what it meant for the other row first
                        if ns.db["auraCount" .. key] ~= nil and ns.AuraCountFor then
                            for _, other in ipairs({ "Buffs", "Debuffs" }) do
                                if ns.db["auraCount" .. other .. key] == nil then
                                    ns.db["auraCount" .. other .. key] = ns.AuraCountFor(key, other)
                                end
                            end
                            ns.db["auraCount" .. key] = nil
                        end
                        ns.db["auraCount" .. kind .. key] = value ~= Auto() and value or nil
                        -- more buffs on a shared row: the debuffs show what fits, the saved wish stays
                        -- (fewer buffs again bring it back)
                        if ns.ApplyAuraCounts then ns.ApplyAuraCounts() end -- live, no reload
                    end,
                }
            end
            -- one frame's aura rows: buffs | debuffs, and "only your debuffs" (on by default)
            local function AuraRows(p, frame)
                p:AddHeader(L["Auras"])
                local fields = {}
                if frame.buffs == true then fields[#fields + 1] = Field(frame, "Buffs", 1, 12) end
                if frame.buffs == 3 then fields[#fields + 1] = Field(frame, "Buffs", 0, 3) end
                fields[#fields + 1] = Field(frame, "Debuffs", 1, 12)
                p:AddCountPair(L["Per row"], fields)
                if frame.own then
                    local key = frame.key
                    p:AddCheckbox(L["Only your debuffs"], function() return ns.db["auraOwn" .. key] ~= false end,
                        function(on)
                            ns.db["auraOwn" .. key] = (not on) and false or nil -- nil = default (on)
                            if ns.ApplyOwnDebuffs then ns.ApplyOwnDebuffs() end
                        end)
                end
            end
            -- player and target share size, texts and portrait
            -- texts and portrait of player and target: General holds the defaults, each frame may differ
            local function HealthItems()
                return {
                    { value = "value", label = L["Value (941)"] },
                    { value = "percent", label = L["Percent (85 %)"] },
                    { value = "both", label = L["Value and percent"] },
                    { value = "max", label = L["Value / max"] },
                    { value = "off", label = L["Off"] },
                }
            end
            local function PowerItems()
                return { { value = "off", label = L["Off"] }, { value = "value", label = L["Value"] }, { value = "percent", label = L["Percent"] } }
            end
            local function PowerColorItems()
                return { { value = "white", label = L["White"] }, { value = "power", label = L["Colour of the resource"] } }
            end
            local function OnOffItems() return { { value = "on", label = L["On"] }, { value = "off", label = L["Off"] } } end
            -- player and target share size, texts and portrait (defaults)
            local function BarRows(p)
                p:AddDropdown(L["Size of player and target"], FrameStageItems, Getter("frameSize"), Setter("frameSize"),
                    WithDefault("frameSize", Help(L["Pet, target of target and focus grow with them."], true)))
                p:AddDropdown(L["Health text"], HealthItems, Getter("healthText"), Setter("healthText", ns.ApplyUnitTexts), WithDefault("healthText"))
                p:AddDropdown(L["Power text"], PowerItems, Getter("powerText"), Setter("powerText", ns.ApplyUnitTexts),
                    WithDefault("powerText", Help(L["Mana, rage or energy, small in the corner of the health bar."])))
                p:AddDropdown(L["Power text colour"], PowerColorItems, Getter("powerTextColor"), Setter("powerTextColor", ns.ApplyUnitTexts), WithDefault("powerTextColor"))
                p:AddCheckbox(L["3D portrait in the health bar"], Getter("barPortrait"), Setter("barPortrait", ns.ApplyBarPortraits),
                    Help(L["The character model, zoomed to the head, faint inside the bar."]))
            end
            -- one frame's own value or General's: first entry "Default (<General's value>)"
            -- bool: stored as true/false, shown as On/Off
            local function FrameDropdown(p, key, label, name, items, apply, fallback, bool)
                local function General()
                    local v = ns.db[name]
                    if bool then return v and "on" or "off" end
                    if v == nil then return fallback end
                    return v
                end
                p:AddDropdown(label, function()
                    local list, current = items(), General()
                    local shown = tostring(current)
                    for _, e in ipairs(list) do if e.value == current then shown = e.label end end
                    table.insert(list, 1, { value = "general", label = L["Default (%s)"]:format(shown) })
                    return list
                end, function()
                    local v = ns.db[name .. key]
                    if v == nil then return "general" end
                    if bool then return v and "on" or "off" end
                    return v
                end, function(value)
                    if value == "general" then ns.db[name .. key] = nil
                    elseif bool then ns.db[name .. key] = value == "on"
                    else ns.db[name .. key] = value end
                    if apply then apply() end
                    if p:IsVisible() then p:Refresh() end -- the preview follows
                end, { default = "general" })
            end
            local function FrameRows(p, key)
                FrameDropdown(p, key, L["Health text"], "healthText", HealthItems, ns.ApplyUnitTexts, "value")
                FrameDropdown(p, key, L["Power text"], "powerText", PowerItems, ns.ApplyUnitTexts, "off")
                FrameDropdown(p, key, L["Power text colour"], "powerTextColor", PowerColorItems, ns.ApplyUnitTexts, "white")
                FrameDropdown(p, key, L["3D portrait"], "barPortrait", OnOffItems, ns.ApplyBarPortraits, nil, true)
            end

            -- name formats (Forever names have a surname); frames can pick their own or follow General
            local function NameItems(withGeneral)
                local list = {
                    { value = "full", label = L["First and last name"] },
                    { value = "first", label = L["First name only"] },
                    { value = "last", label = L["Last name only"] },
                    { value = "firstInitial", label = L["Koratal R."] },
                    { value = "initialLast", label = L["K. Rabenruf"] },
                }
                if withGeneral then
                    -- "Default (First name only)": follows General, shows what that is right now
                    local current = ns.db.nameFormat or "first"
                    local shown = current
                    for _, e in ipairs(list) do if e.value == current then shown = e.label end end
                    table.insert(list, 1, { value = "general", label = L["Default (%s)"]:format(shown) })
                end
                return list
            end
            local function NameRow(p, key)
                if not ns.IS_FOREVER then return end
                p:AddDropdown(L["Name"], function() return NameItems(true) end,
                    function() return ns.db["nameFormat" .. key] or "general" end,
                    function(value)
                        ns.db["nameFormat" .. key] = value ~= "general" and value or nil
                        ns.UpdateNameTags()
                        if p:IsVisible() then p:Refresh() end -- the preview shows the new name
                    end, { default = "general" })
            end
            local SECTIONS = {
                -- what several frames share
                General = function(p)
                    if ns.IS_FOREVER then
                        p:AddDropdown(L["Names"], function() return NameItems() end, function() return ns.db.nameFormat or "first" end, function(value)
                            ns.db.nameFormat = value
                            ns.UpdateNameTags()
                        end, WithDefault("nameFormat", Help(L["All frames and the nameplates."])))
                    end
                    p:AddHeader(L["Player and target"])
                    BarRows(p)
                end,
                Player = function(p)
                    NameRow(p, "Player")
                    FrameRows(p, "Player")
                    AuraRows(p, AURA_FRAMES.Player)
                    p:AddHeader(L["Cast bar"])
                    p:AddDropdown(L["Cast bar"], function()
                        return { { value = "simple", label = L["Simple"] }, { value = "full", label = L["Full"] } }
                    end, Getter("castbar"), Setter("castbar"),
                        WithDefault("castbar", Help(L["Simple: just the bar. Full: with a global cooldown line and tick marks on channelled spells."])))
                    if ns.LayoutFlag("healerGroups") then
                        p:AddNote(L["Healer layout: the cast bar always sits above the action bars."])
                    else
                        p:AddDropdown(L["Cast bar position"], function()
                            return { { value = "frame", label = L["In the player frame"] }, { value = "bars", label = L["Above the action bars"] } }
                        end, function() return ns.CastbarAboveBars() and "bars" or "frame" end,
                            Setter("castbarSpot", function() ns.AfterCombat(ns.PlacePlayerCastbar) end))
                    end
                    p:AddHeader(L["Helpers"])
                    if ns.IS_FOREVER then
                        p:AddCheckbox(L["Show swing timer"], On("swingTimer"), Setter("swingTimer", ns.UpdateSwingTimer),
                            Help(L["Thin bars below the main bar that fill up until your next automatic hit: Auto Shot or wand, main hand and off hand. Only while you attack. Test mode shows all three."]))
                    end
                    if ns.IS_FOREVER and ({ MAGE = true, PRIEST = true, DRUID = true, PALADIN = true })[select(2, UnitClass("player"))] then
                        p:AddCheckbox(L["Buff nearby players"], On("buffHelper"), Setter("buffHelper", ns.UpdateBuffHelper),
                            Help(L["Button at the top of the notifications: the next player nearby or in your group who lacks your buff. Click or key binding buffs them, then the next comes up. Hidden in combat."]))
                    end
                    if ns.IS_FOREVER and select(2, UnitClass("player")) == "HUNTER" then
                        p:AddCheckbox(L["Show pet helper"], On("petHelper"), Setter("petHelper", ns.UpdatePetHelper),
                            Help(L["Paw left of your pet frame: colour shows its mood, click feeds it with suitable food from your bags. One notification when its mood drops."]))
                    end
                    p:AddDropdown(L["Threat bar"], function()
                        return {
                            { value = "group", label = L["In a group or with a pet"] },
                            { value = "always", label = L["Always (also solo)"] },
                            { value = "hidden", label = L["Hidden"] },
                        }
                    end,
                        function() return ns.db.threatBar or "group" end,
                        function(value) ns.db.threatBar = value; if ns.UpdateThreatBar then ns.UpdateThreatBar() end end,
                        WithDefault("threatBar", Help(L["Below the main bar, in combat only. The fuller and redder, the closer the aggro gets to the wrong player. Pulsing red: wrong aggro."])))
                    -- Ammo & reagents only exist in Forever (preview everywhere)
                    p:AddHeader(L["Class reagents"])
                    if ns.IS_FOREVER then
                        p:AddCheckbox(L["Show class reagents"], On("ammoCounter"), Setter("ammoCounter", ns.UpdateAmmoCounter),
                            Help(L["Ammunition and spell reagents of your class (soul shards, runes, candles …) next to the player frame. Warns when they run low."]))
                    else
                        p:AddNote(L["Only in WoW Forever – Retail has no ammunition or reagents like these."])
                    end
                    -- which reagents are shown - own class only
                    local _, myClass = UnitClass("player")
                    local entries = {}
                    for index, reagent in ipairs(ns.CLASS_REAGENTS[myClass] or {}) do
                        local key = ns.ReagentKey(reagent)
                        entries[#entries + 1] = {
                            label = reagent.ammo and L["Ammunition"] or (C_Item.GetItemNameByID(reagent.item) or ("Item " .. reagent.item)),
                            get = function() return ns.ReagentShown(reagent, index) end,
                            set = function(value)
                                ns.db.reagentShow[key] = value
                                if ns.UpdateAmmoCounter then ns.UpdateAmmoCounter() end
                            end,
                        }
                    end
                    if #entries > 0 then
                        p:AddCheckboxGrid(entries, 2, nil, "complete")
                    else
                        p:AddNote(L["Your class doesn't use reagents."])
                    end
                end,
                Target = function(p)
                    NameRow(p, "Target")
                    FrameRows(p, "Target")
                    p:AddCheckbox(L["Execute line"], On("executeLine"), Setter("executeLine", ns.UpdateExecuteLines),
                        Help(L["Line in the health bar of your target and enemy nameplates where your execute ability becomes usable (e.g. 20 % or 35 %). Only if your class has one."]))
                    AuraRows(p, AURA_FRAMES.Target)
                    p:AddHeader(L["Friendly target"])
                    p:AddDropdown(L["Buffs"], function()
                        return {
                            { value = "off", label = L["Off"] },
                            { value = "short", label = L["Under 5 min"] },
                            { value = "all", label = L["All"] },
                        }
                    end, function() return ns.db.friendBuffsTarget or "short" end, Setter("friendBuffsTarget", ns.ApplyFriendBuffs),
                        WithDefault("friendBuffsTarget", Help(L["Under 5 min: HoTs, shields and procs, without the long class buffs."])))
                    p:AddDropdown(L["Count"], function()
                        local list = {}
                        for n = 1, 4 do
                            list[#list + 1] = { value = n, label = (n == 1 and L["%d (1 row)"] or L["%d (%d rows)"]):format(n * 8, n) }
                        end
                        return list
                    end, function() return ns.db.friendBuffRowsTarget or 1 end, Setter("friendBuffRowsTarget", ns.ApplyFriendBuffs),
                        WithDefault("friendBuffRowsTarget"))
                end,
                ToT = function(p)
                    NameRow(p, "ToT")
                    AuraRows(p, AURA_FRAMES.ToT)
                end,
                Focus = function(p)
                    NameRow(p, "Focus")
                    AuraRows(p, AURA_FRAMES.Focus)
                end,
                Boss = function(p)
                    NameRow(p, "Boss")
                    p:AddDropdown(L["Size of boss frames"], StageItems, Getter("bossSize"), Setter("bossSize"), WithDefault("bossSize", RELOAD))
                    AuraRows(p, AURA_FRAMES.Boss)
                end,
                BG = function(p)
                    NameRow(p, "BG")
                    AuraRows(p, AURA_FRAMES.BG)
                end,
            }
            local first = #(page.index or {}) + 1
            SECTIONS[view](page)
            for i = first, #(page.index or {}) do page.index[i].view = view end
            -- the other frames' rows: in the index only (search, preview clicks); a jump switches the frame
            local function Recorder(viewKey)
                local function Note(label)
                    if type(label) == "string" then
                        page.index[#page.index + 1] = { label = label, rank = page.tierLabels and page.tierLabels[label] or 1, view = viewKey }
                    end
                end
                local stub = setmetatable({}, { __index = function() return function() end end })
                return setmetatable({}, { __index = function(_, name)
                    return function(_, label, entries)
                        if name ~= "AddHeader" and name ~= "AddNote" then Note(label) end
                        if type(label) == "table" then for _, e in ipairs(label) do Note(e.label) end end
                        if name == "AddChecksRow" and type(entries) == "table" then for _, e in ipairs(entries) do Note(e.label) end end
                        return stub
                    end
                end })
            end
            page.index = page.index or {}
            for viewKey, build in pairs(SECTIONS) do
                if viewKey ~= view then build(Recorder(viewKey)) end
            end
        end,
    },
    {
        key = "groupframes", label = L["Group & raid"], module = "UnitFrames", beta = true,
        build = function(page)
            page:AddTitle(L["Group & raid"], L["Party and raids up to 15 players sit next to the player frame. Raids from 16 players sit bottom left above the chat."])
            if ns.SettingsPreview then ns.SettingsPreview.Add(page, "groupframes") end
            page:AddCheckbox(L["mUI group frames"], On("groupFrames"), Setter("groupFrames"),
                Help(L["Each group a column, you included. Shows boss debuffs, debuffs you can dispel, aggro (red border), missing buffs of your class, absorbs, role, leader, ready check and range."], true))
            page:AddCheckbox(L["Show group frames when solo"], Getter("groupSolo"), Setter("groupSolo"), RELOAD)
            page:AddCheckbox(L["mUI group tools"], On("groupManager"), Setter("groupManager"),
                Help(L["Replaces Blizzard's raid leader bar on the left edge: ready check, role check, countdown, markers, pings and leave group."], true))
            page:AddHeader(L["Helpers"])
            page:AddCheckbox(L["Accept invites from friends and guild"], Getter("autoInvite"), Setter("autoInvite"),
                Help(L["Battle.net friends, friends and guild members only. Invites from anyone else still ask."]))
            if ns.ModuleLoaded("Extras") then -- Core/Comfort.lua
                page:AddCheckbox(L["Accept summons"], Getter("autoSummon"), Setter("autoSummon"),
                    Help(L["Out of combat, after 5 seconds. Decline the pop-up to stop it."]))
                page:AddCheckbox(L["Accept resurrections"], Getter("autoResurrect"), Setter("autoResurrect"),
                    Help(L["Not while the caster is still fighting."]))
                page:AddCheckbox(L["Decline duels"], Getter("declineDuels"), Setter("declineDuels"),
                    Help(L["Friends and guild members can still ask."]))
            end
            page:AddCheckbox(L["Ready check: remind me of missing food, flask and rune"], On("readyCheckReminder"),
                Setter("readyCheckReminder"))
            if ns.BuildGroupSettings then ns.BuildGroupSettings(page, { Help = Help }) end
        end,
    },
    {
        key = "nameplates", label = L["Nameplates"], module = "Nameplates",
        build = function(page)
            page:AddTitle(L["Nameplates"], ns.IS_FOREVER -- Forever: no Mythic+
                and L["Enemy plates with priority colours, interrupt-ready cast bar and your debuffs. Friendly plates show names only."]
                or L["Enemy plates with priority colours, interrupt-ready cast bar, Mythic+ percentage and your debuffs. Friendly plates show names only."])
            if ns.SettingsPreview then ns.SettingsPreview.Add(page, "nameplates") end
            page:AddCheckbox(ModuleLabel(L["mUI nameplates"], "nameplates"), On("nameplates"), Setter("nameplates"), RELOAD)
            page:Break() -- the module switch stays on its own (never greyed out)
            -- Display: Blizzard's own nameplate toggles in one place (take effect immediately)
            page:AddHeader(L["Show"])
            local rareRow = #page.items + 1
            page:AddCheckbox(L["Rare and elite symbol"], On("plateClassification"), Setter("plateClassification"),
                Help(L["Blizzard's star or dragon in front of the name. Elite only outside dungeons and raids – almost everything is elite there."]))
            LockForOther(page, "nameplates", rareRow, rareRow)
            -- one checkbox can set several Blizzard CVars (e.g. companions, guardians, minions, totems)
            local function CVarCheck(label, ...)
                local cvars = { ... }
                return {
                    label = label,
                    get = function() return C_CVar.GetCVarBool(cvars[1]) end,
                    set = function(on)
                        ns.AfterCombat(function()
                            for _, cvar in ipairs(cvars) do
                                if C_CVar.GetCVar(cvar) then C_CVar.SetCVar(cvar, on and "1" or "0") end
                            end
                        end)
                    end,
                }
            end
            page:AddCheckboxGrid({
                CVarCheck(L["Friendly players"], "nameplateShowFriendlyPlayers"),
                CVarCheck(L["Friendly NPCs"], "nameplateShowFriendlyNpcs"),
                CVarCheck(L["Players' companions"], "nameplateShowFriendlyPlayerPets"),
                CVarCheck(L["Always show (otherwise only in combat)"], "nameplateShowAll"),
                CVarCheck(L["Enemies"], "nameplateShowEnemies"),
                CVarCheck(L["Enemy pets and minions"], "nameplateShowEnemyPets", "nameplateShowEnemyGuardians",
                    "nameplateShowEnemyMinions", "nameplateShowEnemyTotems"),
                CVarCheck(L["Minor enemies"], "nameplateShowEnemyMinus"),
            }, 2)
            local aurasFirst = #page.items + 1
            page:AddHeader(L["Buffs & debuffs"])
            page:AddCheckbox(L["Only your debuffs"], On("npOwnDebuffs"), Setter("npOwnDebuffs", ns.ApplyPlateAuras),
                Help(L["On enemies. Off: debuffs from other players too, in gray after your own."]))
            page:AddCheckbox(L["All buffs"], Getter("npAllBuffs"), Setter("npAllBuffs", ns.ApplyPlateAuras),
                Help(L["On enemies. Off: only important buffs and ones you can remove."]))
            LockForOther(page, "nameplates", aurasFirst)
            -- Names above everything you can't attack
            local namesFirst = #page.items + 1
            page:AddHeader(L["Names"])
            page:AddCheckbox(L["mUI names instead of Blizzard names"], On("npMuiNames"), function(on)
                if ns.SetMuiNames then ns.SetMuiNames(on) end
            end, Help(L["Off: Blizzard's own names above characters and NPCs, as in the original. Takes effect right away."]))
            page:AddDropdown(L["Name size"], StageItems, function() return ns.db.npNameSize or "medium" end, function(value)
                ns.db.npNameSize = value
                if ns.RefreshNamePlates then ns.RefreshNamePlates() end
            end)
            page:AddCheckbox(L["Title below NPC names"], On("npNpcTitle"), Setter("npNpcTitle", ns.RefreshNamePlates))
            page:AddCheckbox(L["Owner below companions"], On("npPetOwner"), Setter("npPetOwner", ns.RefreshNamePlates))
            LockForOther(page, "nameplates", namesFirst)
        end,
    },
    {
        key = "auras", label = L["Buffs & debuffs"], module = "UnitFrames",
        build = function(page)
            local function Live(key) return Setter(key, ns.RefreshAurasDemo) end -- preview shows changes immediately
            page:AddTitle(L["Buffs & debuffs"], L["Your buffs and debuffs left of the minimap. The preview shows changes right away."])
            page:AddHeader(L["Left of the minimap"])
            -- buffs start at the smallest step: Standard, then two larger ones
            page:AddDropdown(L["Buff size"], function()
                return { { value = "small", label = L["Standard"] }, { value = "medium", label = L["Large"] },
                    { value = "large", label = L["Very large"] } }
            end, Getter("auraBuffSize"), Live("auraBuffSize"), RELOAD)
            page:AddDropdown(L["Debuff size"], StageItems, Getter("auraDebuffSize"), Live("auraDebuffSize"), RELOAD)
            page:AddDropdown(L["Time remaining"], AuraTimeItems, Getter("auraTime"), Live("auraTime"), RELOAD)

            -- Hidden spells: by ID or name, applied right away (candidate filters, Core/Style.lua)
            page:AddHeader(L["Hidden spells"])
            local list
            page:AddInput(L["Spell ID or name"], L["Add"], function(text)
                text = strtrim(text or "")
                if text == "" then return end
                local id = tonumber(text)
                if not id then
                    local info = C_Spell.GetSpellInfo(text)
                    id = info and info.spellID
                end
                if not (id and C_Spell.GetSpellName(id)) then
                    ns.Print(L["Unknown spell. Enter its ID (Settings > Tooltip > Show IDs shows it)."])
                    return
                end
                ns.db.auraHidden = ns.db.auraHidden or {}
                ns.db.auraHidden[id] = true
                ns.ApplyHiddenAuras()
                if list then list:Refresh() end
                return true
            end, Help(L["Works on debuffs on enemies and on buffs on you and your group. Debuffs on you and buffs on enemies can't be hidden (Blizzard). Every rank of a spell has its own ID."]))
            if page:Visible("complete") then -- list of hidden spells and where it applies
                local LINE = 24
                list = page:Row(LINE * 5 + 8)
                UI.Inset(list)
                local area = UI.ScrollArea(list)
                area:SetPoint("TOPLEFT", 6, -4)
                area:SetPoint("BOTTOMRIGHT", -14, 4)
                local empty = UI.Text(list, 12, "LEFT", UI.MUTED)
                empty:SetPoint("TOPLEFT", 10, -10)
                empty:SetText(L["No spells hidden"])
                local lines = {}
                function list:Refresh()
                    local ids = {}
                    for id in pairs(ns.db.auraHidden or {}) do ids[#ids + 1] = id end
                    table.sort(ids, function(a, b) return (C_Spell.GetSpellName(a) or "") < (C_Spell.GetSpellName(b) or "") end)
                    for _, line in ipairs(lines) do line:Hide() end
                    for i, id in ipairs(ids) do
                        local line = lines[i]
                        if not line then
                            line = CreateFrame("Frame", nil, area.child)
                            line:SetHeight(LINE)
                            line.icon = line:CreateTexture(nil, "ARTWORK")
                            line.icon:SetSize(18, 18)
                            line.icon:SetPoint("LEFT", 2, 0)
                            line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                            line.name = UI.Text(line, 12, "LEFT")
                            line.name:SetPoint("LEFT", line.icon, "RIGHT", 8, 0)
                            line.id = UI.Text(line, 11, "RIGHT", UI.MUTED)
                            line.remove = UI.IconButton(line, "Close", nil, 20)
                            line.remove:SetPoint("RIGHT")
                            line.id:SetPoint("RIGHT", line.remove, "LEFT", -8, 0)
                            lines[i] = line
                        end
                        line:ClearAllPoints()
                        line:SetPoint("TOPLEFT", 0, -(i - 1) * LINE)
                        line:SetPoint("RIGHT", area, "RIGHT")
                        line.icon:SetTexture(C_Spell.GetSpellTexture(id) or 134400)
                        line.name:SetText(C_Spell.GetSpellName(id) or ("#" .. id))
                        line.id:SetText(id)
                        ns.SetScript(line.remove, "OnClick", "OnClick Options.lua:907", function()
                            if ns.db.auraHidden then ns.db.auraHidden[id] = nil end
                            ns.ApplyHiddenAuras()
                            list:Refresh()
                        end)
                        line:Show()
                    end
                    empty:SetShown(#ids == 0)
                    area:SetContentHeight(#ids * LINE)
                end
                local function Area(key)
                    return { get = function() return ns.HiddenAuraArea(key) end, set = function(on)
                        ns.db.auraHiddenIn = ns.db.auraHiddenIn or {}
                        ns.db.auraHiddenIn[key] = on
                        ns.ApplyHiddenAuras()
                    end }
                end
                local areas = { Area("frames"), Area("player") }
                areas[1].label, areas[2].label = L["Unit frames"], L["Left of the minimap"]
                if ns.ModuleLoaded("Nameplates") then
                    areas[3] = Area("plates")
                    areas[3].label = L["Nameplates"]
                end
                page:AddCheckboxGrid(areas, 3)
            end
        end,
    },
    {
        key = "tooltip", label = L["Tooltip"], module = "Tooltip",
        build = function(page)
            local function Live(key) return Setter(key, ns.RefreshTooltipDemo) end
            page:AddTitle(L["Tooltip"], L["What tooltips show and where they appear."])
            if ns.SettingsPreview then ns.SettingsPreview.Add(page, "tooltip") end
            page:AddDropdown(L["Position"], TooltipAnchorItems, Getter("tooltipAnchor"), Live("tooltipAnchor"))
            page:AddCheckbox(L["Hide in combat"], Getter("tooltipHideInCombat"), Live("tooltipHideInCombat"),
                Help(L["Hold Shift to show it anyway."]))
            page:AddCheckbox(L["Compared item on the tooltip's spot"], On("tooltipCompareSwap"), Setter("tooltipCompareSwap"),
                Help(L["When comparing, the item you look at moves aside and your equipped item takes the tooltip's spot. Off: like Blizzard."]))
            page:AddHeader(L["Content"])
            page:AddCheckbox(L["Show who cast buffs and debuffs"], On("tooltipAuraSource"), Setter("tooltipAuraSource"),
                Help(L["Adds “From: name” to aura tooltips, also when you're not in a group. Not for Blizzard's own buff bar at the top right (its tooltip is protected)."]))
            page:AddCheckbox(L["Show IDs"], On("tooltipIDs"), Live("tooltipIDs"),
                Help(L["Spells, items, NPCs. Handy for WeakAuras and macros."]))
            page:AddCheckbox(L["Item count on your characters"], On("altItemCount"), Setter("altItemCount"),
                Help(L["Bags, bank and mail of all your characters. Bank and mail as of your last visit."]))
            if ns.IS_FOREVER then
                page:AddCheckbox(L["Stat gains"], On("tooltipStatGains"), Setter("tooltipStatGains"),
                    Help(L["Behind Strength, Agility, Stamina and Intellect on items: what they bring you, e.g. crit, attack power or health."]))
                page:AddCheckbox(L["Auction house price"], On("ahTooltipPrice"), Setter("ahTooltipPrice"),
                    Help(L["Cheapest price from your last scan or search, for your server and faction."]))
            end
            page:AddCheckbox(L["Rare and elite behind NPC names"], On("tooltipClassification"), Live("tooltipClassification"))
            page:AddHeader(L["Players"])
            page:AddCheckbox(L["Class icon"], On("tooltipClassIcon"), Live("tooltipClassIcon"))
            page:AddCheckbox(L["Item level"], On("tooltipItemLevel"), Live("tooltipItemLevel"))
            if not ns.IS_FOREVER then -- Forever: no Mythic+
                page:AddCheckbox(L["Mythic+ rating"], On("tooltipMythic"), Live("tooltipMythic"))
            end
            page:AddCheckbox(L["Target"], On("tooltipTarget"), Live("tooltipTarget"))
            page:AddHeader(L["Items"])
            page:AddDropdown(L["Position of mUI's lines"], LinesPositionItems,
                Getter("tooltipLinesPosition"), Setter("tooltipLinesPosition"),
                Help(L["Where mUI's lines go in item tooltips: upgrade rating, auction house price, wishlist and item count. Top: right after the item's own lines, above other addons. Bottom: below the lines of other addons."]))
        end,
    },
    -- Action bars: tabs like the design (General, main bars, extra bars, micro menu, key bindings)
    {
        key = "actionbars", label = L["Action bars"], module = "ActionBars",
        build = function(page)
            page:AddTitle(L["Action bars"], L["Arrangement and helpers for all bars."])
            page:AddHeader(L["Arrangement"])
            -- the module switch itself (was on the Modules page): off = Blizzard's or another addon's bars
            page:AddCheckbox(ModuleLabel(L["mUI action bars"], "actionBarModule"), On("actionBarModule"), Setter("actionBarModule"), RELOAD)
            local first = #page.items + 1
            page:AddDropdown(L["Arrangement"], function()
                return {
                    { value = "center", label = L["Centre (2 × 6)"] },
                    { value = "stacked", label = L["Stacked (3 × 12 at the bottom)"] },
                }
            end, Getter("barVariant"), Setter("barVariant"),
                Help(L["Centre: main bar between player and target. Stacked: three rows of 12 at the bottom. The healer layout is always stacked."], true))
            page:AddHeader(L["Helpers"])
            page:AddCheckbox(L["Mouseover casting"], Getter("mouseoverHeal"), Setter("mouseoverHeal", ns.ApplyMouseoverCast),
                Help(L["Spells go to the unit under the mouse (e.g. a group frame) without targeting it. Same switch as Blizzard's mouseover cast."]))
            page:AddCheckbox(L["Attack with abilities"], On("attackWithAbilities"), Setter("attackWithAbilities", ns.ApplyAttackWithAbilities),
                Help(L["Attack spells on your bars also start auto attack, like in Retail. Out of mana or energy you keep hitting. Crowd control like Sap or Polymorph stays out."]))
            if ns.IS_FOREVER then
                page:AddCheckbox(L["Mark old spell ranks"], On("spellRanks"), Setter("spellRanks", ns.RefreshSpellRanks),
                    Help(L["Small golden arrow on buttons whose spell has a higher rank you already know, and one notification when you learn one – click it to update your bars."]))
                page:AddCheckbox(L["Use new ranks automatically"], On("autoSpellRanks"), Setter("autoSpellRanks"),
                    Help(L["A newly learned rank replaces the previous highest rank on your bars. Older ranks you keep on purpose stay."]))
                page:AddCheckbox(L["Put new spells on free slots"], On("autoPlaceSpells"), Setter("autoPlaceSpells"),
                    Help(L["A newly learned spell goes to the first free slot, main bar first."]))
                if select(2, UnitClass("player")) == "HUNTER" then
                    page:AddCheckbox(L["Speed aspect pulses"], On("aspectIndicator"), Setter("aspectIndicator", ns.UpdateAspectIndicator),
                        Help(L["The button of Aspect of the Cheetah or the Pack pulses while it is up, so you don't forget it. Faster when a fight starts."]))
                end
            end
            LockForOther(page, "actionBarModule", first)
        end,
    },
    {
        key = "actionbars_main", label = L["Main bars"], module = "ActionBars",
        build = function(page)
            page:AddTitle(L["Main bars"], L["When each bar is visible and which texts its buttons show."])
            local first = #page.items + 1
            page:AddHeader(L["Visibility"])
            BarRows(page, { "bar1", "bar2", "bar3", "bar4", "bar5", "petbar", "stancebar" })
            LockForOther(page, "actionBarModule", first)
        end,
    },
    {
        key = "actionbars_extra", label = L["Extra bars"], module = "ActionBars",
        build = function(page)
            page:AddTitle(L["Extra bars"], L["The side bars: visible or hidden, number of buttons."])
            local first = #page.items + 1
            page:AddHeader(L["Visibility"])
            BarRows(page, { "bar6", "bar7", "bar8" })
            LockForOther(page, "actionBarModule", first)
        end,
    },
    {
        key = "microbar", label = L["Micro menu"], module = "ActionBars",
        build = function(page)
            page:AddTitle(L["Micro menu"], L["The menu buttons and the buttons of your other addons."])
            local first = #page.items + 1
            page:AddHeader(L["Micro menu"])
            page:AddDropdown(L["Visibility"], VisibilityItems,
                function() return ns.VisibilityMode(ns.db.microMenu) end,
                function(value) ns.db.microMenu = value; ns.UpdateMicroMenu() end)
            page:AddHeader(L["Addon buttons"])
            page:AddDropdown(L["Visibility"], VisibilityItems,
                function() return ns.VisibilityMode(ns.db.addonBar) end,
                function(value) ns.db.addonBar = value; if ns.UpdateAddonBar then ns.UpdateAddonBar() end end,
                Help(L["The minimap buttons of your other addons, as a row above the micro menu."]))
            -- show/hide each addon individually (list as of opening)
            for _, entry in ipairs(ns.AddonBarEntries and ns.AddonBarEntries() or {}) do
                page:AddCheckbox(entry.label,
                    function() return not ns.db.addonBarHidden[entry.key] end,
                    function(value)
                        ns.db.addonBarHidden[entry.key] = (not value) or nil
                        ns.UpdateAddonBar()
                    end, { tier = "complete" })
            end
            LockForOther(page, "actionBarModule", first)
        end,
    },
    {
        key = "keybinds", label = L["Key bindings"], module = "ActionBars",
        build = function(page)
            page:AddTitle(L["Key bindings"], L["Assign keys right on your bars."])
            page:AddHeader(L["Key bindings"])
            page:AddButton(L["Assign keys"], function() if ns.ToggleKeyBind then ns.ToggleKeyBind() end end)
            page:AddNote(L["Hover a button and press a key. Esc clears the binding. Also /mui kb."])
            page:AddHeader(L["Text on the buttons"])
            page:AddDropdown(L["Key binding text size"], function()
                return { { value = "small", label = L["Small"] }, { value = "medium", label = L["Standard"] }, { value = "large", label = L["Large"] } }
            end, Getter("actionBarFont"), Setter("actionBarFont", function() if ns.ApplyActionBarTexts then ns.ApplyActionBarTexts() end end))
        end,
    },
    {
        key = "minimap", label = L["Minimap & info bar"], module = "Minimap", new = "0.9.24", -- pet experience
        build = function(page)
            page:AddTitle(L["Minimap & info bar"], L["The minimap and everything attached to it."])
            page:AddDropdown(L["Minimap size"], function()
                return {
                    { value = "small", label = L["Small"] },
                    { value = "medium", label = L["Standard"] },
                    { value = "large", label = L["Large"] },
                }
            end, function() return ns.db.minimapSize or "medium" end, Setter("minimapSize"), RELOAD)
            page:AddDropdown(L["Texts and icons"], AlwaysOrHover, Getter("minimapExtras"), Setter("minimapExtras"),
                Help(L["Zone, clock, coordinates, tracking, addon menu and overview on the minimap."]))
            page:AddHeader(L["Progress bars"])
            -- each progress bar has its own visibility (house favour follows reputation)
            for _, bar in ipairs({ { "mode", L["Experience"] }, { "petMode", L["Pet experience"], { new = "0.9.24" } }, { "repMode", L["Reputation"] }, { "honorMode", L["Honor"] } }) do
                local field = bar[1]
                if field ~= "petMode" or ns.IS_FOREVER then page:AddDropdown(bar[2], VisibilityItems,
                    function() return ns.VisibilityMode(ns.db.xpBar[field]) end,
                    function(value)
                        ns.db.xpBar[field] = value
                        ns.UpdateXPBar()
                        ns.UpdateTrackingBars()
                    end, bar[3]) end
            end
            page:AddDropdown(L["Quest XP"], QuestXPItems,
                function() return ns.db.xpBar.quests end,
                function(value) ns.db.xpBar.quests = value; ns.UpdateXPBar() end,
                Help(L["Shows the experience you would get from your quests as a lighter part of the bar."]))
            page:AddCheckbox(L["Show flight time"], On("flightTimer"), Setter("flightTimer"),
                Help(L["Bar at the top centre while you fly: destination and time left. The first flight on a route counts up, mUI then remembers its duration (for all characters)."]))
            if ns.IS_FOREVER and ns.ModuleLoaded("Map") then -- Map/FlightMap.lua
                page:AddCheckbox(L["Quest turn-ins on the flight map"], function() return ns.db.flightTurnIns ~= false end,
                    Setter("flightTurnIns"), { help = L["Finished quests show a question mark where you turn them in, so you know where to fly."], new = "0.9.15" })
            end
            page:AddHeader(L["Info bar"])
            page:AddDropdown(L["Visibility"], VisibilityItems,
                function() return ns.VisibilityMode(ns.db.infoBar.mode) end,
                function(value) ns.db.infoBar.mode = value; ns.UpdateInfoBar() end)
            page:AddDropdown(L["Position"], function() return { { value = "bottom", label = L["Bottom"] }, { value = "top", label = L["Top"] } } end,
                function() return ns.db.infoBar.position == "top" and "top" or "bottom" end,
                function(value)
                    ns.db.infoBar.position = value
                    -- everything at the top moves below the bar there, or back up (ns.TopMargin)
                    if ns.Relayout then ns.Relayout() elseif ns.PlaceInfoBar then ns.PlaceInfoBar() end
                end, { new = "0.9.16", help = L["Shift+drag a field on the bar to change the order."] })
            local fields = {}
            for _, entry in ipairs({
                { "gold", L["Gold"] }, { "bags", L["Bags"] }, { "durability", L["Durability"] }, { "fps", "FPS" },
                { "spec", L["Spec"] }, { "guild", L["Guild"] }, { "friends", L["Friends"] }, { "time", L["Time"] }, { "volume", L["Volume"], "0.9.17" },
                ns.IS_FOREVER and { "weaponskill", L["Weapon skill"] } or nil,
            }) do
                local key = entry[1]
                fields[#fields + 1] = {
                    label = entry[2], new = entry[3],
                    get = function() return ns.db.infoBar.fields[key] end,
                    set = function(value) ns.db.infoBar.fields[key] = value; ns.UpdateInfoBar() end,
                }
            end
            -- fields of plugins and of other addons (LibDataBroker), after mUI's own
            for _, entry in ipairs(ns.InfoBarExtraFields and ns.InfoBarExtraFields() or {}) do
                local key = entry.key
                fields[#fields + 1] = {
                    label = entry.label,
                    get = function() return ns.InfoBarFieldOn(key) end,
                    set = function(value) ns.db.infoBar.fields[key] = value; ns.UpdateInfoBar() end,
                }
            end
            page:AddCheckboxGrid(fields, 3, nil, "complete")
        end,
    },
    {
        key = "chat", label = L["Chat"], module = "Chat", new = "0.9.24", -- voice emotes
        build = function(page)
            page:AddTitle(L["Chat"], L["Text, sounds and extras of the chat window."])
            page:AddHeader(L["Chat window"])
            page:AddDropdown(L["Size"], StageItems, Getter("chatSize"), Setter("chatSize", ns.PlaceMainChat))
            page:AddDropdown(L["Font size"], StageItems, Getter("chatFontSize"), Setter("chatFontSize", ns.ApplyChatFont))
            page:AddDropdown(L["Background"], function()
                local items = {}
                local labels = { [0] = L["None"], [20] = L["Light"], [40] = L["Medium"], [60] = L["Dark"] }
                for _, value in ipairs(ns.CHAT_BACKGROUND_STEPS) do
                    items[#items + 1] = { value = value, label = labels[value] }
                end
                return items
            end, function() return ns.ChatBackgroundStep() end, Setter("chatBackground", ns.ApplyChatBackground))
            page:AddDropdown(L["Fade out after"], function()
                local items = {}
                for _, seconds in ipairs({ 20, 40, 60 }) do
                    items[#items + 1] = { value = seconds, label = L["%d sec."]:format(seconds) }
                end
                return items
            end, Getter("chatFadeTime"), Setter("chatFadeTime", ns.ApplyChatFadeTime))
            -- second chat window: one button that sets it up or removes it again
            local second
            local function SecondLabel()
                return ns.db.chatSecond and L["Remove second chat window"] or L["Set up second chat window"]
            end
            if page:Visible("comfort") then
                second = page:AddButton(SecondLabel(), function()
                    if InCombatLockdown() then return ns.Print(L["Not possible in combat."]) end
                    ns.db.chatSecond = not ns.db.chatSecond
                    ns.ApplySecondChat()
                    second.button.Text:SetText(SecondLabel())
                end)
                page:AddNote(L["Trade chat in its own window bottom right."])
            end
            page:AddHeader(L["Chat messages"])
            page:AddCheckbox(L["Short channel names ([G], [P], [1] …)"], Getter("chatShortChannels"), Setter("chatShortChannels"))
            page:AddCheckbox(L["Class icons before names"], On("chatClassIcons"), Setter("chatClassIcons"),
                Help(L["Guild, group, raid and whispers. Not in Trade or General."]))
            page:AddCheckbox(L["Level at names"], On("chatLevels"), Setter("chatLevels"),
                Help(L["For players whose level is known (group, guild, friends, target). Not at max level."]))
            page:AddCheckbox(L["Timestamps (12:04)"], Getter("chatTimestamps"), Setter("chatTimestamps", ns.ApplyChatTimestamps))
            page:AddCheckbox(L["Emojis as pictures"], On("chatEmoji"), Setter("chatEmoji"),
                Help(L[":D, :-D, <3, ^^ and real emojis become small pictures. Only players with mUI see them."], true))
            page:AddCheckbox(L["Reputation with a bar"], On("chatReputation"), Setter("chatReputation"),
                Help(L["Instead of Blizzard's line: gain, faction, a bar in the standing's color, progress and this session's total."], true))
            page:AddCheckbox(L["Speech bubbles in mUI look"], On("chatBubbles"), Setter("chatBubbles"),
                Help(L["Flat box instead of Blizzard's ornate bubble. In dungeons and raids Blizzard locks the bubbles for addons – only the font changes there."], true))
            page:AddCheckbox(L["Class colour"], On("chatBubbleClassColor"), Setter("chatBubbleClassColor"),
                Help(L["Speech bubbles of players get a thin line in their class colour."]))
            page:AddHeader(L["Chat helpers"])
            if ns.IS_FOREVER then
                page:AddCheckbox(L["Highlight group searches"], On("lfgHighlight"), Setter("lfgHighlight"),
                    Help(L["Someone looking for a group for a dungeon or raid that fits your level: the message gets a small marker with the dungeon's name."]))
            end
            page:AddCheckbox(L["Highlight roles"], On("chatRoleWords"), Setter("chatRoleWords"),
                Help(L["Tank, heal and DPS in messages get a role icon and colour."]))
            page:AddCheckbox(L["Spam brake"], On("chatSpamFilter"), Setter("chatSpamFilter"),
                Help(L["In Trade, General and group search the same message from the same player shows only once every 3 minutes."]))
            page:AddCheckbox(L["Sound when someone mentions you"], Getter("chatMentionSound"), Setter("chatMentionSound"),
                Help(L["Your name or nickname."]))
            page:AddTextField(L["Nickname in guild chat"], function() return ns.root.nickname end,
                function(text) ns.root.nickname = text ~= "" and text or nil end, 24)
            page:AddHeader(L["Chat controls"])
            page:AddCheckbox(L["Arrow keys in the input line"], On("chatArrowKeys"), Setter("chatArrowKeys", ns.ApplyChatArrowKeys),
                Help(L["Left/right moves the cursor, up/down brings back what you sent, even after a reload. Without this only with Alt."]))
            page:AddCheckbox(L["Faster scrolling"], On("chatScrollKeys"), Setter("chatScrollKeys"),
                Help(L["Ctrl + mouse wheel jumps to the top or bottom, Shift + mouse wheel scrolls a page."]))
            page:AddCheckbox(L["Tooltip on links"], On("chatHoverTips"), Setter("chatHoverTips"),
                Help(L["Hover an item, spell or quest in chat to see its tooltip."]))
            page:AddCheckbox(L["Clickable \"inv\""], On("chatInviteLinks"), Setter("chatInviteLinks"),
                Help(L["\"inv\" in someone's message becomes a link. Click invites them, or asks to join when they are looking for more players."]))
            if page:Visible("complete") then -- emote bar and RP mode
                page:AddHeader(L["Emote bar"])
                page:AddDropdown(L["Visibility"], VisibilityItems,
                    function() return ns.VisibilityMode(ns.db.emoteBar or "hidden") end,
                    function(value) ns.db.emoteBar = value; if ns.UpdateEmoteBar then ns.UpdateEmoteBar() end end,
                    Help(L["Buttons for emotes with animation, for roleplay. With a target, the emote is aimed at it."]))
                -- Pick a theme, below it only its emotes (all themes share the same spot)
                local groupRows, selectedGroup = {}, 1
                local function ShowGroup(index)
                    selectedGroup = index
                    for i, rows in ipairs(groupRows) do
                        for _, row in ipairs(rows) do row:SetShown(i == index) end
                    end
                end
                local categoryHelp = Help(L["12 emotes and 12 voice emotes. The megaphone on the bar switches."])
                categoryHelp.new = "0.9.24"
                page:AddDropdown(L["Category"], function()
                    local items = {}
                    for i, group in ipairs(ns.EMOTE_GROUPS or {}) do items[#items + 1] = { value = i, label = L[group.title] } end
                    return items
                end, function() return selectedGroup end, ShowGroup,
                    categoryHelp)
                local startY, maxY = page.y, page.y
                for i, group in ipairs(ns.EMOTE_GROUPS or {}) do
                    page.y = startY
                    local before = #page.items
                    local emotes = {}
                    for _, token in ipairs(group.list) do
                        emotes[#emotes + 1] = {
                            label = ns.EmoteLabel(token),
                            get = function() return ns.EmoteChosen(token, group.voice) end,
                            -- twelve picked: the rest is greyed out until one is removed
                            disabled = function()
                                return not ns.EmoteChosen(token, group.voice) and ns.EmoteChosenCount(group.voice) >= ns.EMOTE_MAX
                            end,
                            set = function(value)
                                ns.SetEmoteChosen(token, group.voice, value)
                                page:Refresh() -- other checkboxes grey out or come back
                            end,
                        }
                    end
                    page:AddCheckboxGrid(emotes, 3)
                    groupRows[i] = {}
                    for j = before + 1, #page.items do groupRows[i][#groupRows[i] + 1] = page.items[j] end
                    maxY = math.max(maxY, page.y)
                end
                page.y = maxY
                ShowGroup(1)
                page:AddHeader(L["RP mode"])
                page:AddNote(L["RP mode: hide everything except chat and emotes, also nameplates and names. Mask button at the end of the emote bar, /rp or your own key (Key Bindings > AddOns > MeredanUI). Combat ends it."])
                page:AddButton(L["Turn on RP mode"], function()
                    if ns.HideSettings then ns.HideSettings() end
                    ns.SetRPMode(true)
                end)
            end
            page:AddHeader(L["Setup"])
            page:AddButton(L["Set up chat the mUI way"], function() ns.SetupChat() end)
            page:AddNote(L["One chat window plus Combat Log, channels in mUI colours. You leave Trade and General chat; join again anytime."])
            page:AddButton(L["Reset chat"], function() ns.ResetChat() end)
        end,
    },
    {
        key = "chatwhispers", label = L["Whispers"], module = "Chat", beta = true,
        build = function(page)
            local function Apply() if ns.ApplyWhispers then ns.ApplyWhispers() end end
            page:AddTitle(L["Whispers"], L["One window at the chat for all whispers, in game and Battle.net."])
            page:AddCheckbox(L["Whisper manager"], Getter("whisperManager"), Setter("whisperManager", Apply),
                Help(L["A speech bubble at the chat opens it and flashes on new whispers. Conversations stay until you close them, with their history."]))
            page:AddDropdown(L["Conversations"], function()
                return { { value = "top", label = L["On top"] }, { value = "left", label = L["On the left"] } }
            end, function() return ns.db.whisperList or "top" end, Setter("whisperList", Apply))
            page:AddDropdown(L["Chat style"], function()
                return { { value = "chat", label = L["Chat"] }, { value = "messenger", label = L["Messenger"] } }
            end, function() return ns.db.whisperView or "chat" end, Setter("whisperView", Apply))
            page:AddDropdown(L["Font size"], StageItems, function() return ns.db.whisperFontSize or "medium" end,
                Setter("whisperFontSize", function() if ns.ApplyWhisperFont then ns.ApplyWhisperFont() end end))
            page:AddDropdown(L["Names"], function()
                return { { value = "full", label = L["Full name"] }, { value = "first", label = L["First name"] },
                    { value = "initial", label = L["First name and initial"] }, { value = "initials", label = L["Initials"] } }
            end, function() return ns.db.whisperNames or "full" end, Setter("whisperNames", Apply))
            page:AddCheckbox(L["Timestamps (12:04)"], On("whisperTimestamps"), Setter("whisperTimestamps", Apply))
            page:AddCheckbox(L["Only in the whisper window"], Getter("whisperHideInChat"), Setter("whisperHideInChat"),
                Help(L["Whispers no longer show in the normal chat."]))
        end,
    },
    {
        key = "alerts", label = L["Alerts"], module = "Toasts",
        build = function(page)
            page:AddTitle(L["Alerts"], L["Pop-ups and messages from the game."])
            page:AddCheckbox(L["mUI alerts instead of Blizzard's pop-ups"], On("toasts"), Setter("toasts"),
                Help(L["Loot (rare and better, quest items always), gold, currencies, achievements, quests and level-ups. Right of the damage meter. Same things are combined; during boss fights they wait until the fight is over."], true))
            page:Break() -- module switch on its own
            page:AddCheckbox(L["Show the group's loot"], On("toastsGroupLoot"), Setter("toastsGroupLoot"),
                Help(L["In a group: who won a roll (hover shows every roll) and what others looted, from the same quality as your own loot."]))
            page:AddDropdown(L["Roll results"], function()
                return { { value = 0, label = L["Stay until closed"] }, { value = 10, label = L["10 seconds"] },
                    { value = 30, label = L["30 seconds"] }, { value = 60, label = L["1 minute"] } }
            end, function() return ns.db.rollResultHold or 0 end, Setter("rollResultHold"),
                Help(L["Stays until you hover it once, then disappears after this time."]))
            page:AddCheckbox(L["Repair warning"], On("durabilityWarning"), Setter("durabilityWarning"),
                Help(L["Once, when an item drops below 20 % durability."]))
            if type(Screenshot) == "function" then -- Forever: addons can't take screenshots
                page:AddCheckbox(L["Screenshot on new achievements"], On("achievementScreenshot"), Setter("achievementScreenshot"))
            end
            page:AddCheckbox(L["Combat message"], On("combatAlert"), Setter("combatAlert"),
                Help(L["Short \"+ Combat\" / \"− Combat\" above the middle of the screen."]))
            if ns.IS_FOREVER then
                page:AddHeader(L["Reminders"])
                page:AddCheckbox(L["Class trainer reminder"], On("trainerReminder"), Setter("trainerReminder"),
                    Help(L["On level-up: one notification when new spells are waiting at your class trainer."]))
                page:AddCheckbox(L["Class trainer advice"], On("trainerAdvice"), Setter("trainerAdvice"),
                    Help(L["Marks recommended spell ranks and ranks you can skip while leveling: at the trainer, in the spellbook and on level-up."]))
                page:AddCheckbox(L["Buff reminder"], On("buffReminder"), Setter("buffReminder"),
                    Help(L["Your class buffs missing or with an old rank, weapon oil or stone run out. Not in combat or in cities."]))
                page:AddCheckbox(L["Profession reminder"], On("professionReminder"), Setter("professionReminder"),
                    Help(L["One notification when you can learn the next rank of a profession at the trainer – before the skill is capped."]))
                page:AddCheckbox(L["Weapon skill reminder"], On("weaponSkillReminder"), Setter("weaponSkillReminder"),
                    Help(L["One notification when you equip a weapon whose skill is far below your level, or one you haven't learned."]))
            end
            if ns.ModuleLoaded("Extras") then -- Core/Quiet.lua, Core/Comfort.lua
                page:AddHeader(L["Blizzard noise"])
                page:AddCheckbox(L["Hide combat error messages"], On("hideErrors"),
                    Setter("hideErrors", ns.ApplyErrorMessages),
                    Help(L["Red text like \"Not enough energy\", \"Out of range\", \"Not ready yet\" while pressing keys. All other messages (bags full, quest progress …) stay. The character's voice is Blizzard's setting: Audio > Error speech."]))
                page:AddCheckbox(L["Skip cinematics you have seen"], Getter("skipCinematics"), Setter("skipCinematics"))
                if ns.IS_RETAIL then -- WoW Forever has no talking head
                    page:AddCheckbox(L["Hide NPC speech pop-ups"], On("hideTalkingHead"), Setter("hideTalkingHead"),
                        Help(L["The talking head that appears during quests and in dungeons."]))
                end
            end
        end,
    },
    {
        key = "bags", label = L["Bags"], group = L["Windows"], module = "Bags", new = "0.9.25", -- favorites: own row, gold corners
        build = function(page)
            page:AddTitle(L["Bags"], L["One window for all bags, sorted into sections."])
            page:AddCheckbox(ModuleLabel(L["mUI bags"], "bags"), On("bags"), Setter("bags"), RELOAD)
            page:Break() -- module switch on its own, the rest may be greyed out
            local bagsFirst = #page.items + 1
            page:AddDropdown(L["Bag size"], function()
                return {
                    { value = "small", label = L["Small"] },
                    { value = "medium", label = L["Standard"] },
                    { value = "large", label = L["Large"] },
                }
            end, function() return ns.db.bagSize or "medium" end, Setter("bagSize", ns.ApplyBagSize))
            page:AddDropdown(L["Bag width"], function()
                return {
                    { value = "narrow", label = L["Standard"] }, -- the default
                    { value = "medium", label = L["Medium"] },
                    { value = "wide", label = L["Wide"] },
                }
            end, function() return ns.db.bagWidth or "narrow" end, Setter("bagWidth", function() if ns.RefreshBags then ns.RefreshBags() end end))
            local arrangeHelp = Help(L["The four arrows in the bag header let you drag the categories into your own order. Hidden, your order stays and a right-click on a category name still opens it."])
            arrangeHelp.new = "0.9.17"
            page:AddCheckbox(L["Arrange button"], On("bagArrange"), Setter("bagArrange", function() if ns.ApplyBagArrange then ns.ApplyBagArrange() end end), arrangeHelp)
            local function RefreshBags() if ns.RefreshBags then ns.RefreshBags() end end
            page:AddCheckbox(L["Favorites in their own row"], On("bagFavRow"), Setter("bagFavRow", RefreshBags),
                { help = L["Off: other categories can sit next to Favorites."], new = "0.9.25" })
            page:AddCheckbox(L["Gold corners on favorites"], On("bagFavCorners"), Setter("bagFavCorners", RefreshBags), { new = "0.9.25" })
            page:AddCheckbox(L["Sell junk and repair at merchants"], On("bagsAutoJunk"), Setter("bagsAutoJunk"))
            page:AddCheckbox(L["Mark bind on equip"], On("bagsBoE"), Setter("bagsBoE", function() if ns.RefreshBags then ns.RefreshBags() end end),
                Help(L["BoE in the corner of items that aren't bound to you yet."]))
            page:AddCheckbox(L["Delete junk"], On("bagsDeleteJunk"), Setter("bagsDeleteJunk", function() if ns.RefreshBags then ns.RefreshBags() end end),
                Help(L["A broom in the bag deletes grey items, one click each. Items marked \"Protect\" (Alt+right-click), favorites and tools stay, and are never sold as junk."]))
            -- off unless the player turns it on: repairs are paid from their own gold by default
            page:AddCheckbox(L["Repair from the guild bank"], function() return ns.db.repairGuild == true end, Setter("repairGuild"),
                Help(L["Only when your guild allows it. Off: repairs are paid from your own gold."]))
            page:AddCheckbox(L["Protect profession tools"], On("protectTools"), Setter("protectTools"),
                Help(L["Skinning knife, mining pick, blacksmith hammer, fishing poles and other tools can't be deleted by accident. Off: deleting asks with a big red warning instead."]))
            LockForOther(page, "bags", bagsFirst, #page.items)
            page:AddHeader(L["Sparkle"])
            page:AddCheckbox(L["Sparkle on herbs, ore and quest objects"], Getter("sparkle"),
                Setter("sparkle", function() if ns.UpdateSparkle then ns.UpdateSparkle() end end),
                Help(L["The nearest object you can use glitters: green herbs, orange ore, red for skinning, yellow quest objects. Dimmed while out of reach. Off in combat."]))
            page:AddCheckbox(L["Also other objects (benches, chests, mailboxes)"], Getter("sparkleOther"),
                Setter("sparkleOther", function() if ns.UpdateSparkle then ns.UpdateSparkle() end end))
            if ns.IS_FOREVER then
                page:AddHeader(L["Fishing"])
                page:AddCheckbox(L["Fishing bag"], On("fishingBag"), Setter("fishingBag"),
                    Help(L["Opens when you equip a fishing pole: catches of this fishing trip, lures for the pole, fishing logbook. /mui angeln opens it."]))
                page:AddCheckbox(L["Double-click to cast"],
                    function() return ns.db.fishingDoubleClick == true end, Setter("fishingDoubleClick"),
                    { help = L["Double right-click in the world casts Fishing while a pole is equipped (out of combat)."] })
            end
            if ns.IS_FOREVER and ns.ModuleLoaded("Extras") then -- Core/Comfort.lua
                page:AddHeader(L["Riding"])
                -- the game's own item name (client language); English until the item data is loaded
                local carrot = C_Item.GetItemNameByID and C_Item.GetItemNameByID(11122) or "Carrot on a Stick"
                local carrotHelp = Help(L["Puts it on when you mount and your trinket back when you get off. In combat only after the fight."])
                carrotHelp.tier = "comfort" -- the label carries the item name, so TIERS can't match it
                carrotHelp.new = "0.9.15"
                page:AddCheckbox(L["%s while mounted"]:format(carrot), Getter("carrotOnMount"), Setter("carrotOnMount"), carrotHelp)
            end
            -- Restock at vendors (Forever only: ammo and reagents only exist there)
            if ns.IS_FOREVER then
                page:AddHeader(L["Restock at merchants"])
                page:AddCheckbox(L["Restock ammunition and reagents"], function() return ns.db.autoBuy == true end,
                    Setter("autoBuy"),
                    Help(L["Tops up to the amount you set: with 320 arrows and 1000 wanted, 680 are bought. Only ammunition for your level, matching your ranged weapon (bow/crossbow: arrows, gun: bullets); new ammunition is put into the ammo slot."]))
                local function Off(value) return value == 0 and L["Off"] or BreakUpLargeNumbers(value) end
                local function Amount(key, default)
                    return function() return ns.AutoBuyAmount(key, default) end,
                        function(value) ns.db.autoBuyAmounts[key] = value end
                end
                local _, myClass = UnitClass("player")
                local any = false
                for _, reagent in ipairs(ns.CLASS_REAGENTS[myClass] or {}) do
                    if reagent.ammo then
                        local get, set = Amount("ammo", ns.AUTOBUY_AMMO_DEFAULT)
                        page:AddSlider(L["Ammunition"], 0, 4000, 200, get, set, Off, ns.AUTOBUY_AMMO_DEFAULT, { tier = "complete" })
                        any = true
                    elseif reagent.buy then
                        local get, set = Amount(reagent.item, reagent.buy)
                        local name = C_Item.GetItemNameByID(reagent.item) or ("Item " .. reagent.item)
                        page:AddSlider(name, 0, math.max(reagent.buy * 4, 20), 1, get, set, Off, reagent.buy, { tier = "complete" })
                        any = true
                    end
                end
                if not any and page:Visible("complete") then page:AddNote(L["Your class has nothing to restock."]) end
            end
        end,
    },
    -- mUI modules with their own settings: tabs under Modules (Benny 05.12.2026)
    {
        key = "upgrades", label = L["Upgrades"], module = "Upgrades",
        build = function(page)
            page:AddTitle(L["Upgrade rating"], L["Rates items against what you wear."])
            local ratingRows = {}
            page:AddDropdown(L["Show gain as"], UpgradeModeItems, ns.UpgradeMode,
                Setter("upgrades", function()
                    if ns.RefreshBags then ns.RefreshBags() end
                    if ns.BisWarmUp then ns.BisWarmUp() end
                    if page:IsVisible() then page:Refresh() end
                end),
                Help(ns.IS_FOREVER and L["Compares an item with what you wear. Forever weights come from WoWSims and the Forever Codex."]
                    or L["Compares an item with what you wear, like Pawn. Weights come from Bloodmallet."]))
            if ns.IS_FOREVER then
                -- simple: arrow and percent only (like before the BiS rank); advanced: the full block
                ratingRows[#ratingRows + 1] = page:AddDropdown(L["Rating in the tooltip"], function()
                    return { { value = "simple", label = L["Simple: arrow and percent"] },
                        { value = "advanced", label = L["Advanced: score, gain and rank"] } }
                end, function() return ns.db.upgradeDisplay == "simple" and "simple" or "advanced" end,
                    function(value)
                        ns.db.upgradeDisplay = value
                        if ns.BisWarmUp then ns.BisWarmUp() end
                        if page:IsVisible() then page:Refresh() end
                    end)
                -- either the text line ("43% of best · #43 Back") or the bar, not both
                local rankRow = page:AddDropdown(L["Rank in the BiS list"], function()
                    return { { value = "text", label = L["As text"] }, { value = "bar", label = L["Progress bar"] },
                        { value = "off", label = L["Off"] } }
                end, function()
                    local v = ns.db.bisRank
                    if v == false then return "off" end
                    return v == "bar" and "bar" or "text"
                end, function(value)
                    ns.db.bisRank = value ~= "off" and value or false
                    if ns.BisWarmUp then ns.BisWarmUp() end
                end,
                    Help(L["Shows where the item ranks among the items you can get at your level, and how close it is to the best one. Raid items are not counted."]))
                ratingRows[#ratingRows + 1] = rankRow
                ratingRows.rank = rankRow -- greys out in the simple display too (loop below)
                -- each setter resets the scores itself (ns.WeightsChanged); the hook below redraws the page
                ratingRows[#ratingRows + 1] = page:AddDropdown(L["Weights from"], SourceItems, ns.WantedWeightSource,
                    ns.SetWeightSource,
                    Help(L["Which weights rate the items: mUI's own, a Pawn scale or Forever Leveling BiS. If that addon is off, mUI uses its own profile."]))
                -- One profile row that follows the source: mUI profile (+ pencil to edit), Pawn scale, or
                -- nothing to pick for FLBiS (it keeps its own weights)
                local function Source() return ns.WantedWeightSource() end
                local profileRow = page:AddDropdown(L["Profile"], function()
                    if Source() == "pawn" then return PawnScaleItems() end
                    if Source() == "flbis" then return { { label = L["Set in Forever Leveling BiS"] } } end
                    return ProfileItems()
                end, function()
                    if Source() == "pawn" then return ns.PawnScaleName() end
                    if Source() == "flbis" then return L["Set in Forever Leveling BiS"] end
                    return ns.WeightProfiles.Selected()
                end, function(value)
                    if Source() == "pawn" then return ns.SetPawnScale(value) end
                    if Source() == "flbis" then return end
                    ns.WeightProfiles.Select(value)
                end)
                ratingRows[#ratingRows + 1] = profileRow
                profileRow.dropdown:SetPoint("RIGHT", -30, 0)
                local edit = ns.UI.IconButton(profileRow, "Edit", function()
                    if ns.ShowWeightsEditor then ns.ShowWeightsEditor() end -- Config/WeightsEditor.lua loads later
                end, 24)
                edit:SetPoint("RIGHT")
                ns.HookScript(edit, "OnEnter", "OnEnter Options.lua:1500", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(L["Edit weights"], 1, 1, 1)
                    GameTooltip:Show()
                end)
                ns.HookScript(edit, "OnLeave", "OnLeave Options.lua:1505", GameTooltip_Hide)
                ns.Hook("Hook Options.lua:1506", profileRow, "Refresh", function(self)
                    local flbis = Source() == "flbis"
                    self.dropdown:SetAlpha(flbis and 0.35 or 1)
                    edit:SetShown(Source() == "mui")
                end)
                -- Source, scale and profile also change in the weights window (both can be open) and
                -- through Pawn or FLBiS; the source row names the profile in use while it falls back
                ns.Hook("Hook Options.lua:1513", ns, "WeightsChanged", function()
                    if page:IsVisible() then page:Refresh() end
                end)
            end
            -- rating off: the rows below it don't apply, so they grey out
            for _, row in ipairs(ratingRows) do
                ns.Hook("Hook Options.lua:1519", row, "Refresh", function(self)
                    local off = ns.UpgradeMode() == "off" or (self == ratingRows.rank and ns.UpgradeSimple())
                    self:SetAlpha(off and 0.35 or 1)
                end)
            end
        end,
    },
    {
        key = "character", label = L["Character"], module = { "Character", "Upgrades" },
        build = function(page)
            page:AddTitle(L["Character"], L["Item levels, empty slots and enchants."])
            if ns.ModuleLoaded("Character") or ns.ModuleLoaded("Upgrades") then
                page:AddCheckbox(L["Item levels on the equipment slots"], On("characterItemLevels"), Setter("characterItemLevels"),
                    Help(L["Also when inspecting other players. Coloured by quality."]))
            end
            if ns.ModuleLoaded("Upgrades") then -- bag marks come from the Upgrades module
                page:AddCheckbox(L["Mark items for empty slots"], On("emptySlots"),
                    Setter("emptySlots", function() if ns.RefreshBags then ns.RefreshBags() end end),
                    Help(L["Green frame in your bags on items you can wear in a slot that is still empty."]))
            end
            if ns.IS_FOREVER and ns.ModuleLoaded("Character") then
                page:AddCheckbox(L["Count missing enchants"], On("characterEnchants"),
                    Setter("characterEnchants", function() if ns.Char then ns.Char.Refresh() end end),
                    Help(L["Character window: number of items without an enchant. Hover to see them."]))
            end
        end,
    },
    {
        key = "loot", label = L["Loot"], module = "Loot",
        build = function(page)
            page:AddTitle(L["Loot"], L["Loot window, roll windows and fast loot."])
            page:AddCheckbox(L["mUI loot window"], On("lootWindow"), Setter("lootWindow"),
                Help(L["Slim loot window at the mouse instead of Blizzard's. Upgrades show an arrow."], true))
            page:AddCheckbox(L["mUI roll windows"], On("lootRolls"), Setter("lootRolls"),
                Help(L["Slim need/greed rows instead of Blizzard's group loot frames. Test mode shows examples."], true))
            page:AddCheckbox(L["Fast loot"], On("fastLoot"), Setter("fastLoot"),
                Help(L["With auto loot on, everything is picked up instantly instead of waiting for the loot window."]))
        end,
    },
    {
        key = "lootrolls", label = L["Rolls"], module = "Loot", beta = true, new = "0.9.15",
        build = function(page)
            page:AddTitle(L["Rolls"], L["What mUI rolls on group loot for you, and when."])
            -- left column: when mUI rolls, and what it always leaves to you; right: upgrades, the rest
            page:AddHeader(L["Automatic rolls"]).muiColumn = 1
            page:AddCheckbox(L["Roll automatically"], On("autoRoll"), Setter("autoRoll"),
                Help(L["Rolls on group loot by the rules on this page. A countdown in the roll window lets you choose yourself."]))
            page:AddDropdown(L["Roll after"], function()
                return { { value = 0, label = L["Immediately"] }, { value = 3, label = L["%d seconds"]:format(3) },
                    { value = 5, label = L["%d seconds"]:format(5) } }
            end, Getter("autoRollDelay"), Setter("autoRollDelay"))
            page:AddChecksRow(L["Where"], {
                { label = L["Dungeons"], get = On("autoRollDungeons"), set = Setter("autoRollDungeons") },
                { label = L["Raids"], get = On("autoRollRaids"), set = Setter("autoRollRaids") },
                { label = L["Outdoors"], get = On("autoRollWorld"), set = Setter("autoRollWorld") },
            })
            page:AddCheckbox(L["Chat line for each automatic roll"], On("autoRollChat"), Setter("autoRollChat"))
            page:AddHeader(L["Upgrades"]).muiColumn = 2
            local upgradeHelp = Help(L["mUI's upgrade rating decides what is an upgrade for you."])
            upgradeHelp.tier = "comfort" -- the label carries the arrow, so TIERS can't match it
            page:AddDropdown(UI.IconMarkup("Upgrade", 12, ns.UPGRADE_COLOR or UI.ACCENT, 1) .. " " .. L["Upgrade for you"], function()
                return { { value = "need", label = NEED or "Need" }, { value = "greed", label = GREED or "Greed" },
                    { value = "manual", label = L["Leave to me"] } }
            end, Getter("autoRollUpgrade"), Setter("autoRollUpgrade"), upgradeHelp)
            page:AddSlider(L["Counts from"], 0, 20, 1, Getter("autoRollUpgradeMin"), Setter("autoRollUpgradeMin"),
                function(value) return ("+%d %%"):format(value) end, 0, Help(L["How much better an item must be to count as an upgrade. 0 % counts every gain."]))
            page:AddCheckbox(L["Empty gear slot counts as upgrade"], On("autoRollEmptySlot"), Setter("autoRollEmptySlot"))
            page:AddHeader(L["Always leave to me"]).muiColumn = 1
            page:AddCheckbox(L["On your wishlist"], On("autoRollWishlist"), Setter("autoRollWishlist"))
            page:AddCheckbox(L["Not collected yet"], On("autoRollCollect"), Setter("autoRollCollect"),
                Help(L["Mounts, pets and toys you don't have yet."]))
            page:AddCheckbox(L["Quest items"], On("autoRollQuest"), Setter("autoRollQuest"))
            page:AddHeader(L["Everything else"]).muiColumn = 2
            local function Actions()
                return { { value = "greed", label = GREED or "Greed" }, { value = "disenchant", label = ROLL_DISENCHANT or "Disenchant" },
                    { value = "pass", label = PASS or "Pass" }, { value = "manual", label = L["Leave to me"] } }
            end
            page:AddDropdown(L["Recipes you can learn"], function()
                return { { value = "need", label = NEED or "Need" }, { value = "greed", label = GREED or "Greed" },
                    { value = "manual", label = L["Leave to me"] } }
            end, Getter("autoRollRecipeAction"), Setter("autoRollRecipeAction"), { new = "0.9.15" })
            for _, quality in ipairs({ { Enum.ItemQuality.Uncommon, "autoRollUncommon" }, { Enum.ItemQuality.Rare, "autoRollRare" },
                { Enum.ItemQuality.Epic, "autoRollEpic" } }) do
                local color = ITEM_QUALITY_COLORS[quality[1]]
                local name = _G["ITEM_QUALITY" .. quality[1] .. "_DESC"] or tostring(quality[1])
                page:AddDropdown(color and (color.hex .. name .. "|r") or name, Actions, Getter(quality[2]), Setter(quality[2]),
                    { tier = "comfort" }) -- coloured labels: tier given here, not in TIERS
            end
            page:AddCheckbox(L["Disenchant instead of greed"], On("autoRollDisenchant"), Setter("autoRollDisenchant"),
                Help(L["Where an item can be disenchanted, mUI rolls disenchant instead of greed."]))
            page:AddCheckbox(L["Also bind on pickup"], On("autoRollBoP"), Setter("autoRollBoP"),
                Help(L["Also rolls on items that bind when picked up and confirms the game's question."]))
        end,
    },
    {
        key = "professions", label = L["Professions"], module = "Professions",
        build = function(page)
            page:AddTitle(L["Professions"], L["The mUI profession window."])
            page:AddCheckbox(ModuleLabel(L["mUI profession window"], "professionWindow"), On("professionWindow"), Setter("professionWindow"), RELOAD)
            page:Break()
            page:AddCheckbox(L["Status, sources and profit"], On("professionCraftInfo"),
                Setter("professionCraftInfo", function() if ns.RefreshProfessions then ns.RefreshProfessions() end end),
                Help(L["Which reagents you can craft, buy or get from an alt, where missing ones come from, and the profit per recipe from your auction scan."]))
            page:AddCheckbox(L["Crafting queue"], On("professionQueue"),
                Setter("professionQueue", function() if ns.RefreshProfessions then ns.RefreshProfessions() end end),
                Help(L["Queue recipes with their intermediates and work through them one click per step. Merchants offer the reagents the queue still needs."]))
        end,
    },
    {
        key = "dungeons", label = L["Dungeons & raids"], group = L["Combat"], module = { "Combat", "BossMods" }, new = "0.9.16", -- meter hide while solo
        build = function(page)
            local function Live(key) return Setter(key, ns.RefreshMythicPlusDemo) end
            page:AddTitle(L["Dungeons & raids"], not ns.ModuleLoaded("Combat") and L["Boss timers"]
                or ns.IS_FOREVER and L["Damage meter."] or L["Boss timers, damage meter and Mythic+."])
            if ns.ModuleLoaded("BossMods") and not ns.IS_FOREVER then -- Forever has no Blizzard boss timeline/warnings
                page:AddHeader(L["Boss timers"])
                page:AddCheckbox(ModuleLabel(L["mUI boss timers and warnings"], "bossMods"), On("bossMods"), Setter("bossMods"),
                    Help(L["Uses Blizzard's own boss data (encounter timeline and warnings), the same data boss mods get in Midnight. Bars left of the player frame, big abilities at the top centre. Pull timer: /pull 10. Which warnings you see is set in Blizzard's options (Gameplay > Combat > Boss warnings)."], true))
                page:AddCheckbox(L["Warning sound before an ability"], On("bossModsSound"), Setter("bossModsSound"))
            end
            -- each boss mod that is loaded gets its switch (both can be installed at once)
            local hasBigWigs = ns.ModuleLoaded("BossMods") and C_AddOns.IsAddOnLoaded("BigWigs")
            local hasDBM = ns.ModuleLoaded("BossMods") and C_AddOns.IsAddOnLoaded("DBM-Core")
            if ns.IS_FOREVER and (hasBigWigs or hasDBM) then page:AddHeader(L["Boss timers"]) end
            if hasBigWigs then
                page:AddCheckbox(L["BigWigs in the mUI look"], On("bigwigsStyle"), Setter("bigwigsStyle", function()
                    if ns.db.bigwigsStyle ~= false then ns.ApplyBigWigsProfile(true) end
                end), Help(L["Bar style \"MeredanUI\": flat bars above your player frame, big bars top centre, mUI font."]))
            end
            if hasDBM then
                page:AddCheckbox(L["DBM in the mUI look"], On("dbmStyle"), Setter("dbmStyle", function()
                    if ns.db.dbmStyle ~= false then ns.ApplyDBMProfile(true) end
                end), Help(L["Own DBM profile \"MeredanUI\": flat bars left of the player frame, big bars top centre, mUI font. Your old DBM profile stays."]))
            end
            if ns.ModuleLoaded("Combat") then -- damage meter (Combat module)
                page:AddHeader(L["Damage meter"])
                page:AddCheckbox(ModuleLabel(L["mUI damage meter"], "damageMeter"), On("damageMeter"), Setter("damageMeter", function()
                    if ns.SyncDamageMeterCVar then ns.SyncDamageMeterCVar() end
                end), Help(L["Own window top left with Blizzard's numbers. Also turns Blizzard's damage meter on or off (Options > Advanced)."], true))
                page:AddCheckbox(L["Hide out of combat"], On("damageMeterFade"), Setter("damageMeterFade", function()
                    if ns.ApplyDetailsStyle then ns.ApplyDetailsStyle() end -- Details follows the same switch
                end),
                    Help(L["Mouse over shows it."]))
                page:Break() -- only this one is greyed out while Details & co. run (fade applies to them too)
                local secondRow = #page.items + 1
                page:AddCheckbox(L["Second window"], On("damageMeterSecond"), Setter("damageMeterSecond", function()
                    if ns.RelayoutDamageMeter then ns.RelayoutDamageMeter() end
                end))
                page:AddCheckbox(L["Hide while solo"], Getter("damageMeterSolo"), Setter("damageMeterSolo", function()
                    if ns.UpdateDamageMeterShown then ns.UpdateDamageMeterShown() end
                end), { help = L["Shows up again as soon as you join a group."], new = "0.9.16" })
                LockForOther(page, "damageMeter", secondRow, secondRow + 1)
            end -- Combat module
            if not ns.IS_FOREVER then -- Forever has no Mythic+
                page:AddHeader(L["Mythic+"])
                page:AddCheckbox(L["Chest timers (+3 / +2)"], On("mplusChests"), Live("mplusChests"),
                    Help(L["Blizzard's Mythic+ block in the objective tracker, in the mUI look. Timer colour = the chest you still make."]))
                page:AddDropdown(L["Enemy forces"], ForcesItems, function() return ns.db.mplusForces or "detail" end, Live("mplusForces"))
                page:AddCheckbox(L["Boss kill times"], On("mplusSplits"), Live("mplusSplits"))
                page:AddCheckbox(L["Enemy forces in mob tooltips"], On("mplusMobTooltip"), Live("mplusMobTooltip"))
                page:AddCheckbox(L["Insert the keystone automatically"], On("mplusAutoKeystone"), Setter("mplusAutoKeystone"))
                page:AddCheckbox(L["Pick the only gossip option automatically"], On("mplusAutoGossip"), Setter("mplusAutoGossip"),
                    Help(L["In Mythic+ only, when an NPC offers a single dialogue option."]))
                page:AddCheckbox(L["Group keystones next to the Mythic+ window"], On("mplusGroupKeys"),
                    Setter("mplusGroupKeys", function() if ns.UpdateGroupKeystones then ns.UpdateGroupKeystones() end end))
            end
        end,
    },
    -- Bottom, subdued grey: Modules = own components, Skins = Blizzard frames in mUI style,
    -- Changelog. Profiles below.
    {
        -- opens the "New in mUI" window (Config/WhatsNew.lua) instead of a page; Blizzard's NEW badge
        -- until clicked once after an update with new entries
        key = "whatsnew", label = L["What's new"], extra = true, build = function() end,
        action = function() if ns.ShowWhatsNew then ns.ShowWhatsNew(nil, true) end end,
        badge = function() return ns.WhatsNewUnopened and ns.WhatsNewUnopened() end,
    },
    {
        -- module mUI Dev: error log, stutters, report (built in MeredanUI_Dev/Dev/Page.lua)
        key = "dev", label = L["Developer tools"], module = "Dev", extra = true,
        build = function(page) if ns.BuildDevPage then ns.BuildDevPage(page) end end,
    },
    {
        key = "modules", label = L["Modules"], extra = true,
        build = function(page)
            -- like the design: counters on top, left mUI's modules and its integrations, right the plugins
            page:AddTitle(L["Modules"], L["mUI's own building blocks. Turned off, Blizzard or another addon takes over. Takes effect after a reload."])
            local own, integrations = {}, {}
            local ownOn = 0
            for _, m in ipairs(ns.MODULE_AREAS) do
                local area, needs = m[1], m[3]
                if ns.ModuleAddon(area) and (not needs or C_AddOns.DoesAddOnExist(needs)) then
                    local label = L[m[2]]
                    -- switched on but not running (failed to load, or switched on since the last reload)
                    if ns.ModuleEnabled(area) and not ns.ModuleLoaded(area) then
                        label = label .. "  |cffd9b25b" .. L["(not active)"] .. "|r"
                    end
                    local entry = { label = label, get = function() return ns.ModuleEnabled(area) end,
                        set = function(value) ns.SetModuleEnabled(area, value) end, opts = RELOAD }
                    if needs then integrations[#integrations + 1] = entry else
                        own[#own + 1] = entry
                        if ns.ModuleEnabled(area) then ownOn = ownOn + 1 end
                    end
                end
            end
            local plugins = ns.PluginList()
            local counts = {}
            for _, plugin in ipairs(plugins) do counts[plugin.kind] = (counts[plugin.kind] or 0) + 1 end
            -- five counters in one row
            local TILE_H = 62
            local tiles = page:Row(TILE_H)
            tiles.muiWide = true
            local TILES = {
                { #own, L["Modules of mUI · %d on"]:format(ownOn) },
                { counts.module or 0, L["Plugin modules"] }, { counts.integration or 0, L["Plugin integrations"] },
                { counts.skin or 0, L["Plugin skins"] }, { counts.theme or 0, L["Plugin themes"] },
            }
            local boxes = {}
            for i, tile in ipairs(TILES) do
                -- flat dark card with a thin edge (like the table on the right), number and label with even padding
                local box = CreateFrame("Frame", nil, tiles)
                local bg = box:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0, 0, 0, 0.28)
                for _, edge in ipairs(ns.AddBorder(box, true)) do edge:SetVertexColor(1, 1, 1, 0.08) end
                local number = UI.Text(box, 22, "LEFT", (tile[1] or 0) > 0 and UI.TEXT or UI.MUTED)
                number:SetPoint("TOPLEFT", 14, -11)
                number:SetText(tile[1])
                local text = UI.Text(box, 11, "LEFT", UI.MUTED)
                text:SetPoint("BOTTOMLEFT", 14, 11)
                text:SetPoint("RIGHT", -10, 0)
                text:SetWordWrap(false)
                text:SetText(tile[2])
                boxes[i] = box
            end
            local function LayoutTiles(_, width)
                local gap = 10
                local w = (width - gap * (#boxes - 1)) / #boxes
                for i, box in ipairs(boxes) do
                    box:ClearAllPoints()
                    box:SetPoint("TOPLEFT", tiles, "TOPLEFT", (i - 1) * (w + gap), 0)
                    box:SetSize(w, TILE_H)
                end
            end
            ns.SetScript(tiles, "OnSizeChanged", "OnSizeChanged Options.lua:1763", LayoutTiles)
            if tiles:GetWidth() > 0 then LayoutTiles(tiles, tiles:GetWidth()) end
            -- left column: mUI's modules, below them the integrations
            local ownHeader = page:AddHeader(L["From mUI"])
            ownHeader.muiColumn = 1
            page:AddCheckboxGrid(own, 3, true)
            if #integrations > 0 then
                local intHeader = page:AddHeader(L["Integrations of mUI"])
                intHeader.muiColumn = 1
                page:AddNote(L["Only active with that addon."])
                page:AddCheckboxGrid(integrations, 3, true)
            end
            -- right column: installed plugins (name, kind, author, version)
            local KIND_LABEL = { module = L["Plugin module"], integration = L["Plugin integration"],
                skin = L["Plugin skin"], theme = L["Plugin theme"] }
            local plugHeader = page:AddHeader(L["Plugins"])
            plugHeader.muiColumn = 2
            if #plugins == 0 then
                page:AddNote(L["No plugins installed."])
            else
                local COLUMNS = { 0, 0.4, 0.65, 0.86 } -- name, kind, author, version (fractions of the row)
                local function TableRow(texts, color, header)
                    local row = page:Row(24)
                    local bg = row:CreateTexture(nil, "BACKGROUND")
                    bg:SetAllPoints()
                    bg:SetColorTexture(1, 1, 1, header and 0.04 or 0)
                    local line = row:CreateTexture(nil, "ARTWORK")
                    line:SetPoint("BOTTOMLEFT")
                    line:SetPoint("BOTTOMRIGHT")
                    line:SetHeight(1)
                    line:SetColorTexture(1, 1, 1, 0.08)
                    local cells = {}
                    for i, text in ipairs(texts) do
                        local cell = UI.Text(row, header and 11 or 12, "LEFT", color)
                        cell:SetText(text)
                        cell:SetWordWrap(false)
                        cells[i] = cell
                    end
                    ns.HookScript(row, "OnSizeChanged", "OnSizeChanged Options.lua:1801", function(_, width)
                        for i, cell in ipairs(cells) do
                            cell:ClearAllPoints()
                            cell:SetPoint("LEFT", row, "LEFT", 8 + (width - 16) * COLUMNS[i], 0)
                            cell:SetWidth((width - 16) * ((COLUMNS[i + 1] or 1) - COLUMNS[i]) - 6)
                        end
                    end)
                    if row:GetWidth() and row:GetWidth() > 0 then row:GetScript("OnSizeChanged")(row, row:GetWidth(), row:GetHeight()) end
                    return row
                end
                TableRow({ L["Name"], L["Kind"], L["Author"], L["Version"] }, UI.MUTED, true)
                for _, plugin in ipairs(plugins) do
                    page:Indexed(plugin.title, TableRow({ plugin.title, KIND_LABEL[plugin.kind], plugin.author or "–",
                        plugin.version or "–" }))
                end
            end
            -- mUI's own windows (Forever): each replaces Blizzard's window with its own
            if ns.IS_FOREVER then
                for _, group in ipairs(WINDOW_GROUPS) do
                    page:AddHeader(L["Windows"] .. " · " .. group[1]).muiWide = true -- below both columns
                    page:AddCheckboxGrid(WindowEntries(group[2], Setter, Help), 3)
                end
            end
            -- Another addon for the same job (Core/OtherAddons.lua): pick mUI or the addon
            local found = ns.OtherAddonsFound()
            if #found > 0 then
                page:AddHeader(L["Other addons"]).muiWide = true
                for _, entry in ipairs(found) do
                    local areaID, title = entry.area.id, ns.OtherAddonTitle(entry.addon)
                    local picked = "addon" -- the addon is running; "mUI" disables it for this character
                    page:AddDropdown(entry.area.label, function()
                        return { { value = "addon", label = title }, { value = "mui", label = "mUI" } }
                    end, function() return picked end, function(value)
                        picked = value
                        if value == "mui" then ns.ChooseOtherAddon(areaID, "mui") else
                            -- the player GUID, like Core/OtherAddons.lua: a name doesn't match a Forever character
                            C_AddOns.EnableAddOn(entry.addon, UnitGUID("player"))
                        end
                    end, RELOAD)
                end
            end
            -- Single features another addon does too (Core/SharedFeatures.lua): one window, a pick per feature
            if ns.SharedFeaturesFound and #ns.SharedFeaturesFound() > 0 then
                page:AddHeader(L["Shared features"]).muiWide = true
                page:AddNote(L["Some of your addons do single jobs mUI does too. Pick who does each one: only that feature switches off, the addon itself stays on."])
                page:AddButton(L["Review shared features"], function() ns.ShowSharedFeatures() end)
            end
        end,
    },
    {
        key = "skins", label = L["Skins"], extra = true,
        build = function(page)
            -- like the design: one sentence, "All skins" next to it; Blizzard windows, other addons and
            -- plugin skins as grids of checkboxes (a skin only switches a look)
            local title = page:AddTitle(L["Skins"], L["A skin only changes the look, so there are only checkboxes here. Turned off, the game shows the original again."])
            if not ns.IS_FOREVER then
                page:AddNote(L["Only in WoW Forever for now."])
                return
            end
            local function AllKeys()
                local keys = {}
                for _, group in ipairs(SKIN_GROUPS) do
                    for _, key in ipairs(group[2]) do keys[#keys + 1] = key end
                end
                return keys
            end
            local yBefore = page.y
            local all = page:AddCheckbox(L["All skins"], function()
                for _, key in ipairs(AllKeys()) do
                    if ns.db[key] == false then return false end
                end
                return true
            end, function(value)
                for _, key in ipairs(AllKeys()) do ns.db[key] = value end
                page:Refresh()
            end, RELOAD)
            -- "All skins" sits at the right of the title instead of a row of its own
            all:ClearAllPoints()
            all:SetPoint("TOPRIGHT", title, "TOPRIGHT", 0, 0)
            all:SetWidth(150)
            page.y = yBefore
            page:AddHeader(L["Blizzard windows"])
            local blizzard = {}
            for _, key in ipairs(AllKeys()) do
                if key ~= "questieSkin" then blizzard[#blizzard + 1] = key end
            end
            page:AddCheckboxGrid(WindowEntries(blizzard, Setter, Help), 3)
            -- Other addons in mUI: each integration is its own module (loads only with that addon), its
            -- switch lives here so it stays reachable when the matching mUI module is off
            local others = {}
            local function Other(label, key, after, help, reload)
                others[#others + 1] = { label = label, get = On(key), set = Setter(key, after), opts = Help(help, reload) }
            end
            if ns.ModuleLoaded("Plater") then
                Other(L["Plater"], "platerStyle", function()
                    if ns.db.platerStyle ~= false and ns.ApplyPlaterProfile then ns.ApplyPlaterProfile(true) end
                end, L["mUI font and flat bars, set once in Plater's profile. Everything else stays Plater's."])
            end
            if ns.ModuleLoaded("Bagnon") then
                Other(L["Bagnon"], "bagnonStyle", ns.ApplyBagnonStyle, L["Flat mUI frame and font, fixed spot bottom right, tooltips above it."])
            end
            if ns.ModuleLoaded("Details") then
                Other(L["Details!"], "detailsStyle", ns.ApplyDetailsStyle, L["Flat mUI window, font and bars. Details' own settings stay usable."])
            end
            if ns.ModuleLoaded("Immersion") then
                Other(L["Immersion"], "immersionStyle", nil, L["Talk box, answers and rewards in the mUI look."], true)
            end
            if ns.ModuleLoaded("RestedXP") then
                Other(L["RestedXP"], "rxpSkin", nil, L["RestedXP's small windows (active targets, items) in the mUI look."], true)
            end
            if C_AddOns.IsAddOnLoaded("Questie") then
                for _, entry in ipairs(WindowEntries({ "questieSkin" }, Setter, Help)) do
                    entry.label = L["Questie settings"]
                    others[#others + 1] = entry
                end
            end
            if #others > 0 then
                page:AddHeader(L["Other addons"])
                page:AddCheckboxGrid(others, 3)
            end
            -- skins from plugins (Core/Plugins.lua): on/off only, author in grey
            local skinEntries = {}
            for _, plugin in ipairs(ns.PluginList()) do
                if plugin.kind == "skin" then
                    local label = plugin.title .. (plugin.author and ("  |cff8a918e" .. L["by %s"]:format(plugin.author) .. "|r") or "")
                    skinEntries[#skinEntries + 1] = { label = label,
                        get = function() return ns.PluginSkinEnabled(plugin.name) end,
                        set = function(value) ns.SetPluginSkinEnabled(plugin.name, value) end, opts = RELOAD }
                end
            end
            if #skinEntries > 0 then
                page:AddHeader(L["Plugin skins"])
                page:AddCheckboxGrid(skinEntries, 3)
            end
        end,
    },
    {
        key = "changelog", label = L["Changelog"], extra = true,
        build = function(page)
            page:AddTitle(L["Changelog"], L["What changed in the latest versions. Same text as on CurseForge."])
            for _, release in ipairs(ns.CHANGELOG or {}) do
                local current = release.version == ns.VERSION or ns.VERSION:find("^" .. release.version:gsub("%p", "%%%0") .. "%+")
                page:AddHeader(release.version .. (release.hotfix and ("  · " .. L["Hotfix"]) or "")
                    .. (current and ("   |cff8ecbb4" .. L["installed"] .. "|r") or ""))
                for _, item in ipairs(release.items) do page:AddNote("•  " .. item) end
            end
        end,
    },
    {
        -- short form of CREDITS.txt; keep both in sync
        key = "credits", label = L["Credits"], extra = true,
        build = function(page)
            page:AddTitle(L["Credits"], L["The people and projects behind mUI."])

            -- Thanks: one inset card per person, name in the display font
            page:AddHeader(L["Thanks"])
            for _, person in ipairs({ "TheKolonel", "The Chain Warden" }) do
                local card = page:Row(36)
                UI.Inset(card)
                local name = card:CreateFontString(nil, "OVERLAY")
                name:SetFont(ns.DISPLAY_FONT, 16, "")
                name:SetTextColor(unpack(UI.TAG))
                name:SetPoint("LEFT", 30, 0)
                local gem = UI.Diamond(card, 5)
                gem:SetPoint("RIGHT", name, "LEFT", -6, 0) -- centred on the name
                name:SetText(person)
            end

            -- Built with: category on the left, one project per line (name bright, license dim)
            page:AddHeader(L["Built with"])
            local LABEL_W, LINE_H = 110, 17
            for _, group in ipairs({
                { L["Libraries"], { { "oUF", "MIT" }, { "LibActionButton-1.0", "BSD" }, { "LibSharedMedia-3.0", "LGPL 2.1" },
                    { "CallbackHandler-1.0", "BSD" }, { "LibStub", "Public Domain" }, { "WagoAnalyticsShim", "MIT" } } },
                { L["Fonts"], { { "Blue Highway by Raymond Larabie", "CC0" }, { "Cinzel by Natanael Gama", "OFL 1.1" }, { "Cormorant by Christian Thalmann", "OFL 1.1" } } },
                { L["Icons"], { { "Material Design Icons", "Apache 2.0" }, { "Material Symbols", "Apache 2.0" }, { "Twemoji", "CC-BY 4.0" } } },
                { L["Data"], { { "InFlight Taxi Timer", "MIT" }, { "WhatsTraining", "MIT" }, { "WoWSims", "MIT" },
                    { "QuestieDB" }, { "HandyNotes_DungeonLocations" }, { "Forever Codex" }, { "Bloodmallet" }, { "wago.tools" } } },
            }) do
                local items = group[2]
                local row = page:Row(#items * LINE_H + 6)
                local label = UI.Text(row, 12, "LEFT")
                label:SetPoint("TOPLEFT", 0, -1)
                label:SetText(group[1])
                for i, item in ipairs(items) do
                    local line = UI.Text(row, 11, "LEFT")
                    line:SetPoint("TOPLEFT", LABEL_W, -(i - 1) * LINE_H - 1)
                    line:SetText(item[2] and (item[1] .. "   |cff8a918e" .. item[2] .. "|r") or item[1])
                end
            end
        end,
    },
    {
        key = "profiles", label = L["Profiles"], bottom = true, -- bottom of the navigation
        build = function(page)
            local Profiles = ns.Profiles
            local function ProfileItems(extra)
                local items = extra and { extra } or {}
                for _, name in ipairs(Profiles.List()) do items[#items + 1] = { value = name, label = name } end
                return items
            end

            page:AddTitle(L["Profiles"], L["A profile holds all your settings. Each character uses one and keeps its own layout. Switching reloads the UI."])
            page:AddButton(L["Run the setup again"], function() ns.OpenSetup() end)
            -- Layout = where everything sits (Core/Layouts.lua), part of the profile; switches without reload
            page:AddDropdown(L["Screen layout"], function()
                local items = {}
                for _, layout in ipairs(ns.LAYOUTS) do items[#items + 1] = { value = layout.id, label = layout.name } end
                return items
            end, function() return ns.CurrentLayout().id end, function(id) ns.SetLayout(id) end, RELOAD)
            page:AddDropdown(L["Profile of this character"], ProfileItems, function() return ns.char.profile end,
                function(name) Profiles.Switch(name) end)
            page:AddCheckbox(L["Default for new characters"],
                function() return ns.root.newCharProfile == ns.profileName end,
                function(value) ns.root.newCharProfile = value and ns.profileName or nil end)
            page:AddInput(L["New profile (copy of the current one)"], L["Create"], function(text)
                local name = Profiles.Create(text)
                if name then
                    ns.Print(L["Profile \"%s\" created."], name)
                    return true
                end
                ns.Print(L["Please enter a name that is not taken yet."])
            end)
            page:AddInput(L["Rename current profile"], L["Rename"], function(text)
                if Profiles.IsBuiltin(ns.profileName) then
                    ns.Print(L["\"Standard\" can't be renamed. Create a copy instead."])
                    return
                end
                local name = Profiles.Rename(ns.profileName, text)
                if name then
                    ns.Print(L["Profile renamed to \"%s\"."], name)
                    page:Refresh()
                    return true
                end
                ns.Print(L["Please enter a name that is not taken yet."])
            end)

            local toDelete
            page:AddDropdown(L["Delete profile"], function()
                local items = {}
                for _, name in ipairs(Profiles.List()) do
                    if name ~= ns.profileName and not Profiles.IsBuiltin(name) then
                        items[#items + 1] = { value = name, label = name }
                    end
                end
                return items
            end, function() return toDelete or "" end, function(name) toDelete = name end)
            page:AddButton(L["Delete"], function()
                if not toDelete then return end
                local name = toDelete
                -- ask first, in the red bar at the bottom of the window (Benny)
                UI.Confirm(L["Really delete the profile \"%s\"? This can't be undone."]:format(name), L["Delete"], function()
                    if Profiles.Delete(name) then
                        ns.Print(L["Profile \"%s\" deleted."], name)
                        toDelete = nil
                        page:Refresh()
                    end
                end)
            end)

            -- Automatic per specialization (default off)
            local specs = Profiles.Specs()
            if #specs > 0 then
                page:AddHeader(L["Specialization"])
                page:AddCheckbox(L["Switch profile with the specialization"],
                    function() return ns.char.specAuto end,
                    function(value) ns.char.specAuto = value end)
                for _, spec in ipairs(specs) do
                    page:AddDropdown(spec.name,
                        function() return ProfileItems({ value = "", label = L["(no change)"] }) end,
                        function() return ns.char.specProfiles[spec.index] or "" end,
                        function(name) ns.char.specProfiles[spec.index] = name ~= "" and name or nil end)
                end
            end
        end,
    },
}

-- Quest tracker (Forever: own tracker, Quests/Tracker.lua), after "Minimap & info bar"
if ns.IS_FOREVER then
    local function TrackerSetter(key) return Setter(key, function() if ns.RefreshTracker then ns.RefreshTracker() end end) end
    local function SortItems()
        local items = {
            { value = "level", label = L["By level"] },
            { value = "standard", label = L["Current zone first"] },
            { value = "progress", label = L["By progress"] },
        }
        if ns.Questie and ns.Questie.IsLoaded() then items[#items + 1] = { value = "distance", label = L["By distance"] } end
        return items
    end
    local index = #PAGES + 1
    for i, entry in ipairs(PAGES) do if entry.key == "minimap" then index = i + 1 end end
    table.insert(PAGES, index, {
        key = "quests", label = L["Quests"], module = "Quests", new = "0.9.25", -- Questie icons on the continent map
        build = function(page)
            page:AddTitle(L["Quests"], L["The quest tracker at the screen edge."])
            page:AddHeader(L["Quest tracker"])
            page:AddDropdown(L["Position"], function() return {
                { value = "right", label = L["On the right"] },
                { value = "left", label = L["On the left"] },
            } end, function() return ns.db.trackerSide or "right" end,
                Setter("trackerSide", function() if ns.PlaceQuestTracker then ns.PlaceQuestTracker() end end),
                { help = L["On the left: below the damage meter, quest items to the right of it."], new = "0.9.16" })
            page:AddDropdown(L["Sort"], SortItems, function() return ns.db.trackerSort or "level" end, TrackerSetter("trackerSort"),
                Help(L["The focus quest always stays on top."]))
            page:AddCheckbox(L["Track new quests automatically"], function() return GetCVarBool("autoQuestWatch") end,
                function(value) SetCVar("autoQuestWatch", value and "1" or "0") end)
            page:AddCheckbox(L["Group by zone"], function() return ns.db.trackerGroupZone == true end, TrackerSetter("trackerGroupZone"))
            page:AddCheckbox(L["Show quest level"], On("trackerShowLevel"), TrackerSetter("trackerShowLevel"))
            page:AddCheckbox(L["Hide finished objectives"], function() return ns.db.trackerHideDoneGoals == true end,
                TrackerSetter("trackerHideDoneGoals"))
            page:AddCheckbox(L["Collapse finished quests"], function() return ns.db.trackerCollapseDone == true end,
                TrackerSetter("trackerCollapseDone"))
            page:AddCheckbox(L["Collapse in combat"], function() return ns.db.trackerCombatCollapse == true end,
                TrackerSetter("trackerCombatCollapse"))
            page:AddHeader(L["Helpers"])
            page:AddCheckbox(L["Accept quests automatically"], Getter("questAutoAccept"), Setter("questAutoAccept"),
                Help(L["Grey quests are skipped. Hold Shift to talk normally."]))
            page:AddCheckbox(L["Hand in quests automatically"], Getter("questAutoTurnIn"), Setter("questAutoTurnIn"),
                Help(L["Not when you have to pick a reward or the quest costs gold or materials."]))
            page:AddCheckbox(L["Mark the most valuable reward"], On("questBestReward"), Setter("questBestReward"),
                Help(L["Gold coin on the reward that sells for the most."]))
            if ns.IS_FOREVER then
                page:AddCheckbox(L["Remind me of class quests"], Getter("classQuestReminder"), Setter("classQuestReminder"),
                    Help(L["When a class quest for a new ability becomes available, e.g. Bear Form or the Voidwalker. Click the message to put a pin on the map."]))
            end
            -- RestedXP Guides (module MeredanUI_RestedXP): its steps as a tracker tab
            if ns.ModuleLoaded("RestedXP") then
                page:AddHeader("RestedXP")
                page:AddCheckbox(L["Guide tab in the tracker"], On("rxpTracker"), Setter("rxpTracker", function()
                    if ns.ApplyRestedXP then ns.ApplyRestedXP() end
                end), Help(L["The current guide steps in mUI's look as a second tab of the tracker. RestedXP's own window stays out of sight."]))
                page:AddDropdown(L["Arrow"], function() return {
                    { value = "tracker", label = L["In the tracker"] },
                    { value = "center", label = L["Screen centre"] },
                } end, function() return ns.db.rxpArrow or "tracker" end,
                    Setter("rxpArrow", function() if ns.ApplyRestedXP then ns.ApplyRestedXP() end end), { new = "0.9.23" })
            end
            if ns.Questie and ns.Questie.IsLoaded() then
                page:AddHeader("Questie")
                page:AddCheckbox(L["Next objective with distance"], On("trackerQuestieDistance"), TrackerSetter("trackerQuestieDistance"))
                page:AddCheckbox(L["Direction arrow"], On("trackerQuestieArrow"), TrackerSetter("trackerQuestieArrow"))
                page:AddCheckbox(L["Turn-in NPC"], On("trackerQuestieTurnIn"), TrackerSetter("trackerQuestieTurnIn"))
                page:AddCheckbox(L["Quest items from Questie"], On("trackerQuestieItems"), TrackerSetter("trackerQuestieItems"))
                if ns.ModuleOn("mapWindow") then
                    page:AddCheckbox(L["Icons on the continent map"], ns.Questie.ContinentIcons, ns.Questie.SetContinentIcons,
                        { help = L["Many icons can slow down the map."], new = "0.9.25" })
                end
            end
        end,
    })
end

-- Window -------------------------------------------------------------------------------
-- Start page with one tile per area; an area shows its pages as tabs (the pages above stay the
-- building blocks). Profile and layout at the top right, the reload bar at the bottom.
--
--   +- MeredanUI v0.9            Profile [..v] Layout [..v] [Show all] [x] -+
--   |  [Appearance] [Frames] [Action bars] [Minimap]                          |   start page
--   |  [Quests]     [Chat]   [Windows]     [Combat]                           |
--   |  EXTENSIONS  [Skins] [Modules] [Plugins]                                |
--   |  What's new · Changelog · Credits · Profiles                            |
--   +- mUI  <- Start / Frames                                    [Preview] [x]+
--   |  [Unit frames] [Group & raid] [Nameplates] [Buffs & debuffs]            |   area page
--   |  ... the page's rows ...                                                |
--   +--------------------------------------- 1 change needs a reload [Reload]-+

-- Areas: tiles on the start page, their pages as tabs (keys of PAGES). Areas whose pages are all
-- left out (module off) don't show.
local AREAS = {
    { id = "look", label = L["Appearance"], text = L["Size, font, theme, frame"], tabs = { "appearance" } },
    { id = "frames", label = L["Unit frames"], text = L["Player, target, group, boss"],
        tabs = { "unitframes", "groupframes" } },
    -- own areas: nameplates and buffs/debuffs are not part of the unit frames (Benny)
    { id = "nameplates", label = L["Nameplates"], text = L["Names and plates above characters"], tabs = { "nameplates" } },
    { id = "auras", label = L["Buffs & debuffs"], text = L["Size and time of your buffs and debuffs"], tabs = { "auras" } },
    { id = "bars", label = L["Action bars"], text = L["Bars, micro menu, key bindings"],
        tabs = { "actionbars", "actionbars_main", "actionbars_extra", "microbar", "keybinds" },
        tabLabels = { actionbars = L["General"] } },
    { id = "minimap", label = L["Minimap & info bar"], text = L["Minimap, info bar, XP bar"], tabs = { "minimap" } },
    { id = "quests", label = L["Quests"], text = L["Quest tracker and helpers"], tabs = { "quests" } },
    { id = "chat", label = L["Chat & alerts"], text = L["Chat and notifications"], tabs = { "chat", "chatwhispers", "alerts" } },
    { id = "tooltip", label = L["Tooltip"], text = L["Position, item details, comparing"], tabs = { "tooltip" } },
    { id = "bags", label = L["Bags"], text = L["Bags, merchants"], tabs = { "bags" } },
    -- loot window, roll windows and automatic rolls (#168): a tile of its own next to Bags (Benny)
    { id = "loot", label = L["Loot"], text = L["Loot window, rolls, fast loot"], tabs = { "loot", "lootrolls" },
        tabLabels = { loot = L["General"] } },
}
local EXTENSIONS = {
    { id = "skins", label = L["Skins"], text = L["Blizzard windows and addons in the mUI look"], tabs = { "skins" } },
    -- mUI modules with their own settings get a tab here (Benny: not a base area on the start page)
    { id = "modules", label = L["Modules"], text = L["mUI's modules and their settings"], tabs = { "modules", "upgrades", "character", "dungeons", "professions" },
        tabLabels = { modules = L["Overview"], dungeons = L["Combat"] } },
    { id = "plugins", label = L["Plugins"], text = L["Pages of other addons for mUI"], tabs = {} }, -- filled below
    -- only while the module mUI Dev is on: gold, with the number of new errors
    { id = "dev", label = L["Developer tools"], text = L["Error log, stutters, report"], tabs = { "dev" }, dev = true,
        badge = function()
            local n = ns.Dev and ns.Dev.NewCount and ns.Dev.NewCount() or 0
            return n > 0 and (n == 1 and L["1 error"] or L["%d errors"]:format(n)) or nil
        end },
}
local FOOTER = { "whatsnew", "changelog", "credits", "profiles" }

local START_COLUMNS, TILE_HEIGHT, TILE_GAP, PAD = 4, 58, 10, 24
local DEV_GOLD = { 0.94, 0.78, 0.45 } -- module mUI Dev: tile and "DEV ON" in the header

-- Rarely used rows per page: hidden in the "Simple" view (first cut, Benny decides). English labels.
-- Which view shows a row (Benny 06.12.2026, draft "mUI Stufen"): page key -> comfort / complete -> labels.
-- Everything not listed shows already in Essentials. Grids and custom blocks pass their tier directly.
local TIERS = {
    lootrolls = { comfort = { "Roll automatically", "Roll after", "Where", "Dungeons", "Raids", "Outdoors",
        "Chat line for each automatic roll", "Upgrade for you", "Counts from", "Empty gear slot counts as upgrade",
        "On your wishlist", "Not collected yet", "Recipes you can learn", "Quest items", "Disenchant instead of greed",
        "Also bind on pickup" } },
    appearance = { comfort = { "Background opacity", "Frame material", "Action bar end caps", "Cinema screen while AFK" },
        complete = { "Heading font", "Use the mUI font in Blizzard windows too", "Screen margin", "Icons", "Accent colour",
            "Hardcore mode (just for fun)" } },
    unitframes = { comfort = { "Names", "Power text", "Cast bar", "Cast bar position", "3D portrait in the health bar",
            "Execute line", "Show swing timer", "Buff nearby players", "Show pet helper", "Threat bar", "Show class reagents" },
        complete = { "Power text colour" } },
    groupframes = { comfort = { "Show group frames when solo", "mUI group tools",
            "Accept summons", "Accept resurrections", "Decline duels", "Ready check: remind me of missing food, flask and rune" },
        complete = { "Accept invites from friends and guild" } },
    nameplates = { comfort = { "Rare and elite symbol", "mUI names instead of Blizzard names" },
        complete = { "Name size", "Title below NPC names", "Owner below companions" } },
    auras = { comfort = { "Time remaining" },
        complete = { "Spell ID or name" } },
    tooltip = { comfort = { "Hide in combat", "Compared item on the tooltip's spot", "Show who cast buffs and debuffs", "Item count on your characters",
            "Auction house price", "Rare and elite behind NPC names", "Class icon", "Item level", "Target" },
        complete = { "Show IDs", "Stat gains", "Position of mUI's lines" } },
    actionbars = { comfort = { "Attack with abilities", "Mark old spell ranks", "Use new ranks automatically",
            "Put new spells on free slots", "Speed aspect pulses" },
        complete = { "Mouseover casting" } },
    actionbars_main = { comfort = { "Buttons" } },
    actionbars_extra = { comfort = { "Buttons" } },
    microbar = { comfort = { "Visibility" } },
    minimap = { comfort = { "Texts and icons", "Quest XP", "Show flight time", "Quest turn-ins on the flight map", "Visibility", "Position" } },
    chat = { comfort = { "Background", "Fade out after", "Class icons before names", "Level at names", "Timestamps (12:04)",
            "Reputation with a bar", "Highlight group searches", "Spam brake", "Arrow keys in the input line",
            "Faster scrolling", "Tooltip on links", "Clickable \"inv\"" },
        complete = { "Emojis as pictures", "Highlight roles", "Sound when someone mentions you", "Nickname in guild chat",
            "Visibility", "Category" } },
    alerts = { comfort = { "Show the group's loot", "Combat message", "Class trainer reminder", "Class trainer advice",
            "Buff reminder", "Profession reminder", "Weapon skill reminder", "Hide combat error messages",
            "Skip cinematics you have seen" },
        complete = { "Roll results", "Hide NPC speech pop-ups" } },
    bags = { comfort = { "Bag width", "Favorites in their own row", "Gold corners on favorites", "Sell junk and repair at merchants", "Protect profession tools",
            "Sparkle on herbs, ore and quest objects", "Fishing bag", "Restock ammunition and reagents" },
        complete = { "Repair from the guild bank", "Also other objects (benches, chests, mailboxes)", "Double-click to cast" } },
    quests = { comfort = { "Position", "Sort", "Show quest level", "Mark the most valuable reward", "Remind me of class quests",
            "Guide tab in the tracker", "Arrow", "Next objective with distance", "Direction arrow", "Turn-in NPC", "Quest items from Questie" },
        complete = { "Group by zone", "Hide finished objectives", "Collapse finished quests", "Collapse in combat",
            "Accept quests automatically", "Hand in quests automatically", "Icons on the continent map" } },
    upgrades = { comfort = { "Show gain as" }, complete = { "Rating in the tooltip", "Rank in the BiS list", "Weights from", "Profile" } },
    character = { comfort = { "Item levels on the equipment slots", "Mark items for empty slots", "Count missing enchants" } },
    loot = { comfort = { "Fast loot" } },
    professions = { comfort = { "Status, sources and profit" }, complete = { "Crafting queue" } },
    dungeons = { comfort = { "mUI damage meter", "Hide out of combat" }, complete = { "Second window", "Hide while solo" } },
}
-- pages with rows in Comfort/Complete (and grids/blocks that pass a tier): they get the view switch
local function TierLabels(key)
    local tiers = TIERS[key]
    if not tiers then return nil end
    local set = {}
    for _, label in ipairs(tiers.comfort or {}) do set[L[label]] = 2 end
    for _, label in ipairs(tiers.complete or {}) do set[L[label]] = 3 end
    return set
end
local function HasViews(key) return TIERS[key] ~= nil end
local VIEWS = { "essentials", "comfort", "complete" }
-- the view of the settings window: the one picked there, else the profile's tier from the setup
local function ViewRank()
    local view = ns.root.settingsView
    if view == nil and ns.root.settingsAll then view = "complete" end -- before 0.9: Simple / All
    view = view or (ns.ProfileTier and ns.ProfileTier()) or "comfort"
    return ns.TIER_RANK and ns.TIER_RANK[view] or 3
end
local ONE_COLUMN = { dev = true, unitauras = true, skins = true, profiles = true, whatsnew = true, changelog = true, credits = true }


local pageByKey = {}

-- BETA label (UI.BetaBadge): on pages marked beta = true, on their tab and on the area's tile
local function BetaBadge(parent) return UI.BetaBadge(parent, 0.8) end
local function BetaWidth(b) return math.ceil(b.Label:GetUnboundedStringWidth() * 0.8) + 6 end
local BETA_GAP = UI.BetaGap(0.8)
local areaOf = {} -- page key -> area
local view -- "start" or the area shown

local function PageModuleLoaded(entry)
    if not entry.module then return true end
    local needs = type(entry.module) == "table" and entry.module or { entry.module }
    for _, area in ipairs(needs) do if ns.ModuleLoaded(area) then return true end end
    return false
end

-- Build a page the first time it is shown (all pages at once made opening slow)
local DropPages, ShowPage -- defined below
local function EnsurePage(entry)
    if entry.page then return entry.page end
    local page = UI.Page(window.content)
    page:Hide()
    page.key = entry.key
    page.tierLabels = TierLabels(entry.key)
    page.viewRank = ViewRank()
    -- settings pages in two columns like the design; overview, skins, profiles and the footer pages
    -- stay one column (grids, lists, long texts)
    page.columns = not ONE_COLUMN[entry.key] and not entry.key:find("^plugin:")
    if page.columns then page.twoColumns = false end
    entry.page = page
    entry.build(page)
    page:LayoutColumns()
    return page
end
-- Simple/All switched: pages are built again on their next show (the old ones stay hidden)
function DropPages()
    for _, entry in pairs(pageByKey) do
        if entry.page then entry.page:Hide(); entry.page = nil end
    end
end

local SelectArea -- forward

function ShowPage(area, key)
    for _, tabKey in ipairs(area.tabs) do
        local entry = pageByKey[tabKey]
        local selected = tabKey == key
        if entry.page then entry.page:SetShown(selected) end
        if area.tabButtons and area.tabButtons[tabKey] then area.tabButtons[tabKey]:SetActive(selected) end
        if selected then
            local page = EnsurePage(entry) -- built first: its NEW labels show this one time
            if entry.new then
                ns.MarkNewSeen(tabKey, entry.new)
                local tab = area.tabButtons and area.tabButtons[tabKey]
                if tab and tab.newBadge then
                    tab.newBadge:Hide()
                    tab.newBadge, tab.extra = nil, nil
                    tab:Fit()
                end
                if area.newTileBadge and not area.HasNew() then area.newTileBadge:Hide() end
            end
            page:Show()
            page:Refresh()
            window.scroll:SetContentHeight(page.y)
            window.scroll:ScrollToTop()
        end
    end
    area.current = key
    window.current = key
    if window.UpdatePreviewButton then window.UpdatePreviewButton() end
    if window.UpdateModeSwitch then window.UpdateModeSwitch(key) end
end

local function HideAllPages()
    for _, entry in pairs(pageByKey) do if entry.page then entry.page:Hide() end end
end

local function ShowStart()
    if window.SetCollapsed then window.SetCollapsed(false) end -- a collapsed window opens whole again
    if window.CloseConfirm then window.CloseConfirm() end
    view = "start"
    HideAllPages()
    for _, area in ipairs(window.areas) do if area.tabRow then area.tabRow:Hide() end end
    window.areaHeader:Hide()
    window.startHeader:Show()
    window.scroll:Hide()
    window.start:Show()
    window.current = nil
    if window.UpdatePreviewButton then window.UpdatePreviewButton() end
    if window.UpdateModeSwitch then window.UpdateModeSwitch(nil) end
end

function SelectArea(area, key)
    if window.SetCollapsed then window.SetCollapsed(false) end
    if window.CloseConfirm then window.CloseConfirm() end
    view = area
    window.start:Hide()
    window.startHeader:Hide()
    window.areaHeader:Show()
    window.areaTitle:SetText(area.label)
    for _, other in ipairs(window.areas) do if other.tabRow then other.tabRow:SetShown(other == area) end end
    -- one tab only (e.g. Combat): no tab row, the page starts higher
    local tabbed = #area.tabs > 1
    -- the Essentials/All switch needs the tab row's height too
    local key0 = key or area.current or area.tabs[1]
    local switch = HasViews(key0)
    window.scroll:ClearAllPoints()
    window.scroll:SetPoint("TOPLEFT", PAD, (tabbed or switch) and -94 or -62)
    window.scroll:SetPoint("BOTTOMRIGHT", -28, window.reloadShown and 52 or 16)
    window.scroll:Show()
    ShowPage(area, key or area.current or area.tabs[1])
end

-- Tile on the start page: Cinzel heading, one muted line, hover glow
local function Tile(parent, area, onClick)
    local tile = CreateFrame("Button", nil, parent)
    tile:SetHeight(TILE_HEIGHT)
    UI.Card(tile)
    local hover = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
    hover:SetAllPoints()
    hover:SetColorTexture(unpack(UI.HOVER))
    hover:Hide()
    local title = UI.Heading(tile, 13, "LEFT")
    title:SetPoint("TOPLEFT", 12, -11)
    title:SetPoint("RIGHT", -10, 0)
    title:SetWordWrap(false)
    title:SetText(area.label)
    local text = UI.Text(tile, 11, "LEFT", UI.MUTED)
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    text:SetPoint("RIGHT", -10, 0)
    text:SetWordWrap(false)
    text:SetText(area.text or "")
    local titleColor = UI.HEADING
    if area.dev then
        -- Developer tools: a gold tile, so nobody forgets it is running
        titleColor = DEV_GOLD
        local tint = tile:CreateTexture(nil, "BACKGROUND", nil, 1)
        tint:SetAllPoints()
        tint:SetColorTexture(DEV_GOLD[1], DEV_GOLD[2], DEV_GOLD[3], 0.08)
        title:SetTextColor(unpack(titleColor))
    end
    local betaKeys = {}
    for _, key in ipairs(area.tabs or {}) do
        if pageByKey[key] and pageByKey[key].beta then betaKeys[#betaKeys + 1] = key end
    end
    local function AreaHasNew()
        for _, key in ipairs(area.tabs or {}) do
            local entry = pageByKey[key]
            if entry and not entry.beta and ns.NewBadgeShows(entry.new, key) then return true end
        end
        return false
    end
    if #betaKeys > 0 then
        local badge = BetaBadge(tile)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", 12, -11)
        title:SetWidth(math.ceil(title:GetUnboundedStringWidth()) + 2)
        badge:SetPoint("LEFT", title, "RIGHT", BETA_GAP, 0)
    elseif AreaHasNew() then
        local badge = UI.NewBadge(tile, 0.8)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", 12, -11)
        title:SetWidth(math.ceil(title:GetUnboundedStringWidth()) + 2)
        badge:SetPoint("LEFT", title, "RIGHT", BETA_GAP, 0)
        area.newTileBadge, area.HasNew = badge, AreaHasNew
    end
    if area.badge then
        -- small count after the name (new errors); the name gives it room while it shows
        local badge = CreateFrame("Frame", nil, tile)
        badge:SetHeight(16)
        local bg = badge:CreateTexture(nil, "ARTWORK")
        bg:SetAllPoints()
        bg:SetColorTexture(DEV_GOLD[1], DEV_GOLD[2], DEV_GOLD[3], 1)
        badge.text = UI.Text(badge, 10, "CENTER", { 0.1, 0.08, 0.03 })
        badge.text:SetPoint("CENTER", 0, 0)
        local function Update()
            local value = area.badge()
            badge:SetShown(value ~= nil)
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", 12, -11)
            if value then
                badge.text:SetText(value)
                badge:SetWidth(math.ceil(badge.text:GetUnboundedStringWidth()) + 10)
                local room = tile:GetWidth() - 22 - badge:GetWidth() - 8
                title:SetWidth(math.min(math.ceil(title:GetUnboundedStringWidth()) + 2, math.max(room, 40)))
                badge:SetPoint("LEFT", title, "RIGHT", 8, 0)
            else
                title:SetPoint("RIGHT", -10, 0)
            end
        end
        ns.HookScript(tile, "OnShow", "OnShow Options.lua:2471", Update)
        ns.HookScript(tile, "OnSizeChanged", "OnSizeChanged Options.lua:2472", Update)
    end
    ns.SetScript(tile, "OnEnter", "OnEnter Options.lua:2474", function() hover:Show() title:SetTextColor(unpack(UI.ACCENT)) end)
    ns.SetScript(tile, "OnLeave", "OnLeave Options.lua:2475", function() hover:Hide() title:SetTextColor(unpack(titleColor)) end)
    ns.SetScript(tile, "OnClick", "OnClick Options.lua:2476", onClick)
    return tile
end

-- A row of tiles; returns the y below it
local function TileGrid(parent, areas, y, width)
    local w = (width - (START_COLUMNS - 1) * TILE_GAP) / START_COLUMNS
    local n = 0
    for _, area in ipairs(areas) do
        if area.visible then
            local col, line = n % START_COLUMNS, math.floor(n / START_COLUMNS)
            local tile = Tile(parent, area, function() SelectArea(area) end)
            tile:SetWidth(w)
            tile:SetPoint("TOPLEFT", col * (w + TILE_GAP), -(y + line * (TILE_HEIGHT + TILE_GAP)))
            n = n + 1
        end
    end
    local lines = math.ceil(n / START_COLUMNS)
    return y + lines * (TILE_HEIGHT + TILE_GAP)
end

-- Small dropdown in the header (profile, layout): an icon on the left says what it is (name in the
-- tooltip, no caption above: Benny, keeps the header calm), current value, list on click
local function HeaderDropdown(parent, caption, iconName, width, height, items, get, set)
    local holder = CreateFrame("Button", nil, parent)
    holder:SetSize(width, height)
    local bg = UI.Box(holder)
    local icon = UI.Icon(holder, iconName, 14, UI.MUTED)
    icon:SetPoint("LEFT", 8, 0)
    local current = UI.Text(holder, 12, "LEFT")
    current:SetPoint("LEFT", icon, "RIGHT", 7, 0)
    current:SetPoint("RIGHT", -22, 0)
    current:SetWordWrap(false)
    local arrow = UI.Icon(holder, "ChevronDown", 14, UI.ACCENT)
    arrow:SetPoint("RIGHT", -5, 0)
    ns.SetScript(holder, "OnEnter", "OnEnter Options.lua:2511", function(self)
        bg:SetColorTexture(unpack(UI.HOVER))
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(caption, 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(holder, "OnLeave", "OnLeave Options.lua:2517", function()
        bg:SetColorTexture(unpack(UI.FIELD))
        GameTooltip:Hide()
    end)
    function holder:Refresh()
        local value = get()
        current:SetText(value or "")
        for _, item in ipairs(items()) do
            if item.value == value then current:SetText(item.label) end
        end
    end
    ns.SetScript(holder, "OnClick", "OnClick Options.lua:2528", function()
        GameTooltip:Hide()
        UI.OpenList(holder, items(), get(), function(value)
            set(value)
            holder:Refresh()
        end)
    end)
    return holder
end

local function CreateWindow()
    window = CreateFrame("Frame", "MeredanUIOptions", UIParent)
    -- lower on small screens / large UI scale; the content scrolls then
    window:SetSize(WIDTH, math.min(HEIGHT, UIParent:GetHeight() - 120))
    window:SetPoint("TOP", UIParent, "TOP", 0, -160) -- above the frames so they stay visible
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    ns.SetScript(window, "OnDragStart", "OnDragStart Options.lua:2548", window.StartMoving)
    ns.SetScript(window, "OnDragStop", "OnDragStop Options.lua:2549", window.StopMovingOrSizing)
    UI.Box(window, ns.RuneBackground(0.98), true)
    ns.RuneFrame(window)
    tinsert(UISpecialFrames, "MeredanUIOptions") -- Esc closes

    -- Header on the start page: "Meredan" light, "UI" in the accent (Cinzel, rune look)
    window.startHeader = CreateFrame("Frame", nil, window)
    window.startHeader:SetAllPoints()
    local title = UI.Title(window.startHeader, 20, "LEFT")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Meredan|cff8ecbb4UI|r")
    local version = UI.Text(window.startHeader, 11, "LEFT", UI.MUTED)
    version:SetPoint("LEFT", title, "RIGHT", 8, -1)
    version:SetText(ns.VERSION)
    if ns.ModuleLoaded("Dev") then
        -- module mUI Dev records in the background: say so where everyone looks first
        local dev = CreateFrame("Frame", nil, window.startHeader)
        dev:SetHeight(16)
        dev:SetPoint("LEFT", version, "RIGHT", 10, 1)
        local bg = dev:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(DEV_GOLD[1], DEV_GOLD[2], DEV_GOLD[3], 0.16)
        for _, e in ipairs(ns.AddBorder(dev)) do e:SetVertexColor(DEV_GOLD[1], DEV_GOLD[2], DEV_GOLD[3], 0.5) end
        local label = UI.Text(dev, 10, "CENTER", DEV_GOLD)
        label:SetPoint("CENTER")
        label:SetText(L["DEV ON"])
        dev:SetWidth(math.ceil(label:GetUnboundedStringWidth()) + 14)
    end

    -- Header on an area page: short "mUI", back to the start page, the area's name
    window.areaHeader = CreateFrame("Frame", nil, window)
    window.areaHeader:SetAllPoints()
    local short = UI.Title(window.areaHeader, 18, "LEFT")
    short:SetPoint("TOPLEFT", 16, -17)
    short:SetText("m|cff8ecbb4UI|r")
    local back = CreateFrame("Button", nil, window.areaHeader)
    back:SetPoint("LEFT", short, "RIGHT", 14, 0)
    back:SetSize(64, 20)
    back.text = UI.Text(back, 12, "LEFT", UI.ACCENT)
    back.text:SetPoint("LEFT")
    back.text:SetText("← " .. L["Start"])
    ns.SetScript(back, "OnEnter", "OnEnter Options.lua:2590", function(self) self.text:SetTextColor(unpack(UI.TEXT)) end)
    ns.SetScript(back, "OnLeave", "OnLeave Options.lua:2591", function(self) self.text:SetTextColor(unpack(UI.ACCENT)) end)
    ns.SetScript(back, "OnClick", "OnClick Options.lua:2592", ShowStart)
    local slash = UI.Text(window.areaHeader, 12, "LEFT", UI.MUTED)
    slash:SetPoint("LEFT", back, "RIGHT", 2, 0)
    slash:SetText("/")
    window.areaTitle = UI.Heading(window.areaHeader, 15, "LEFT")
    window.areaTitle:SetPoint("LEFT", slash, "RIGHT", 8, 0)
    window.areaHeader:Hide()

    local close = UI.IconButton(window, "Close", function() window:Hide() end, 24)
    close:SetPoint("TOPRIGHT", -10, -13)

    -- Collapse during preview: only the header stays, semi-transparent (opaque on mouseover)
    -- - so the whole preview is visible
    local COLLAPSED_HEIGHT, COLLAPSED_ALPHA = 50, 0.55
    local collapsed, fullHeight, hiddenChildren = false, nil, {}
    local collapse, previewButton
    local keep = {}
    local function SetCollapsed(state)
        if state == collapsed then return end
        collapsed = state
        if state then
            fullHeight = window:GetHeight()
            wipe(hiddenChildren)
            for _, child in ipairs({ window:GetChildren() }) do
                if not keep[child] and child:IsShown() then
                    hiddenChildren[#hiddenChildren + 1] = child
                    child:Hide()
                end
            end
            window:SetHeight(COLLAPSED_HEIGHT)
            ns.SetOnUpdate(window, "OnUpdate Options.lua:2622", function(self)
                self:SetAlpha(self:IsMouseOver() and 1 or COLLAPSED_ALPHA)
            end)
        else
            ns.SetOnUpdate(window, "OnUpdate Options.lua:2626", nil)
            window:SetAlpha(1)
            if fullHeight then window:SetHeight(fullHeight) end
            for _, child in ipairs(hiddenChildren) do child:Show() end
            wipe(hiddenChildren)
        end
        ns.SetIcon(collapse.icon, (state and "Plus" or "Minus"))
    end
    window.SetCollapsed = SetCollapsed
    window.IsCollapsed = function() return collapsed end
    collapse = UI.IconButton(window, "Minus", function() SetCollapsed(not collapsed) end, 24)
    ns.HookScript(collapse, "OnEnter", "OnEnter Options.lua:2637", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(collapsed and L["Expand"] or L["Collapse"])
        GameTooltip:Show()
    end)
    ns.HookScript(collapse, "OnLeave", "OnLeave Options.lua:2642", function() GameTooltip:Hide() end)
    collapse:Hide()

    -- one preview for everything for now (Core/Preview.lua); collapsing only while it runs
    -- Start page: "Show all"; a page: "Preview: <topic>" with only that page's parts (Core/Preview.lua),
    -- no button on pages with nothing to preview. Collapsing only while a preview runs.
    local function PreviewTopic()
        if view == "start" then return nil end
        return window.current
    end
    function window.UpdatePreviewButton()
        local active = ns.Preview.IsActive()
        local key = PreviewTopic()
        local label
        if active then
            label = L["Stop preview"]
        elseif not key then
            label = L["Show all"]
        else
            local area = areaOf[key]
            local name = area and #area.tabs > 1 and (area.tabLabels and area.tabLabels[key] or pageByKey[key].label)
                or (area and area.label) or ""
            label = L["Preview: %s"]:format(name)
        end
        previewButton.Text:SetText(label)
        previewButton.Text:SetTextColor(unpack(active and UI.ACCENT or UI.TEXT))
        previewButton:SetWidth(math.max(130, math.ceil(previewButton.Text:GetUnboundedStringWidth()) + 32))
        local shown = active or not key or ns.Preview.HasTopic(key)
        previewButton:SetShown(shown)
        -- unit/group frame pages: the button opens the preview panel (label with arrow, mint while open)
        local sized = shown and key and ns.Preview.HasGroupSize(key)
        window.previewSized = sized
        if sized then
            previewButton.Text:SetText(L["Preview: %s"]:format(pageByKey[key] and (areaOf[key] and #areaOf[key].tabs > 1
                and pageByKey[key].label or areaOf[key].label) or ""))
            previewButton.Text:SetTextColor(unpack((active or window.previewPanel:IsShown()) and UI.ACCENT or UI.TEXT))
            previewButton:SetWidth(math.max(130, math.ceil(previewButton.Text:GetUnboundedStringWidth()) + 48))
        else
            window.previewPanel:Hide()
        end
        window.previewChevron:SetShown(sized and true or false)
        window.previewChevron:SetRotation(window.previewPanel:IsShown() and math.pi or 0)
        if window.previewPanel:IsShown() then window.UpdatePreviewPanel() end
        previewButton:ClearAllPoints()
        previewButton:SetPoint("RIGHT", close, "LEFT", -8, 0)
        if window.layoutDrop then -- no button: the dropdowns move up to the close button
            window.layoutDrop:ClearAllPoints()
            if shown then
                -- while a preview runs the collapse button sits left of the preview button: room for it
                window.layoutDrop:SetPoint("BOTTOMRIGHT", previewButton, "BOTTOMLEFT", active and -(12 + 24 + 6) or -12, 0)
            else
                window.layoutDrop:SetPoint("RIGHT", close, "LEFT", -8, 0) -- centred on X, like the button
            end
        end
        collapse:SetShown(active)
        if not active then SetCollapsed(false) end
    end
    previewButton = UI.Button(window, "", function()
        if window.previewSized then -- unit/group frame pages: open or close the panel
            window.previewPanel:SetShown(not window.previewPanel:IsShown())
        else
            ns.Preview.Toggle(PreviewTopic())
        end
        window.UpdatePreviewButton()
    end, 130)
    previewButton:SetPoint("RIGHT", close, "LEFT", -8, 0)
    -- Unit and group frame pages (design): the button opens a small panel below it with the group size,
    -- boss frames / cast bars / arena and a start-stop button
    local chevron = UI.Icon(previewButton, "ChevronDown", 12, UI.ACCENT)
    chevron:SetPoint("RIGHT", -8, 0)
    chevron:Hide()
    local panel = CreateFrame("Frame", nil, window)
    panel:SetFrameLevel(window:GetFrameLevel() + 80)
    panel:SetSize(340, 186)
    panel:SetPoint("TOPRIGHT", previewButton, "BOTTOMRIGHT", 0, -8)
    UI.Box(panel, { 0.09, 0.095, 0.105, 1 })
    for _, edge in ipairs(ns.AddBorder(panel, true)) do edge:SetVertexColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 0.7) end
    panel:EnableMouse(true)
    panel:Hide()
    local heading = UI.Heading(panel, 12, "LEFT")
    heading:SetPoint("TOPLEFT", 14, -14)
    heading:SetText(L["Preview of this page"])
    local sub = UI.Text(panel, 11, "LEFT", UI.MUTED)
    sub:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    sub:SetText(L["Only frames, with sample values. Off in combat."])
    local groupLabel = UI.Text(panel, 11, "LEFT", UI.MUTED)
    groupLabel:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -12)
    groupLabel:SetText(L["Group"])
    local SIZES = { { "solo", L["Solo"] }, { "group", L["Group 5"] }, { "raid", L["Raid 25"] }, { "raid40", L["Raid 40"] } }
    local sizeButtons = {}
    local segWidth = (340 - 28) / #SIZES
    for i, size in ipairs(SIZES) do
        local b = CreateFrame("Button", nil, panel)
        b:SetSize(segWidth, 26)
        b:SetPoint("TOPLEFT", groupLabel, "BOTTOMLEFT", (i - 1) * segWidth, -6)
        b.bg = UI.Box(b)
        b.text = UI.Text(b, 11, "CENTER")
        b.text:SetPoint("CENTER", 0, -1)
        b.text:SetText(size[2])
        ns.SetScript(b, "OnClick", "OnClick Options.lua:2741", function()
            ns.Preview.SetGroupKind(size[1])
            window.UpdatePreviewPanel()
        end)
        sizeButtons[i] = b
    end
    local OPTIONS = { { "boss", L["Boss frames"] }, { "castbars", L["Cast bars"] }, { "arena", L["Arena"] } }
    local optionBoxes = {}
    local x = 0
    for i, option in ipairs(OPTIONS) do
        local b = CreateFrame("Button", nil, panel)
        b:SetHeight(18)
        local box = CreateFrame("Frame", nil, b)
        box:SetSize(16, 16)
        box:SetPoint("LEFT")
        UI.CheckBg(box)
        b.fill = UI.CheckFill(box)
        local text = UI.Text(b, 12, "LEFT")
        text:SetPoint("LEFT", box, "RIGHT", 7, 0)
        text:SetText(option[2])
        b:SetWidth(16 + 7 + text:GetUnboundedStringWidth() + 4)
        b:SetPoint("TOPLEFT", sizeButtons[1], "BOTTOMLEFT", x, -12)
        x = x + b:GetWidth() + 16
        ns.SetScript(b, "OnClick", "OnClick Options.lua:2764", function()
            local options = ns.Preview.Options()
            ns.Preview.SetOption(option[1], not options[option[1]])
            window.UpdatePreviewPanel()
        end)
        optionBoxes[i] = b
    end
    local runButton = UI.Button(panel, "", function()
        ns.Preview.Toggle(PreviewTopic())
        window.UpdatePreviewButton()
    end, 340 - 28)
    runButton:SetPoint("BOTTOMLEFT", 14, 14)
    function window.UpdatePreviewPanel()
        local kind = ns.Preview.GroupKind()
        for i, b in ipairs(sizeButtons) do
            local on = SIZES[i][1] == kind
            b.bg:SetColorTexture(unpack(on and UI.HOVER or UI.FIELD))
            b.text:SetTextColor(unpack(on and UI.ACCENT or UI.MUTED))
        end
        local options = ns.Preview.Options()
        for i, b in ipairs(optionBoxes) do b.fill:SetShown(options[OPTIONS[i][1]] and true or false) end
        runButton.Text:SetText(ns.Preview.IsActive() and L["Stop preview"] or L["Start preview"])
    end
    window.previewPanel, window.previewChevron = panel, chevron
    ns.HookScript(window, "OnHide", "OnHide Options.lua:2788", function() panel:Hide() end)
    collapse:SetPoint("RIGHT", previewButton, "LEFT", -6, 0)
    ns.OnPreviewChanged = window.UpdatePreviewButton -- also on /mui t and entering combat

    -- Profile and layout right at the top (the profile page manages them)
    local Profiles = ns.Profiles
    -- same height and bottom edge as "Show all" (Benny: one line)
    local rowHeight = previewButton:GetHeight()
    local layoutDrop = HeaderDropdown(window, L["Layout"], "Square", 140, rowHeight, function()
        local items = {}
        for _, layout in ipairs(ns.LAYOUTS) do items[#items + 1] = { value = layout.id, label = layout.name } end
        return items
    end, function() return ns.CurrentLayout().id end, function(id)
        ns.SetLayout(id)
        UI.MarkReload(L["Screen layout"])
    end)
    layoutDrop:SetPoint("BOTTOMRIGHT", previewButton, "BOTTOMLEFT", -12, 0)
    window.layoutDrop = layoutDrop
    local profileDrop = HeaderDropdown(window, L["Profile"], "MicroCharacter", 170, rowHeight, function()
        local items = {}
        for _, name in ipairs(Profiles.List()) do items[#items + 1] = { value = name, label = name } end
        return items
    end, function() return ns.char.profile end, function(name) Profiles.Switch(name) end)
    profileDrop:SetPoint("BOTTOMRIGHT", layoutDrop, "BOTTOMLEFT", -8, 0)
    for _, frame in ipairs({ close, collapse, previewButton, window.previewPanel, layoutDrop, profileDrop, window.startHeader, window.areaHeader }) do
        keep[frame] = true
    end
    window.KeepCollapsed = function(frame) hiddenChildren[#hiddenChildren + 1] = frame end

    -- Reload bar at the bottom: appears once a setting that needs a reload was changed
    local reloadBar = CreateFrame("Frame", nil, window)
    reloadBar:SetHeight(32)
    reloadBar:SetPoint("BOTTOMLEFT", 10, 10)
    reloadBar:SetPoint("BOTTOMRIGHT", -10, 10)
    UI.Box(reloadBar, { 0.1, 0.09, 0.06, 1 })
    for _, edge in ipairs(ns.AddBorder(reloadBar, true)) do edge:SetVertexColor(unpack(UI.TAG)) end
    local reloadText = UI.Text(reloadBar, 12, "LEFT")
    reloadText:SetPoint("LEFT", 10, 0)
    reloadText:SetPoint("RIGHT", -240, 0)
    reloadText:SetWordWrap(false)
    local reloadNow = UI.Button(reloadBar, L["Reload UI now"], ReloadUI, 120)
    reloadNow:SetPoint("RIGHT", -6, 0)
    reloadBar:Hide()

    -- Content of an area page, scrolls for long pages
    local scroll = UI.ScrollArea(window)
    scroll:SetPoint("TOPLEFT", PAD, -94)
    scroll:SetPoint("BOTTOMRIGHT", -28, 16)
    scroll.child:SetWidth(CONTENT_WIDTH) -- set before building so hints wrap correctly
    scroll:Hide()
    window.scroll = scroll
    window.content = scroll.child

    local pending, pendingOrder = {}, {}
    local function ShowReloadBar(shown)
        window.reloadShown = shown
        if shown and window.IsCollapsed and window.IsCollapsed() then
            window.KeepCollapsed(reloadBar) -- shows once the window opens whole again
            return
        end
        reloadBar:SetShown(shown)
        if scroll:IsShown() then scroll:SetPoint("BOTTOMRIGHT", -28, shown and 52 or 16) end
        -- the start page's links sit at the bottom: above the bar while it shows
        if window.start then window.start:SetPoint("BOTTOMRIGHT", -PAD, shown and 52 or 16) end
    end
    UI.MarkReload = function(label)
        if not pending[label] then
            pending[label] = true
            pendingOrder[#pendingOrder + 1] = label
        end
        local n, list = #pendingOrder, table.concat(pendingOrder, ", ")
        if n == 1 then
            reloadText:SetText(L["1 change takes effect after a reload: %s"]:format(list))
        else
            reloadText:SetText(L["%d changes take effect after a reload: %s"]:format(n, list))
        end
        ShowReloadBar(true)
    end
    local later = UI.Button(reloadBar, L["Later"], function()
        wipe(pending)
        wipe(pendingOrder)
        ShowReloadBar(false)
    end, 90)
    later:SetPoint("RIGHT", reloadNow, "LEFT", -6, 0)

    -- "Really?" bar in red at the same place (deleting a profile …): replaces the reload bar while
    -- it asks, the reload bar comes back afterwards
    local confirmBar = CreateFrame("Frame", nil, window)
    confirmBar:SetHeight(32)
    confirmBar:SetPoint("BOTTOMLEFT", 10, 10)
    confirmBar:SetPoint("BOTTOMRIGHT", -10, 10)
    confirmBar:SetFrameLevel(reloadBar:GetFrameLevel() + 5)
    UI.Box(confirmBar, { 0.16, 0.05, 0.05, 1 })
    for _, edge in ipairs(ns.AddBorder(confirmBar, true)) do edge:SetVertexColor(0.85, 0.3, 0.28, 1) end
    local confirmText = UI.Text(confirmBar, 12, "LEFT")
    confirmText:SetPoint("LEFT", 10, 0)
    confirmText:SetPoint("RIGHT", -230, 0)
    confirmText:SetWordWrap(false)
    local confirmAction
    local function CloseConfirm()
        if not confirmBar:IsShown() then return end
        confirmAction = nil
        confirmBar:Hide()
        reloadBar:SetShown(window.reloadShown and true or false)
        if scroll:IsShown() then scroll:SetPoint("BOTTOMRIGHT", -28, window.reloadShown and 52 or 16) end
    end
    window.CloseConfirm = CloseConfirm
    local confirmCancel = UI.Button(confirmBar, CANCEL, CloseConfirm, 100)
    confirmCancel:SetPoint("RIGHT", -6, 0)
    local confirmOk = UI.Button(confirmBar, "", function()
        local action = confirmAction
        CloseConfirm()
        if action then action() end
    end, 110)
    confirmOk:SetPoint("RIGHT", confirmCancel, "LEFT", -6, 0)
    confirmOk.Text:SetTextColor(1, 0.45, 0.42)
    confirmBar:Hide()
    -- UI.Confirm(text, buttonLabel, onConfirm): asks in the bar; nothing happens until confirmed
    UI.Confirm = function(text, buttonLabel, onConfirm)
        confirmText:SetText(text)
        confirmOk.Text:SetText(buttonLabel)
        confirmAction = onConfirm
        reloadBar:Hide()
        confirmBar:Show()
        if scroll:IsShown() then scroll:SetPoint("BOTTOMRIGHT", -28, 52) end
    end

    -- Pages: plugins (Core/Plugins.lua) into their own area; pages of a module that is off left out
    -- found by its id: a fixed index broke when an area was added before it (Loot got the plugins)
    local pluginArea
    for _, area in ipairs(EXTENSIONS) do if area.id == "plugins" then pluginArea = area end end
    pluginArea.tabs = {}
    for _, entry in ipairs(ns.PluginPages and ns.PluginPages() or {}) do
        PAGES[#PAGES + 1] = entry
        table.insert(pluginArea.tabs, entry.key)
    end
    for _, entry in ipairs(PAGES) do
        if PageModuleLoaded(entry) then pageByKey[entry.key] = entry end
    end
    window.areas = {}
    local function Prepare(list)
        for _, area in ipairs(list) do
            local tabs = {}
            for _, key in ipairs(area.tabs) do
                if pageByKey[key] then tabs[#tabs + 1] = key; areaOf[key] = area end
            end
            area.tabs = tabs
            area.visible = #tabs > 0
            if area.visible then window.areas[#window.areas + 1] = area end
        end
    end
    Prepare(AREAS)
    Prepare(EXTENSIONS)
    -- footer pages: an area of one page each
    local footerAreas = {}
    for _, key in ipairs(FOOTER) do
        local entry = pageByKey[key]
        if entry then
            local area = { id = key, label = entry.label, tabs = { key }, visible = true, footer = true }
            areaOf[key] = area
            footerAreas[#footerAreas + 1] = area
            window.areas[#window.areas + 1] = area
        end
    end

    -- Tab rows (only for areas with more than one page)
    for _, area in ipairs(window.areas) do
        if #area.tabs > 1 then
            area.tabRow = CreateFrame("Frame", nil, window)
            area.tabRow:SetPoint("TOPLEFT", PAD, -56)
            area.tabRow:SetPoint("TOPRIGHT", -PAD, -56)
            area.tabRow:SetHeight(28)
            area.tabButtons = {}
            local prev
            for _, key in ipairs(area.tabs) do
                local tabLabel = area.tabLabels and area.tabLabels[key] or pageByKey[key].label
                local tab = UI.Tab(area.tabRow, tabLabel, function() ShowPage(area, key) end)
                if pageByKey[key].beta then
                    local badge = BetaBadge(tab)
                    badge:SetPoint("LEFT", tab.text, "RIGHT", BETA_GAP, 0)
                    tab.extra = BetaWidth(badge)
                    tab:Fit()
                elseif ns.NewBadgeShows(pageByKey[key].new, key) then -- BETA wins: never both
                    local badge = UI.NewBadge(tab, 0.8)
                    badge:SetPoint("LEFT", tab.text, "RIGHT", BETA_GAP, 0)
                    tab.extra = BetaWidth(badge)
                    tab:Fit()
                    tab.newBadge = badge
                end
                if prev then tab:SetPoint("LEFT", prev, "RIGHT", 4, 0) else tab:SetPoint("LEFT") end
                area.tabButtons[key] = tab
                prev = tab
            end
            UI.TabBaseline(area.tabRow, area.tabButtons[area.tabs[1]], 0)
            area.tabRow:Hide()
        end
    end

    -- Essentials / Comfort / Complete: right of the tabs, on pages with rows above Essentials
    local switch = CreateFrame("Frame", nil, window)
    switch:SetSize(246, 24)
    switch:SetPoint("TOPRIGHT", -PAD, -58) -- centred on the tab row (-56 … -84)
    local modeButtons = {}
    for i, view in ipairs(VIEWS) do
        local b = CreateFrame("Button", nil, switch)
        b:SetSize(82, 24)
        b.bg = UI.Box(b)
        b.text = UI.Text(b, 11, "CENTER")
        -- the font sits high in its box: one pixel down so the space above and below is equal
        b.text:SetPoint("CENTER", 0, -1)
        b.text:SetText(L[view == "essentials" and "Essentials" or view == "comfort" and "Comfort" or "Complete"])
        b:SetPoint("LEFT", (i - 1) * 82, 0)
        ns.SetScript(b, "OnClick", "OnClick Options.lua:3000", function()
            if ViewRank() == i then return end
            ns.root.settingsView = view
            ns.root.settingsAll = nil
            DropPages()
            local area = areaOf[window.current]
            if area then ShowPage(area, window.current) end
        end)
        modeButtons[i] = b
    end
    function window.UpdateModeSwitch(key)
        local has = key and HasViews(key)
        switch:SetShown(has and true or false)
        if not has then return end
        local rank = ViewRank()
        for i, b in ipairs(modeButtons) do
            b.bg:SetColorTexture(unpack(i == rank and UI.HOVER or UI.FIELD))
            b.text:SetTextColor(unpack(i == rank and UI.ACCENT or UI.MUTED))
        end
    end
    switch:Hide()

    -- Start page: tiles for mUI, then extensions, then the footer links
    local start = CreateFrame("Frame", nil, window)
    start:SetPoint("TOPLEFT", PAD, -64)
    start:SetPoint("BOTTOMRIGHT", -PAD, 16)
    window.start = start
    local width = WIDTH - 2 * PAD
    local y = 0
    -- Search over every setting: the results replace the tiles while you type
    local search = UI.EditBox(start, 30)
    search:SetPoint("TOPLEFT")
    search:SetPoint("TOPRIGHT")
    search:SetTextInsets(28, 28, 0, 0)
    local glass = UI.Icon(search, "Search", 14, UI.MUTED)
    glass:SetPoint("LEFT", 9, 0)
    local hint = UI.Text(search, 13, "LEFT", UI.MUTED)
    hint:SetPoint("LEFT", 28, 0)
    hint:SetText(L["Search all settings"])
    UI.AddClearButton(search, function() search:SetText("") end)
    local tiles = CreateFrame("Frame", nil, start)
    tiles:SetPoint("TOPLEFT", 0, -42)
    tiles:SetPoint("BOTTOMRIGHT")
    local results = CreateFrame("Frame", nil, start)
    results:SetPoint("TOPLEFT", 0, -42)
    results:SetPoint("BOTTOMRIGHT", 0, 28)
    results:Hide()
    local resultRows = {}
    local noResult = UI.Text(results, 12, "LEFT", UI.MUTED)
    noResult:SetPoint("TOPLEFT", 4, -4)
    noResult:SetText(L["Nothing found."])
    -- open a page, scroll one of its rows into view and let it glow (search hits, clicks in the
    -- settings preview). label nil: the page only. A row of a fuller view switches to that view.
    -- Module toggles carry "  <Addon> active" after their label: the start is enough.
    local function Matches(itemLabel, label)
        return itemLabel == label or (type(itemLabel) == "string" and itemLabel:sub(1, #label + 2) == label .. "  ")
    end
    local function JumpTo(key, label, view)
        local area, entry = areaOf[key], pageByKey[key]
        if not (area and entry) then return end
        if label then
            for _, item in ipairs(EnsurePage(entry).index or {}) do
                if Matches(item.label, label) and (not view or not item.view or item.view == view) then
                    -- a row of another frame (unit frames page): pick that frame, the page is built again
                    if item.view and ns.SettingsPreview and ns.SettingsPreview.UnitView() ~= item.view then
                        ns.SettingsPreview.SetUnitView(item.view)
                        entry.page:Hide()
                        entry.page = nil
                    end
                    if item.rank and item.rank > ViewRank() then
                        ns.root.settingsView = VIEWS[item.rank]
                        DropPages()
                    end
                    break
                end
            end
        end
        SelectArea(area, key)
        local page = entry.page
        if not (label and page) then return end
        local row
        for _, item in ipairs(page.index or {}) do
            if Matches(item.label, label) and item.row and (not view or not item.view or item.view == view) then row = item.row break end
        end
        if not row then return end
        ns.After("Timer Options.lua:3085", 0, function()
            if not (row:GetTop() and page:GetTop()) then return end
            window.scroll:ScrollTo(page:GetTop() - row:GetTop() - 16)
            local glow = row.muiGlow or row:CreateTexture(nil, "BACKGROUND", nil, -1)
            row.muiGlow = glow
            glow:SetPoint("TOPLEFT", -6, 2)
            glow:SetPoint("BOTTOMRIGHT", 6, -2)
            local a = UI.ACCENT
            glow:SetColorTexture(a[1], a[2], a[3], 0.18)
            glow:Show()
            ns.After("Timer Options.lua:3095", 1.6, function() glow:Hide() end)
        end)
    end
    window.JumpTo = JumpTo
    -- unit frames page: the preview's switch picks a frame, the page shows that frame's settings
    if ns.SettingsPreview then
        ns.SettingsPreview.onUnitView = function()
            local entry = pageByKey.unitframes
            if not entry then return end
            if entry.page then entry.page:Hide(); entry.page = nil end
            if areaOf.unitframes and window:IsShown() then ShowPage(areaOf.unitframes, "unitframes") end
        end
    end
    -- jump to a found row (its page, switched to a fuller view if needed)
    local function Jump(hit)
        search:SetText("")
        search:ClearFocus()
        JumpTo(hit.key, hit.label, hit.view)
    end
    local function ResultRow(i)
        if resultRows[i] then return resultRows[i] end
        local b = CreateFrame("Button", nil, results)
        b:SetHeight(26)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * 28)
        b:SetPoint("RIGHT")
        b.bg = UI.Box(b)
        b.place = UI.Text(b, 11, "RIGHT", UI.MUTED)
        b.place:SetPoint("RIGHT", -10, 0)
        b.name = UI.Text(b, 12, "LEFT")
        b.name:SetPoint("LEFT", 10, 0)
        b.name:SetPoint("RIGHT", b.place, "LEFT", -12, 0)
        b.name:SetWordWrap(false)
        ns.SetScript(b, "OnEnter", "OnEnter Options.lua:3127", function(self) self.bg:SetColorTexture(unpack(UI.HOVER)) end)
        ns.SetScript(b, "OnLeave", "OnLeave Options.lua:3128", function(self) self.bg:SetColorTexture(unpack(UI.FIELD)) end)
        ns.SetScript(b, "OnClick", "OnClick Options.lua:3129", function(self) if self.hit then Jump(self.hit) end end)
        resultRows[i] = b
        return b
    end
    local MAX_RESULTS = 14
    local function RunSearch()
        local query = strtrim(search:GetText() or ""):lower()
        hint:SetShown(query == "")
        if #query < 2 then
            results:Hide()
            tiles:Show()
            return
        end
        tiles:Hide()
        results:Show()
        -- every page built once, so all rows are known (the simple view still lists rare rows)
        local hits = {}
        for _, area in ipairs(window.areas) do
            for _, key in ipairs(area.tabs) do
                local page = EnsurePage(pageByKey[key])
                for _, item in ipairs(page.index or {}) do
                    if #hits < MAX_RESULTS and type(item.label) == "string" and item.label:lower():find(query, 1, true) then
                        hits[#hits + 1] = { label = item.label, key = key, rank = item.rank, view = item.view,
                            place = area.label .. (#area.tabs > 1 and (" › " .. pageByKey[key].label) or "")
                                .. (item.view and (" › " .. (UNIT_VIEW_NAMES[item.view] or item.view)) or "") }
                    end
                end
            end
        end
        for i, hit in ipairs(hits) do
            local b = ResultRow(i)
            b.hit = hit
            b.name:SetText(hit.label)
            b.place:SetText(hit.place)
            b:Show()
        end
        for i = #hits + 1, #resultRows do resultRows[i]:Hide() end
        noResult:SetShown(#hits == 0)
    end
    ns.HookScript(search, "OnTextChanged", "OnTextChanged Options.lua:3168", RunSearch) -- Hook: the clear X listens to the same script
    -- The search needs every page built (their rows are the index): built all at once on the first
    -- letter it cost ~290 ms (measured 07.12.2026). After the window opens they are built in the
    -- background instead, one page per frame.
    local warm = CreateFrame("Frame", nil, window)
    warm:Hide()
    local warmQueue
    ns.SetOnUpdate(warm, "OnUpdate Options.lua:warm", function(self)
        if not warmQueue then
            warmQueue = {}
            for _, area in ipairs(window.areas) do
                for _, key in ipairs(area.tabs) do warmQueue[#warmQueue + 1] = key end
            end
        end
        while #warmQueue > 0 do
            local entry = pageByKey[table.remove(warmQueue, 1)]
            if entry and not entry.page then EnsurePage(entry) return end
        end
        warmQueue = nil
        self:Hide()
    end)
    window.WarmPages = function() warmQueue = nil warm:Show() end
    ns.HookScript(warm, "OnHide", "OnHide Options.lua:warm", function() warmQueue = nil end)
    ns.SetScript(search, "OnEscapePressed", "OnEscapePressed Options.lua:3191", function(self) self:SetText("") self:ClearFocus() end)
    local mui = UI.Text(tiles, 10, "LEFT", UI.MUTED)
    mui:SetPoint("TOPLEFT", 0, -y)
    mui:SetText("MUI")
    y = TileGrid(tiles, AREAS, y + 18, width) + 8
    local ext = UI.Text(tiles, 10, "LEFT", UI.MUTED)
    ext:SetPoint("TOPLEFT", 0, -y)
    ext:SetText(L["Extensions"]:upper())
    y = TileGrid(tiles, EXTENSIONS, y + 18, width) + 6 + 42
    local prev
    for _, area in ipairs(footerAreas) do
        local entry = pageByKey[area.tabs[1]]
        local link = CreateFrame("Button", nil, start)
        link:SetSize(10, 20)
        link.text = UI.Text(link, 12, "LEFT", UI.MUTED)
        link.text:SetPoint("LEFT")
        link.text:SetText(entry.label)
        link:SetWidth(link.text:GetUnboundedStringWidth() + 4)
        -- at the very bottom of the window (Benny), above the reload bar's place
        if prev then link:SetPoint("LEFT", prev, "RIGHT", 18, 0) else link:SetPoint("BOTTOMLEFT", 0, 4) end
        ns.SetScript(link, "OnEnter", "OnEnter Options.lua:3211", function(self) self.text:SetTextColor(unpack(UI.ACCENT)) end)
        ns.SetScript(link, "OnLeave", "OnLeave Options.lua:3212", function(self) self.text:SetTextColor(unpack(UI.MUTED)) end)
        ns.SetScript(link, "OnClick", "OnClick Options.lua:3213", function()
            if entry.action then entry.action() else SelectArea(area) end
        end)
        if entry.badge then
            local badge = CreateFrame("Frame", nil, link, "NewFeatureLabelTemplate")
            badge:SetScale(0.8)
            -- the label frame includes 20 px of glow on each side: UI.BetaGap puts the word itself 6 px after the text
            badge:SetPoint("LEFT", link.text, "RIGHT", UI.BetaGap(0.8), 0)
            -- room for "NEW" only while it shows (else a gap before the next link)
            local function Update()
                local shown = entry.badge() and true or false
                badge:SetShown(shown)
                link:SetWidth(link.text:GetUnboundedStringWidth() + 4 + (shown and 32 or 0))
            end
            Update()
            ns.HookScript(link, "OnShow", "OnShow Options.lua:3228", Update)
            ns.HookScript(link, "OnClick", "OnClick Options.lua:3229", function() ns.After("Timer Options.lua:3229", 0, Update) end)
        end
        prev = link
    end
    -- Discord invite, bottom right: a small card button; WoW can't open links, so a click opens a
    -- little panel above it with the address selected for Ctrl+C
    local DISCORD = "https://discord.gg/BPCQ7KKdjH"
    local discord = CreateFrame("Button", nil, start)
    discord:SetHeight(28)
    discord:SetPoint("BOTTOMRIGHT", 0, 0)
    UI.Card(discord)
    local lit = discord:CreateTexture(nil, "BACKGROUND", nil, 2)
    lit:SetAllPoints()
    lit:SetColorTexture(unpack(UI.HOVER))
    lit:Hide()
    local ring = ns.AddBorder(discord, true)
    for _, edge in ipairs(ring) do edge:SetVertexColor(unpack(UI.ACCENT)) edge:Hide() end
    local logo = UI.Icon(discord, "Discord", 15, UI.HEADING, true)
    logo:SetPoint("LEFT", 12, 0)
    local label = UI.Heading(discord, 12, "LEFT")
    label:SetPoint("LEFT", logo, "RIGHT", 7, 0)
    label:SetText("Discord")
    discord:SetWidth(12 + 15 + 7 + math.ceil(label:GetUnboundedStringWidth()) + 12)
    local function Hover(on)
        lit:SetShown(on)
        for _, edge in ipairs(ring) do edge:SetShown(on) end
        local color = on and UI.TEXT or UI.HEADING
        label:SetTextColor(unpack(color))
        logo:SetVertexColor(unpack(color))
    end

    local pop = CreateFrame("Frame", nil, start)
    pop:SetSize(300, 86)
    pop:SetPoint("BOTTOMRIGHT", discord, "TOPRIGHT", 0, 6)
    pop:SetFrameLevel(start:GetFrameLevel() + 40)
    UI.Card(pop)
    pop:Hide()
    local popTitle = UI.Text(pop, 12, "LEFT", UI.TEXT)
    popTitle:SetPoint("TOPLEFT", 12, -10)
    popTitle:SetText(L["Join the mUI Discord"])
    local copy = UI.EditBox(pop, 24)
    copy:SetPoint("TOPLEFT", 10, -30)
    copy:SetPoint("RIGHT", -10, 0)
    local copyHint = UI.Text(pop, 11, "LEFT", UI.MUTED)
    copyHint:SetPoint("TOPLEFT", copy, "BOTTOMLEFT", 2, -6)
    copyHint:SetText(L["Ctrl+C to copy, then paste it in your browser"])
    local popClose = UI.IconButton(pop, "Close", function() pop:Hide() end, 16)
    popClose:SetPoint("TOPRIGHT", -8, -8)
    local function Open()
        pop:Show()
        copy:SetText(DISCORD)
        copy:SetCursorPosition(0)
        copy:SetFocus()
        copy:HighlightText()
    end
    ns.SetScript(discord, "OnEnter", "OnEnter Options.lua:3284", function() Hover(true) end)
    ns.SetScript(discord, "OnLeave", "OnLeave Options.lua:3285", function() Hover(false) end)
    ns.SetScript(discord, "OnClick", "OnClick Options.lua:3286", function() if pop:IsShown() then pop:Hide() else Open() end end)
    -- typing can't change the address; Esc or a click elsewhere closes the panel
    ns.SetScript(copy, "OnTextChanged", "OnTextChanged Options.lua:3288", function(self, user)
        if user then self:SetText(DISCORD) self:HighlightText() end
    end)
    ns.HookScript(copy, "OnEditFocusLost", "OnEditFocusLost Options.lua:3291", function()
        if not (popClose:IsMouseOver() or discord:IsMouseOver()) then pop:Hide() end
    end)
    ns.HookScript(start, "OnHide", "OnHide Options.lua:3294", function() pop:Hide() end)
    -- the window fits the start page (areas scroll their content)
    local needed = 64 + y + 24 + 52 + 16
    window:SetHeight(math.min(math.max(HEIGHT, needed), UIParent:GetHeight() - 40))

    ns.SetScript(window, "OnShow", "OnShow Options.lua:3299", function()
        profileDrop:Refresh()
        layoutDrop:Refresh()
        local area = window.current and areaOf[window.current]
        if area then SelectArea(area, window.current) else ShowStart() end
        if window.WarmPages then window.WarmPages() end
    end)
    ns.SetScript(window, "OnHide", "OnHide Options.lua:3306", function()
        UI.CloseList()
        window.CloseConfirm()
    end)
    -- Blizzard's game menu and our settings never stay open together (#35): when the menu opens
    -- while the settings are up, the settings close. Polled in our own frame (no hook on the menu,
    -- that would run inside Blizzard's ShowUIPanel); only the moment the menu appears counts.
    local menuWatch = CreateFrame("Frame", nil, window)
    local menuWasShown
    ns.SetOnUpdate(menuWatch, "OnUpdate Options.lua:3315", function()
        local shown = GameMenuFrame and GameMenuFrame:IsShown() or false
        if shown and menuWasShown == false then window:Hide() end
        menuWasShown = shown
    end)
    ns.SetScript(menuWatch, "OnHide", "OnHide Options.lua:3320", function() menuWasShown = nil end)
    window:Hide()
end

-- In combat the window doesn't open (layout and frame changes would be blocked or taint): a chat
-- line, and it opens by itself once combat ends (one queued open, the last request wins).
-- If combat starts with the window open, it closes and comes back on the same page afterwards.
-- (Own REGEN events: at PLAYER_REGEN_DISABLED InCombatLockdown() can still be false.)
local pendingOpen
local function OpenAfterCombat(open, message)
    if not pendingOpen then ns.Print(message or L["mUI opens after combat."]) end
    pendingOpen = open
end
ns:On("PLAYER_REGEN_DISABLED", "Options.lua:CombatClose", function()
    if not (window and window:IsShown()) then return end
    local key = window.current
    window:Hide()
    OpenAfterCombat(function() ns.ShowSettings(key) end, L["mUI closes for combat and opens again afterwards."])
end)
ns:On("PLAYER_REGEN_ENABLED", "Options.lua:CombatOpen", function()
    local fn = pendingOpen
    pendingOpen = nil
    if fn then fn() end
end)

function ns.OpenSettings()
    if InCombatLockdown() and not (window and window:IsShown()) then
        return OpenAfterCombat(ns.OpenSettings)
    end
    if not window then CreateWindow() end
    window:SetShown(not window:IsShown())
end

-- Open settings, optionally on a specific page (e.g. "groupframes" from the group frames). A page of
-- a module that is switched off isn't there: the start page opens instead.
function ns.ShowSettings(key)
    if InCombatLockdown() and not (window and window:IsShown()) then
        return OpenAfterCombat(function() ns.ShowSettings(key) end)
    end
    if not window then CreateWindow() end
    window.current = key and areaOf[key] and key or nil
    if window:IsShown() then
        if window.current then SelectArea(areaOf[key], key) else ShowStart() end
    else
        window:Show()
    end
end
ns.OnCompartmentClick = ns.OpenSettings

-- Hide the window (e.g. before RP mode).
function ns.HideSettings()
    if window then window:Hide() end
end
