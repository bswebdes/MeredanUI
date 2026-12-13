-- BigWigs in the mUI look - through BigWigs' own means: a bar style "MeredanUI" registered with
-- BigWigsAPI:RegisterBarStyle (see BigWigs_Plugins/BarStyles.lua, wiki "Custom Bar Styles") and
-- the Bars/Messages plugin profile values (texture, font, sizes, positions). Same spots as the DBM
-- look (BossMods/DBMSkin.lua): bars above the player's buff row, exactly as wide as the player
-- frame, growing up; big bars top centre.
-- Profile values set once per character (ns.char.bigwigsProfile); switch ns.db.bigwigsStyle.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local BigWigs, BigWigsAPI -- globals of BigWigs, read when needed

local STYLE, PROFILE_VERSION = "MeredanUI", 7
local BAR_HEIGHT, HUGE_WIDTH, HUGE_HEIGHT = 22, 260, 26
local ICON_GAP, ABOVE_GAP = 8, 16 -- icon gap clear of the bar shell and the icon frame
-- Spots Benny dragged in BigWigs (2026-11-10, 1920x1080): messages from 122 px below the top
-- (where Blizzard's error text starts), big bars from 269 px below the top, boss auras on you to
-- the right of the big bars (same height, growing right), countdown numbers 175 px below the top
local MESSAGES_TOP, BIG_TOP = 122, 269
local AURAS_X, AURAS_TOP, COUNTDOWN_TOP = 168, 268, 175

local function Styled() return ns.db and ns.db.bigwigsStyle ~= false end

-- Bar style (rune look): shaded bar in a thin deep shell, icon in an item frame, texts inside.
-- Bars are pooled and may switch styles: our extra regions are made once and shown/hidden.
local function Backdrop()
    local px = ns.PixelSize()
    return { bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = px,
        insets = { left = 0, right = 0, top = 0, bottom = 0 } }
end

local function RemoveStyle(bar)
    bar.muiFit = nil
    bar.candyBarBackdrop:Hide()
    bar.candyBarIconFrameBackdrop:Hide()
    if bar.muiShell then bar.muiShell:Hide() end
    if bar.muiIconHolder then bar.muiIconHolder:Hide() end
    local statusbar = bar.candyBarBar
    for _, text in ipairs({ bar.candyBarLabel, bar.candyBarDuration }) do
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", statusbar, "TOPLEFT", 2, 0)
        text:SetPoint("BOTTOMRIGHT", statusbar, "BOTTOMRIGHT", -2, 0)
    end
end

local function ApplyStyle(bar)
    local height = bar:GetHeight()
    local statusbar = bar.candyBarBar
    local panel = ns.STYLE.panelColor
    local backdrop = Backdrop()

    local bd = bar.candyBarBackdrop
    if bd.SetToDefaults then
        bd:SetToDefaults()
        bd:SetFrameLevel(0)
    end
    bd:ClearAllPoints()
    bd:SetBackdrop(backdrop)
    bd:SetBackdropColor(panel[1], panel[2], panel[3], 0.9)
    bd:SetBackdropBorderColor(0, 0, 0, 0) -- the shell frames the bar

    local reApplyIcon
    local iconFrame, iconBd = bar.candyBarIconFrame, bar.candyBarIconFrameBackdrop
    if iconFrame.IsAnchoringSecret and iconFrame:IsAnchoringSecret() then
        reApplyIcon = bar:GetIcon()
        iconFrame:SetToDefaults()
        iconBd:SetToDefaults()
        iconBd:SetFrameLevel(0)
    end
    iconFrame:ClearAllPoints()
    iconBd:ClearAllPoints()
    statusbar:ClearAllPoints()
    -- icon in an item frame: the holder takes the icon's spot, the icon sits inside it
    local holder = bar.muiIconHolder
    if not holder then
        holder = CreateFrame("Frame", nil, bar)
        ns.AddItemFrame(holder, nil, 2)
        bar.muiIconHolder = holder
    end
    holder:ClearAllPoints()
    -- top and bottom on the bar (plus its shell), square: always the bar's real height, also when
    -- BigWigs resizes it (emphasized bars); the statusbar keeps the full bar height
    -- the icon frame's light edge lines up with the shell's lit edge (the shell's outer black line
    -- lies one pixel further out), so icon and bar look exactly as tall
    local reach = ns.ThinShellReach() - ns.PixelSize()
    local right = bar:GetIconPosition() == "RIGHT"
    local function Fit(h)
        local iconSize = h + 2 * reach
        holder:SetWidth(iconSize)
        local offset = bar:IsIconVisible() and (iconSize + ICON_GAP) or 0
        statusbar:ClearAllPoints()
        statusbar:SetPoint("TOPLEFT", bar, "TOPLEFT", right and 0 or offset, 0)
        statusbar:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", right and -offset or 0, 0)
    end
    bar.muiFit = Fit
    if not holder.muiSized then
        holder.muiSized = true
        ns.HookScript(bar, "OnSizeChanged", "OnSizeChanged BigWigsSkin.lua:96", function(self, _, h) if self.muiFit then self.muiFit(h) end end)
    end
    holder:SetFrameLevel(bar:GetFrameLevel() + 2)
    if right then
        holder:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, reach)
        holder:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, -reach)
    else
        holder:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, reach)
        holder:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, -reach)
    end
    Fit(height)
    ns.InsetItemIcon(holder, iconFrame, nil, 2)
    holder:SetShown(bar:IsIconVisible())
    if not bar.muiShell then
        local _, shell = ns.AddDeepShell(statusbar, ns.Snap(1), { shadow = 6, parent = bar })
        bar.muiShell = shell
    end
    bar.muiShell:Show()
    -- frame one pixel outside the bar so the fill doesn't cover the border; dark mUI field behind
    local px = ns.PixelSize()
    bd:SetPoint("TOPLEFT", statusbar, "TOPLEFT", -px, px)
    bd:SetPoint("BOTTOMRIGHT", statusbar, "BOTTOMRIGHT", px, -px)
    bd:Show()
    if bar.candyBarBackground then
        bar.candyBarBackground:SetTexture("Interface\\Buttons\\WHITE8X8")
        bar.candyBarBackground:SetVertexColor(panel[1], panel[2], panel[3], 0.9)
    end

    iconBd:Hide() -- the item frame replaces BigWigs' icon border
    if reApplyIcon then iconFrame:SetTexture(reApplyIcon) end
    if iconFrame.SetTexCoord then iconFrame:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

    bar.candyBarLabel:ClearAllPoints()
    bar.candyBarLabel:SetPoint("LEFT", statusbar, "LEFT", 4, 0)
    bar.candyBarLabel:SetPoint("RIGHT", bar.candyBarDuration, "LEFT", -4, 0)
    bar.candyBarDuration:ClearAllPoints()
    bar.candyBarDuration:SetPoint("RIGHT", statusbar, "RIGHT", -4, 0)
