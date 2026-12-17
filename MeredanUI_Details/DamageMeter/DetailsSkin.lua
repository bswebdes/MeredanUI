-- Details! in the mUI look, through Details' own skin API (Details:InstallSkin, see Details'
-- functions/skins.lua): like mUI's own meter a dark plate in a deep shell behind title and rows,
-- Cinzel title, shaded class-coloured bars. Built on Details' "ElvUI Style II" values. Applied to every window once per
-- window (instance.skin) while the switch is on; afterwards Details' own options stay usable.
-- Window 1 sits where mUI's damage meter sits (top left, same width, 5 rows) and is locked - set on
-- every login, like mUI's fixed layouts.
-- Switch: ns.db.detailsStyle (Skins > Other addons, only while Details is active).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
-- integration: only while Details itself is loaded (OptionalDeps loads it first), else stay asleep
if not C_AddOns.IsAddOnLoaded("Details") then return end
ns.RegisterModule("Details") -- module MeredanUI_Details

-- Title font for the skin, registered at load: Details builds its window titles at startup through
-- LibSharedMedia, before our login code runs (registered later, every login fell back to LSM's default)
do
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    if LSM then LSM:Register(LSM.MediaType.FONT, "mUI Title", ns.FontFor("display")) end
end

local SKIN = "MeredanUI"
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function Styled() return ns.db and ns.db.detailsStyle ~= false end

local WIDTH = 335          -- as mUI's damage meter (DamageMeter/DamageMeter.lua)
local ROW, ROW_GAP = 20, 3
local ROWS_HEIGHT = 5 * ROW + 4 * ROW_GAP + 4 -- five rows
local SKIN_VERSION = 6     -- raise when the skin table changes: windows get it again
-- like mUI's own meter: no window or title background at all, bars on a faint dark background
local PANEL_ALPHA, TITLE_ALPHA, BAR_BG = 0, 0, { 0, 0, 0, 0.4 }
local TITLE = 20           -- Details' title bar sits above the window frame
local INNER = 8            -- plate around title and rows (like mUI's meter)
local SHADE = "MeredanUI Shade"

local function Place(instance)
    local frame = instance.baseframe
    if not frame or InCombatLockdown() then return end
    local margin = ns.Snap(ns.SCREEN_MARGIN)
    local out = ns.Snap(INNER) + ns.ShellReach(2) -- the plate's outer edge sits on the margin
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", ns.Screen, "TOPLEFT", margin + out, -(margin + TITLE + out))
    instance:SetSize(WIDTH, ROWS_HEIGHT) -- also saves the position in Details
    if instance.LockInstance and not instance.isLocked then instance:LockInstance(true) end
    if ns.PlaceToastHolder then ns.PlaceToastHolder() end
end

-- Plate in a deep shell behind title bar and rows, like mUI's own meter (DamageMeter.lua); it is a
-- child of the window, so Details' fading takes it along. Toasts follow the window (Toasts.lua).
local function Border(instance)
    local frame = instance and instance.baseframe
    if not frame or frame.muiHooked then return end
    frame.muiHooked = true
    local plate = CreateFrame("Frame", nil, frame)
    plate:SetPoint("TOPLEFT", -ns.Snap(INNER), ns.Snap(TITLE + INNER))
    plate:SetPoint("BOTTOMRIGHT", ns.Snap(INNER), -ns.Snap(INNER))
    plate:SetFrameLevel(math.max(frame:GetFrameLevel() - 1, 0))
    ns.UI.Box(plate, { unpack(ns.STYLE.panelColor) }, true) -- a copy: on-screen, not a window
    ns.AddDeepShell(plate, ns.Snap(2), { shadow = 12 })
    frame.muiPlate = plate
    local function Toasts() if ns.PlaceToastHolder then ns.PlaceToastHolder() end end
    ns.HookScript(frame, "OnShow", "OnShow DetailsSkin.lua:62", Toasts)
    ns.HookScript(frame, "OnHide", "OnHide DetailsSkin.lua:63", Toasts)
end

-- Window 1 while shown, with the top and right edge the toasts line up with (Toasts.lua)
function ns.DetailsMeterFrame()
    local Details = _G.Details
    local instance = Details and Details.GetInstance and Details:GetInstance(1)
    local frame = instance and instance.baseframe
    if not (frame and frame:IsVisible() and frame:GetTop()) then return end
    -- the outer edge of mUI's plate (with its shell) is what the toasts line up with (IDEA-001)
    local plate = frame.muiPlate
    if plate and plate:IsVisible() and plate:GetTop() then
        return frame, plate:GetTop() + ns.ShellReach(2), plate:GetRight() + ns.ShellReach(2)
    end
    return frame, frame:GetTop() + TITLE
end

local function SkinTable()
    local panel = ns.STYLE.panelColor
    local text = ns.UI.TEXT
    local title = ns.UI.TITLE or text
    return {
        file = [[Interface\AddOns\Details\images\skins\elvui_opaque.blp]],
        author = "MeredanUI",
        version = "1.0",
        site = "",
        desc = "Flat MeredanUI look.",
        no_cache = true,

        can_change_alpha_head = true,
        icon_anchor_main = { -4, -5 },
        icon_anchor_plugins = { -7, -13 },
        icon_plugins_size = { 19, 18 },
        micro_frames = { color = { text[1], text[2], text[3], 1 }, font = "mUI", size = 11, textymod = 1 },
        icon_point_anchor = { -35, -0.5 },
        left_corner_anchor = { -107, 0 },
        right_corner_anchor = { 96, 0 },
        icon_point_anchor_bottom = { -37, 12 },
        left_corner_anchor_bottom = { -107, 0 },
        right_corner_anchor_bottom = { 96, 0 },
        icon_on_top = true,
        icon_ignore_alpha = true,
        icon_titletext_position = { 2, 5 },

        instance_cprops = {
            menu_icons_alpha = 0.92,
            show_statusbar = false,
            color = { panel[1], panel[2], panel[3], TITLE_ALPHA },
            menu_anchor = { 17, 2, side = 2 },
            bg_r = panel[1], bg_g = panel[2], bg_b = panel[3], bg_alpha = PANEL_ALPHA,
            color_buttons = { 1, 1, 1, 1 },
            bars_sort_direction = 1,
            instance_button_anchor = { -27, 1 },
            row_info = {
                texts = {
                    [1] = { color = { byClass = false } },
                    [2] = { color = { byClass = false } },
                    [3] = { color = { byClass = false } },
                    [4] = { color = { byClass = false } },
                },
                textR_outline = false,
                textL_outline = false,
                textL_outline_small = true,
                textR_outline_small = true,
                use_spec_icons = true,
                textL_enable_custom_text = false,
                icon_file = "Interface\\AddOns\\Details\\images\\spec_icons_normal",
                texture_background_file = WHITE,
                start_after_icon = true,
                texture_highlight = "Interface\\FriendsFrame\\UI-FriendsList-Highlight",
                textR_enable_custom_text = false,
                textR_custom_text = "{data1} ({data2}, {data3}%)",
                percent_type = 1,
                fixed_text_color = { text[1], text[2], text[3], 1 },
                space = { right = -3, right_noborder = -3, left = 1, left_noborder = 1, between = ROW_GAP },
                texture = SHADE,
                texture_file = ns.MEDIA .. "BarShade",
                texture_background_class_color = false,
                fixed_texture_background_color = BAR_BG,
                font_face = "mUI",
                font_face_file = ns.DEFAULT_FONT,
                alpha = 1,
                backdrop = { enabled = false, size = 1, color = { 0, 0, 0, 1 }, texture = "Details BarBorder 1" },
                texture_background = ns.DEFAULT_TEXTURE,
                textL_custom_text = "{data1}. {data3}{data2}",
                no_icon = false,
                font_size = 12,
                height = ROW,
                texture_class_colors = true,
                textL_show_number = true,
                fixed_texture_color = { 0.86, 0.86, 0.86, 1 },
            },
            -- "Always Show Me": own row stays visible like mUI's pinned row
            following = { enabled = true, bar_color = { 1, 1, 1 }, text_color = { 1, 1, 1 } },
            bars_grow_direction = 1,
            menu_alpha = { enabled = false, onleave = 1, ignorebars = false, iconstoo = true, onenter = 1 },
            total_bar = { enabled = false, only_in_group = true, icon = "Interface\\ICONS\\INV_Sigil_Thorim", color = { 1, 1, 1 } },
            plugins_grow_direction = 1,
            strata = "LOW",
            show_sidebars = false,
            show_sidebars_need_resize_by = 1,
            hide_in_combat_alpha = 0,
            menu_icons = { true, true, true, true, true, false, space = -1, shadow = true },
            desaturated_menu = true,
            auto_hide_menu = { left = false, right = false },
            window_scale = 1.0,
            grab_on_top = false,
            menu_anchor_down = { 16, -2 },
            statusbar_info = { alpha = 1, overlay = { 1, 1, 1 } },
            hide_icon = true,
            micro_displays_side = 2,
            auto_current = true,
            toolbar_side = 1,
            backdrop_texture = "Details Ground",
            hide_in_combat = false,
            skin = SKIN,
            menu_icons_size = 0.85,
            wallpaper = { enabled = false, anchor = "all", alpha = 1, texture = WHITE, overlay = { 1, 1, 1, 1 },
                texcoord = { 0, 1, 0, 1 }, width = 266, height = 226 },
            stretch_button_side = 2, -- stretch handle at the bottom: grows downwards (no room above)
            attribute_text = {
                enabled = true, shadow = true, side = 1, enable_custom_text = false, custom_text = "{name}",
                text_face = "mUI Title", anchor = { -18, 5 }, text_color = { title[1], title[2], title[3], 1 }, text_size = 13,
            },
        },
    }
end

local installed = false
local function Install()
    local Details = _G.Details
    if installed or not (Details and Details.InstallSkin and Details.IsLoaded and Details.IsLoaded()) then return end
    installed = Details:InstallSkin(SKIN, SkinTable()) and true or false
    -- Details no longer calls a skin's callback: a window switched to our skin later (new window,
    -- Details' own options) gets its plate and shell here
    if installed and Details.ChangeSkin then
        -- windows inherit ChangeSkin from Details through their metatable
        ns.Hook("DetailsSkin.lua", Details, "ChangeSkin", function(instance, name)
            if name == SKIN and instance.baseframe then Border(instance) end
        end)
    end
end

-- Every open window gets the skin once; a window already on it just gets its border back
function ns.ApplyDetailsStyle()
    local Details = _G.Details
    if not (Details and Details.GetInstance) then return end
    Install()
    if not installed then return end
    for id = 1, (Details.GetNumInstances and Details:GetNumInstances() or 10) do
        local instance = Details:GetInstance(id)
        if instance and instance.baseframe then
            local outdated = (ns.char.detailsSkin or 0) < SKIN_VERSION
            if Styled() and (instance.skin ~= SKIN or outdated) then
                -- ChangeSkin to the skin a window already has only refreshes and skips the skin's
                -- values: an outdated window goes through another skin first
                if instance.skin == SKIN then instance:ChangeSkin("Minimalistic") end
                instance:ChangeSkin(SKIN)
            elseif not Styled() and instance.skin == SKIN then
                instance:ChangeSkin("Minimalistic")
            end
            if instance.skin == SKIN then
                Border(instance)
                if id == 1 then Place(instance) end
                -- mUI's "Hide out of combat" (damageMeterFade) is done by mUI itself (FadeDriver below),
                -- like its own meter: Details' rule 2 ("while out of combat") hid the window at once
                -- and the mouse couldn't bring it back. Only while the Combat module (and with it the
                -- switch) is there; else Details' own rule stays.
                local rule = instance.hide_on_context and instance.hide_on_context[2]
                if rule and ns.ModuleLoaded("Combat") and rule.enabled then
                    rule.enabled = false
                    if instance.AdjustAlphaByContext then instance:AdjustAlphaByContext() end
                end
            end
        end
    end
    if Styled() and (ns.char.detailsProfile or 0) < 1 then
        -- mUI profile, once per character (Details' own options; changeable afterwards):
        -- erase old data automatically instead of asking, no tutorial tips, no minimap button
        -- (Details sits in the minimap's addon menu). Numbers are short already (Details default).
        ns.char.detailsProfile = 1
        Details.segments_auto_erase = 3
        if Details.streamer_config then Details.streamer_config.no_helptips = true end
        if Details.minimap then Details.minimap.hide = true end
    end
    if Styled() then
        ns.char.detailsSkin = SKIN_VERSION
        -- Details' menus (window title clicks) and tooltips in the mUI font
        if Details.font_faces then Details.font_faces.menus = "mUI" end
        if Details.tooltip then
            Details.tooltip.fontface = "mUI"
            -- tooltip right of the window instead of over it (top-left corner, the window holds the
            -- screen corner): its top left at the hovered row's top right, past mUI's plate and shell
            local tip = Details.tooltip
            tip.anchored_to = 1
            tip.anchor_point, tip.anchor_relative = "topleft", "topright"
            tip.anchor_offset = { ns.Snap(INNER) + ns.ShellReach(2) + 8, 0 }
        end
    end
end

-- Out of combat like mUI's own meter (Combat/DamageMeter.lua): stays 30 s after combat, then fades
-- out softly; the mouse over the window brings it back. Alpha only (no Hide), so the mouse still
-- finds it. Details turns its mouse wheel on only while the mouse is over the window, so an
-- invisible window doesn't swallow the camera zoom.
local LINGER, FADE_SPEED = 30, 4
local combatEnd = 0
local function FadeOn()
    return Styled() and ns.ModuleLoaded("Combat") and ns.db.damageMeterFade ~= false
end
local function Parts(instance)
    return instance.baseframe, instance.rowframe, instance.windowSwitchButton
end
local driver = CreateFrame("Frame")
local wantElapsed = 1
ns.SetOnUpdate(driver, "OnUpdate DetailsSkin.lua:fade", function(_, delta)
    local Details = _G.Details
    if not (Details and Details.GetInstance) then return end
    wantElapsed = wantElapsed + delta
    local check = wantElapsed >= 0.1
    if check then wantElapsed = 0 end
    for id = 1, (Details.GetNumInstances and Details:GetNumInstances() or 1) do
        local instance = Details:GetInstance(id)
        local base, rows = instance and instance.baseframe, instance and instance.rowframe
        if base and rows and instance.skin == SKIN and base:IsShown() then
            if check then
                instance.muiWant = 1
                if FadeOn() and not UnitAffectingCombat("player") and GetTime() - combatEnd > LINGER
                    and not base:IsMouseOver() and not rows:IsMouseOver() and not instance.is_interacting then
                    instance.muiWant = 0
                end
            end
            local target, alpha = instance.muiWant or 1, base:GetAlpha()
            if alpha ~= target then
                alpha = target > alpha and math.min(target, alpha + delta * FADE_SPEED) or math.max(target, alpha - delta * FADE_SPEED)
                for _, part in ipairs({ Parts(instance) }) do part:SetAlpha(alpha) end
            end
        end
    end
end)
ns:On("PLAYER_REGEN_ENABLED", "DetailsSkin.lua:combat", function() combatEnd = GetTime() end)

ns:On("PLAYER_LOGIN", "DetailsSkin.lua:305", function()
    if not C_AddOns.IsAddOnLoaded("Details") then return end
    -- Details finishes loading its windows a moment after login
    local tries = 0
    local function Try()
        tries = tries + 1
        local Details = _G.Details
        if Details and Details.IsLoaded and Details.IsLoaded() then
            ns.ApplyDetailsStyle()
        elseif tries < 20 then
            ns.After("Timer DetailsSkin.lua:315", 1, Try)
        end
    end
    ns.After("Timer DetailsSkin.lua:318", 1, Try)
end)