end

local registered = false
local function RegisterStyle()
    BigWigsAPI = _G.BigWigsAPI
    if registered or not (BigWigsAPI and BigWigsAPI.RegisterBarStyle) then return end
    registered = true
    BigWigsAPI:RegisterBarStyle(STYLE, {
        apiVersion = 1,
        version = 3,
        barHeight = BAR_HEIGHT,
        fontSizeNormal = 12,
        fontSizeEmphasized = 13,
        -- no GetSpacing: BigWigs then uses the profile's spacing between bars
        ApplyStyle = ApplyStyle,
        BarStopped = RemoveStyle,
        GetStyleName = function() return "MeredanUI" end,
    })
end

-- Profile values: same spots as the DBM look
local function Positions(profile)
    local player = ns.frames and ns.frames.player
    if player and player:GetLeft() then
        local S = player.Sizes or {}
        local above = (S.aurasAbove or 20) + (S.buff or 30) + ns.Snap(ABOVE_GAP)
        profile.normalWidth = math.floor(player:GetWidth() + 0.5)
        profile.normalPosition = { "BOTTOMLEFT", "BOTTOMLEFT", player:GetLeft(), player:GetTop() + above, "UIParent" }
    end
    -- big bars growing down from BIG_TOP; BigWigs' messages above them (Messages profile below)
    profile.expPosition = { "TOP", "TOP", 0, -BIG_TOP, "UIParent" }
end

function ns.ApplyBigWigsProfile(force)
    BigWigs = _G.BigWigs
    if not Styled() or InCombatLockdown() or not BigWigs then return end
    if not force and (ns.char.bigwigsProfile or 0) >= PROFILE_VERSION then return end
    -- BigWigs:GetPlugin only hands out a few functions: read the plugin settings from BigWigs'
    -- database namespace instead ("BigWigs_Plugins_<name>", BigWigs_Core/Core.lua NewPlugin)
    local root = _G.BigWigsLoader and _G.BigWigsLoader.db
    local function Profile(name)
        local db = root and root.GetNamespace and root:GetNamespace("BigWigs_Plugins_" .. name, true)
        return db and db.profile
    end
    local profile = Profile("Bars")
    if not profile then return end
    ns.char.bigwigsProfile = PROFILE_VERSION
    profile.barStyle = STYLE
    profile.texture = ns.SHADE_TEXTURE or ns.DEFAULT_TEXTURE
    profile.fontName, profile.fontSize, profile.fontSizeEmph, profile.outline = "mUI", 12, 13, "OUTLINE"
    profile.normalHeight, profile.expWidth, profile.expHeight = BAR_HEIGHT, HUGE_WIDTH, HUGE_HEIGHT
    profile.growup, profile.emphasizeGrowup = true, false
    profile.icon, profile.iconPosition, profile.spacing = true, "LEFT", 12 -- two thin shells plus a gap
    Positions(profile)
    local mp = Profile("Messages")
    local ap = Profile("Auras")
    if ap then
        ap.player = ap.player or {}
        local player = ap.player
        player.anchorPoint, player.anchorRelPoint = "TOP", "TOP"
        player.anchorXOffset, player.anchorYOffset, player.growthDirection = AURAS_X, -AURAS_TOP, "RIGHT"
    end
    local cp = Profile("Countdown")
    if cp then cp.position = { "TOP", "TOP", -12, -COUNTDOWN_TOP } end
    if mp then
        mp.fontName, mp.emphFontName = "mUI", "mUI"
        mp.normalPosition = { "TOP", "TOP", 0, -MESSAGES_TOP }
        mp.growUpwards = false
    end
    -- let the plugins re-read their profile, the way BigWigs' own profile import does it
    if BigWigs.SendMessage then BigWigs:SendMessage("BigWigs_ProfileUpdate") end
end

-- The bars above the player frame follow it (the profile is written once, the player frame moves
-- with the layout): only the normal bar spot and width
local function FollowPlayer()
    BigWigs = _G.BigWigs
    if not Styled() or InCombatLockdown() or not BigWigs or (ns.char.bigwigsProfile or 0) == 0 then return end
    local root = _G.BigWigsLoader and _G.BigWigsLoader.db
    local db = root and root.GetNamespace and root:GetNamespace("BigWigs_Plugins_Bars", true)
    local profile = db and db.profile
    if not profile then return end -- plugins not loaded yet (BigWigs loads them on demand)
    local old = profile.normalPosition and table.concat(profile.normalPosition, ",")
    Positions(profile)
    if profile.normalPosition and table.concat(profile.normalPosition, ",") ~= old and BigWigs.SendMessage then
        BigWigs:SendMessage("BigWigs_ProfileUpdate")
    end
    return true
end
ns.OnLayout(function() ns.After("Timer BigWigsSkin.lua:FollowPlayer", 0.5, FollowPlayer) end)

-- BigWigs loads its plugins on demand (in instances or with /bw): style and profile then
ns:On("ADDON_LOADED", "BigWigsSkin.lua:225", function(_, name)
    if name == "BigWigs" or name == "BigWigs_Core" then RegisterStyle() end
    if name == "BigWigs_Plugins" then
        RegisterStyle()
        -- plugins register their settings a moment later: try a few times
        local tries = 0
        local function Try()
            tries = tries + 1
            if (ns.char.bigwigsProfile or 0) >= PROFILE_VERSION or tries > 10 then return end
            ns.ApplyBigWigsProfile()
            ns.After("Timer BigWigsSkin.lua:235", 1, Try)
        end
        ns.After("Timer BigWigsSkin.lua:237", 0, Try)
        -- the bar spot: the layout ran before the plugins existed, so follow the player frame now
        local follows = 0
        local function Follow()
            follows = follows + 1
            if FollowPlayer() or follows > 10 then return end
            ns.After("Timer BigWigsSkin.lua:Follow", 1, Follow)
        end
        ns.After("Timer BigWigsSkin.lua:Follow", 1, Follow)
    end
end)
ns:On("PLAYER_LOGIN", "BigWigsSkin.lua:248", function()
    RegisterStyle()
    if C_AddOns.IsAddOnLoaded("BigWigs_Plugins") then ns.After("Timer BigWigsSkin.lua:250", 2, function() ns.ApplyBigWigsProfile() end) end
end)
