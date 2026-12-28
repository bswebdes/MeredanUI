-- Glass-style chat (inspired by "ls: Glass"): no box, shadowed text over the game world;
-- older messages fade and return on mouseover. Bottom left at the screen margin.
-- Features modeled after Prat3.
--
--   General  Combat Log                 [Copy]   <- tabs in channel color, copy on hover
--   12:04 [G] Koratal: Hi!
--   12:05 [1] Trader: selling ... https://...    <- clickable links (copy)
--   [ flat edit box, only while typing ]
--
-- Blizzard's background, borders, side buttons and tab/edit box art are removed; the windows
-- themselves (tabs, docking, scrolling) stay Blizzard's. Protected messages (Midnight chat
-- lockdown) are never modified.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

-- Main chat size per step (setting chatSize). Width is still capped by the free space on small
-- screens (never into the extra bar); height grows upwards, windows anchored to the chat follow.
local CHAT_SIZES = { small = { 380, 120 }, medium = { 440, 160 }, large = { 520, 260 } }
ns.CHAT_SIZE_MEDIUM = CHAT_SIZES.medium -- upper limit of the second chat window (Chat/SecondChat.lua)
local TAB_HEIGHT = 22
local TAB_GAP = 10 -- space between tabs and first chat line (Blizzard: 3)
local EDIT_HEIGHT = 22
-- room the input line takes above the chat tabs (the whisper window sits above it)
function ns.ChatEditBoxSpace() return ns.Snap(4) + ns.Snap(EDIT_HEIGHT) + 2 * (ns.Snap(2) + 2 * ns.PixelSize()) end
local FADE_SECONDS = 3
local TABS_LINGER = 1.5        -- tabs stay this long after the mouse leaves, then fade
local GLASS_FADE = 0.3         -- tab fade in/out (seconds)
local SLIDE_SECONDS = 0.18     -- new line slides in from below
local CHANNEL_GAP = 6          -- extra gap when the next message is from another channel

local hidden = CreateFrame("Frame")
hidden:Hide()

local function Kill(region)
    if region then region:SetParent(hidden) end
end

-- Clear all textures of a frame (font strings stay)
local function ClearTextures(frame)
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:IsObjectType("Texture") then region:SetTexture(nil) end
    end
end

local function ChatFrames()
    local frames = {}
    for _, name in ipairs(CHAT_FRAMES or {}) do
        local frame = _G[name]
        if frame then frames[#frames + 1] = frame end
    end
    return frames
end

-- Strip color/link/texture codes (for copying)
local function PlainText(text)
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", "")
        :gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|K.-|k", L["(protected)"]):gsub("|n", " ")
    -- Escape remaining pipes - a single unknown code would blank the whole edit box
    return (text:gsub("|", "||"))
end

-- Copy window: text to select and copy (Ctrl+C) ------------------------------------------

local copyWindow

local function ShowCopyWindow(title, text)
    local UI = ns.UI
    if not copyWindow then
        copyWindow = CreateFrame("Frame", "MeredanUIChatCopy", UIParent)
        copyWindow:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window (its rows have high frame levels)
        copyWindow:SetClampedToScreen(true)
        copyWindow:EnableMouse(true)
        copyWindow:SetMovable(true)
        copyWindow:RegisterForDrag("LeftButton")
        ns.SetScript(copyWindow, "OnDragStart", "OnDragStart ChatStyle.lua:76", copyWindow.StartMoving)
        ns.SetScript(copyWindow, "OnDragStop", "OnDragStop ChatStyle.lua:77", copyWindow.StopMovingOrSizing)
        UI.Box(copyWindow, ns.STYLE.panelColor, true)
        ns.RuneFrame(copyWindow)
        tinsert(UISpecialFrames, "MeredanUIChatCopy")
        copyWindow.title = UI.Title(copyWindow, 14, "LEFT")
        copyWindow.title:SetPoint("TOPLEFT", 12, -10)
        UI.IconButton(copyWindow, "Close", function() copyWindow:Hide() end, 22):SetPoint("TOPRIGHT", -8, -8)
        copyWindow.hint = UI.Text(copyWindow, 11, "LEFT", UI.MUTED)
        copyWindow.hint:SetPoint("TOPLEFT", copyWindow.title, "BOTTOMLEFT", 0, -4)

        local scroll = UI.ScrollArea(copyWindow)
        scroll:SetPoint("TOPLEFT", 12, -50)
        scroll:SetPoint("BOTTOMRIGHT", -22, 12)
        local box = CreateFrame("EditBox", nil, scroll.child)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFont(ns.STYLE.font, ns.FontPx(12), "")
        box:SetTextColor(unpack(UI.TEXT))
        box:SetPoint("TOPLEFT")
        ns.SetScript(box, "OnEscapePressed", "OnEscapePressed ChatStyle.lua:96", function() copyWindow:Hide() end)
        -- On the first open the text can still grow after it was measured. Fit one frame later:
        -- resizing the area during the layout leaves the box blank (#228)
        local waiting
        ns.SetScript(box, "OnSizeChanged", "OnSizeChanged ChatStyle.lua:100", function()
            if waiting then return end
            waiting = true
            ns.After("Timer ChatStyle.lua:103", 0, function()
                waiting = false
                local atEnd = scroll:GetVerticalScroll() >= scroll.child:GetHeight() - scroll:GetHeight() - 1
                scroll:SetContentHeight(box:GetHeight())
                if atEnd then scroll:ScrollTo(box:GetHeight()) end
            end)
        end)
        copyWindow.box, copyWindow.scroll = box, scroll
    end
    local window, box = copyWindow, copyWindow.box
    window:SetSize(620, 420)
    window:ClearAllPoints()
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    window.title:SetText(title)
    window.hint:SetText(L["Select with Ctrl+A, copy with Ctrl+C."])
    window:Show()
    -- Width from the window size (the scroll child is still 0 wide on first open)
    box:SetWidth(window:GetWidth() - 34)
    box:SetMaxLetters(0)
    box:SetText(text)
    box:SetFocus()
    box:HighlightText()
    ns.After("Timer ChatStyle.lua:125", 0, function() -- text height is only known after layout
        window.scroll:SetContentHeight(box:GetHeight())
        window.scroll:SetVerticalScroll(math.max(box:GetHeight() - window.scroll:GetHeight(), 0))
    end)
end
ns.ShowCopyWindow = ShowCopyWindow -- also the developer tools' report (Dev/Page.lua)

-- Small window for a clicked link: URL highlighted in a flat edit box, sized to fit;
-- Ctrl+C copies, Enter/Escape closes.
local linkWindow

local function ShowLinkWindow(url)
    local UI = ns.UI
    if not linkWindow then
        linkWindow = CreateFrame("Frame", "MeredanUIChatLink", UIParent)
        linkWindow:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window
        linkWindow:SetClampedToScreen(true)
        linkWindow:EnableMouse(true)
        linkWindow:SetMovable(true)
        linkWindow:RegisterForDrag("LeftButton")
        ns.SetScript(linkWindow, "OnDragStart", "OnDragStart ChatStyle.lua:145", linkWindow.StartMoving)
        ns.SetScript(linkWindow, "OnDragStop", "OnDragStop ChatStyle.lua:146", linkWindow.StopMovingOrSizing)
        UI.Box(linkWindow, ns.STYLE.panelColor, true)
        ns.RuneFrame(linkWindow, { small = true })
        tinsert(UISpecialFrames, "MeredanUIChatLink")
        local title = UI.Title(linkWindow, 14, "LEFT")
        title:SetPoint("TOPLEFT", 14, -12)
        title:SetText(L["Copy link"])
        UI.IconButton(linkWindow, "Close", function() linkWindow:Hide() end, 22):SetPoint("TOPRIGHT", -8, -8)
        local box = UI.EditBox(linkWindow, 28)
        box:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
        box:SetPoint("RIGHT", linkWindow, "RIGHT", -14, 0)
        ns.SetScript(box, "OnEscapePressed", "OnEscapePressed ChatStyle.lua:157", function() linkWindow:Hide() end)
        ns.SetScript(box, "OnEnterPressed", "OnEnterPressed ChatStyle.lua:158", function() linkWindow:Hide() end)
        local hint = UI.Text(linkWindow, 11, "LEFT", UI.MUTED)
        hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -8)
        hint:SetText(L["Ctrl+C copies, Enter closes."])
        local measure = UI.Text(linkWindow, 12, "LEFT")
        measure:Hide()
        linkWindow.box, linkWindow.measure = box, measure
    end
    local window, box = linkWindow, linkWindow.box
    window.measure:SetText(url)
    -- Width: text + box insets (2x8) + window padding (2x14) + room for the cursor
    local width = math.max(math.min(window.measure:GetStringWidth() + 16 + 28 + 10, 640), 260)
    window:SetSize(ns.Snap(width), ns.Snap(98))
    window:ClearAllPoints()
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    window:Show()
    box:SetMaxLetters(0)
    box:SetText(url)
    box:SetCursorPosition(0)
    box:SetFocus()
    box:HighlightText()
end
ns.ShowLinkWindow = ShowLinkWindow -- also used by the quest tracker (Wowhead link)

-- Copy the history of the given chat frame: the newest 128 readable messages (the chat keeps 1000,
-- but the copy box showed nothing with that much text)
local COPY_MESSAGES = 128
local function CopyChat(frame)
    local picked = {}
    for i = frame:GetNumMessages(), 1, -1 do
        local text = frame:GetMessageInfo(i)
        if text and not issecretvalue(text) then picked[#picked + 1] = PlainText(text) end
        if #picked >= COPY_MESSAGES then break end
    end
    local lines = {}
    for k = #picked, 1, -1 do lines[#lines + 1] = picked[k] end
    ShowCopyWindow(L["Chat history"] .. " – " .. (frame.name or ""), table.concat(lines, "\n"))
end

-- Clickable URLs -----------------------------------------------------------------------

-- Each run of URL characters (no pipe, so never inside Blizzard's link/color codes) is linked
-- if it starts with http(s):// or www. - single pass, so a "www." inside an https URL is
-- not linked twice.
local URL_RUN = "[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+"

-- Custom link type "muiurl": Blizzard's LinkUtil calls our handler for it
local URL_LINK = "muiurl"

local function LinkURLs(text)
    return (text:gsub(URL_RUN, function(run)
        if not (run:match("^https?://%w") or run:match("^www%.[%w%-]+%.")) then return nil end
        local url = run:gsub("[%.,;:%)]+$", "") -- trailing punctuation is not part of the URL
        local rest = run:sub(#url + 1)
        return ((ns.UI.ACCENT_HEX .. "|H%s:%s|h[%s]|h|r%s")):format(URL_LINK, url, url, rest)
    end))
end

-- Click on one of our links opens the link window. Since 12.1.5 SetItemRef fires no event and
-- unknown links end up in ItemRefTooltip, so a registered handler catches them first.
if LinkUtil and LinkUtil.RegisterLinkHandler and not LinkUtil.IsLinkHandlerRegistered(URL_LINK) then
    LinkUtil.RegisterLinkHandler(URL_LINK, function(_, _, linkData)
        if linkData.options and linkData.options ~= "" then ShowLinkWindow(linkData.options) end
        return LinkProcessorResponse.Handled
    end)
end

-- Short channel names --------------------------------------------------------------------

local SHORT = {
    GUILD = "G", OFFICER = "O", PARTY = "P", PARTY_LEADER = "P", RAID = "R", RAID_LEADER = "R",
    RAID_WARNING = "RW", INSTANCE_CHAT = "I", INSTANCE_CHAT_LEADER = "I",
}

local function ShortenChannels(text)
    return (text:gsub("|Hchannel:([^|]-)|h%[(.-)%]|h", function(link, name)
        local kind = link:match("^(%u[%u_]*)")
        local short = SHORT[kind]
        if not short then
            short = name:match("^(%d+)%.") or name:match("^(%d+)") -- "1. General - Zone" -> 1
        end
        if not short then return nil end -- unknown: leave unchanged
        return ("|Hchannel:%s|h[%s]|h"):format(link, short)
    end))
end

-- Wrap the chat frames' AddMessage; only readable (non-secret) text is touched.
-- History survives /reload and logout (like Prat): last lines per character and chat frame
-- are saved and restored on login. Protected lines never. Whisper tabs neither: Blizzard gives their
-- frame names (ChatFrame11 and up) to whoever whispers next, so the lines would show under another name.
local HISTORY_LINES = 200
local CHAT_MAX_LINES = 1000 -- messages each chat frame keeps (Blizzard: 128)
local FlashTab, OnNewMessage, LayoutLines -- defined below

local function RecordLine(frame, text, r, g, b)
    if frame.isTemporary then return end
    local history = ns.char.chatHistory
    if not history then
        history = {}
        ns.char.chatHistory = history
    end
    local lines = history[frame:GetName()]
    if not lines then
        lines = {}
        history[frame:GetName()] = lines
    end
    lines[#lines + 1] = { text, r, g, b }
    if #lines > HISTORY_LINES then table.remove(lines, 1) end
end

-- Older versions saved whisper tabs too
local function DropWhisperTabHistory()
    local history = ns.char.chatHistory
    if not history then return end
    for name in pairs(history) do
        local id = tonumber(name:match("^ChatFrame(%d+)$"))
        if id and id > Constants.ChatFrameConstants.MaxChatWindows then history[name] = nil end
    end
end

-- Blizzard's recent allies icon behind a name has y offset 0 (too high) and touches the colon:
-- level with the text like our own icons (y -3), sized with the chat font, a space behind it
local function LowerAllyIcon(text)
    return (text:gsub("|A:friendslist%-recentallies%-yellow:[^|]*|a(.?)", function(after)
        local size = math.floor(ns.ChatFontSize() * 0.8 + 0.5)
        return CreateAtlasMarkup("friendslist-recentallies-yellow", size, size, 0, -3) .. (after == " " and "" or " ") .. after
    end))
end

local function RestoreHistory(frame)
    local lines = ns.char.chatHistory and ns.char.chatHistory[frame:GetName()]
    if not (lines and frame.muiOriginalAddMessage) then return end
    for _, line in ipairs(lines) do
        -- Upgrade links from older versions (addon:MeredanUI:url:...) to the new type
        local text = line[1]:gsub("|Haddon:MeredanUI:url:", "|H" .. URL_LINK .. ":")
        text = LowerAllyIcon(text) -- lines saved before the icon was moved
        frame.muiOriginalAddMessage(frame, text, line[2], line[3], line[4])
    end
end

-- New conversation message in an unselected tab: pulse the label (Midnight only flashes
-- for whispers). Loot, trade, system and combat log don't trigger it - see CONVERSATION.
FlashTab = function(frame)
    local tab = frame and _G[frame:GetName() .. "Tab"]
    if tab and tab.muiFlash and frame ~= SELECTED_CHAT_FRAME and not tab.muiFlash:IsPlaying() then
        tab.muiFlash:Play()
    end
end

-- Coins in money lines ("You gained: 6 [silver] 40 [copper]") sit too high next to the mUI font:
-- Blizzard's COPPER/SILVER/GOLD_AMOUNT_TEXTURE use y offset 0, move them down to the text
local function LowerCoins(text)
    return (text:gsub("(|T[Ii]nterface[\\/][Mm]oney[Ff]rame[\\/]UI%-%a+Icon:%d+:%d+:%-?%d+:)%-?%d+|t", "%1-3|t"))
end

local function WrapAddMessage(frame)
    local original = frame.AddMessage
    frame.muiOriginalAddMessage = original
    frame.AddMessage = function(self, text, r, g, b, ...)
        if type(text) == "string" and not issecretvalue(text) then
            if ns.db.chatShortChannels ~= false then text = ShortenChannels(text) end
            if ns.ChatClassIcons then text = ns.ChatClassIcons(text) end
            if ns.ChatLevels then text = ns.ChatLevels(text) end
            text = LinkURLs(text)
            text = LowerCoins(text)
            text = LowerAllyIcon(text)
            if ns.ChatRoleAtlas then text = ns.ChatRoleAtlas(text) end
            if not issecretvalue(r) then RecordLine(self, text, r, g, b) end
        end
        original(self, text, r, g, b, ...)
        OnNewMessage(self)
    end
end

-- Timestamps: Blizzard's own (plain "12:04"), toggled in the MUI settings
function ns.ApplyChatTimestamps()
    local stamp = ns.Use24hClock() and "%H:%M " or "%I:%M %p "
    ns.LookCVar("showTimestamps", ns.db.chatTimestamps and stamp or "none")
end

-- Look -----------------------------------------------------------------------------------------

local anchor -- invisible frame around chat + tabs (edit box anchor, hover detection)
local HookCombatLog, ApplyEditBoxFont -- defined below
local copyButtons = {} -- main chat + second chat window (Chat/SecondChat.lua)

-- Tab text colored by what the window shows: guild green, trade in its channel color, loot
-- in loot color, combat log grey. Detected by content, not by name.
local function ChannelColor(name)
    local id = name and GetChannelName(name)
    local info = id and id > 0 and ChatTypeInfo["CHANNEL" .. id]
    return info
end

local function TabColor(frame)
    if frame == ChatFrame2 then return { r = 0.7, g = 0.7, b = 0.7 } end
    local social = frame:ContainsMessageGroup("SAY")
    if not social then
        if frame:ContainsMessageGroup("GUILD") then return ChatTypeInfo.GUILD end
        if frame:ContainsMessageGroup("LOOT") then return ChatTypeInfo.LOOT end
        if TRADE and frame:ContainsChannel(TRADE) then return ChannelColor(TRADE) end
    end
    -- General (and everything else): always the accent color. The channel color only exists
    -- once General is joined (late at login) or chat setup ran, so the tab would start white.
    local accent = ns.UI and ns.UI.ACCENT or { 0.557, 0.796, 0.706 }
    return { r = accent[1], g = accent[2], b = accent[3] }
end

local TAB_FONT_SIZE = 14

-- Color a tab; the selected tab gets full color and an underline
local function ColorTab(frame, selected)
    local tab = _G[frame:GetName() .. "Tab"]
    if not (tab and tab.muiLabel) then return end
    if selected == nil then selected = frame == SELECTED_CHAT_FRAME end
    if selected and tab.muiFlash then tab.muiFlash:Stop() end -- seen: stop flashing
    local color = TabColor(frame) or { r = 1, g = 1, b = 1 }
    tab.muiLabel:SetTextColor(color.r, color.g, color.b)
    tab.muiLabel:SetAlpha(selected and 1 or 0.6)
    tab.muiUnderline:SetColorTexture(color.r, color.g, color.b, 1)
    tab.muiUnderline:SetShown(selected)
end

-- Blizzard recolors the tab text on hover/select itself, so we use our own label;
-- Blizzard's text stays (invisible) to keep the tab width.
local function StyleTab(tab)
    if not tab or tab.muiStyled then return end
    tab.muiStyled = true
    ClearTextures(tab)
    local text = tab.Text or _G[tab:GetName() .. "Text"]
    if not text then return end
    ns.SetFont(text, TAB_FONT_SIZE, "OUTLINE")
    text:SetAlpha(0)
    local label = ns.CreateText(tab, TAB_FONT_SIZE, "CENTER", "OUTLINE")
    label:SetPoint("CENTER", text, "CENTER")
    label:SetText(text:GetText())
    -- on the tab: Blizzard names it with tab:SetText, which doesn't run a hook on the font string
    ns.Hook("Hook ChatStyle.lua:395", tab, "SetText", function(_, value) label:SetText(value) end)
    tab.muiLabel = label
    local underline = tab:CreateTexture(nil, "OVERLAY")
    underline:SetHeight(2 * ns.PixelSize())
    underline:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
    underline:SetPoint("TOPRIGHT", label, "BOTTOMRIGHT", 0, -2)
    underline:Hide()
    tab.muiUnderline = underline
    -- New message in another tab: label pulses (instead of Blizzard's tab glow)
    local flash = label:CreateAnimationGroup()
    flash:SetLooping("BOUNCE")
    local fade = flash:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.25)
    fade:SetDuration(0.6)
    ns.SetScript(flash, "OnStop", "OnStop ChatStyle.lua:410", function() label:SetAlpha(1) end)
    tab.muiFlash = flash
end

-- Chat font size as a step, fade time from settings; line spacing and channel gap are fixed
local CHAT_FONT_SIZES = { small = 12, medium = 14, large = 17 }
local CHAT_FADE_TIMES = { [20] = true, [40] = true, [60] = true }
local CHAT_LINE_SPACING = 3
function ns.ChatFontSize() return CHAT_FONT_SIZES[ns.db.chatFontSize] or CHAT_FONT_SIZES.medium end
local function ChatFadeSeconds() return CHAT_FADE_TIMES[ns.db.chatFadeTime] and ns.db.chatFadeTime or 20 end

-- Edit box and channel header ("Guild:") use the same font and size as the chat
ApplyEditBoxFont = function(editBox)
    local size = ns.ChatFontSize()
    editBox:SetFont(ns.FontFor("text"), size, "")
    for _, key in ipairs({ "header", "headerSuffix", "NewcomerHint", "prompt" }) do
        local region = editBox[key]
        if region and region.SetFont then region:SetFont(ns.FontFor("text"), size, "") end
    end
end

local function ApplyChatFont(frame)
    local size = ns.ChatFontSize()
    if FCF_SetChatWindowFontSize then FCF_SetChatWindowFontSize(nil, frame, size) end
    frame:SetFont(ns.FontFor("text"), size, "") -- chat is body text: mUI text font
end

local function StyleEditBox(editBox)
    if not editBox or editBox.muiStyled then return end
    editBox.muiStyled = true
    ClearTextures(editBox)
    -- the HUD's deep frame in the frame material, like the whisper window above it
    ns.UI.Box(editBox, ns.STYLE.panelColor, true)
    ns.AddDeepShell(editBox, ns.Snap(2), { shadow = 8 })
    -- only visible while actually typing (independent of Blizzard's chat style). Blizzard's chat
    -- fading also fades the edit box in (new messages, mouse over the chat) and leaves it there:
    -- every alpha change without focus goes back to 0.
    local setting = false
    local function ShowWhileTyping()
        setting = true
        editBox:SetAlpha(editBox:HasFocus() and 1 or 0)
        setting = false
    end
    ns.HookScript(editBox, "OnEditFocusGained", "OnEditFocusGained ChatStyle.lua:453", ShowWhileTyping)
    ns.HookScript(editBox, "OnEditFocusLost", "OnEditFocusLost ChatStyle.lua:454", ShowWhileTyping)
    ns.HookScript(editBox, "OnShow", "OnShow ChatStyle.lua:455", ShowWhileTyping)
    ns.Hook("Hook ChatStyle.lua:456", editBox, "SetAlpha", function(_, alpha)
        if setting or editBox:HasFocus() or alpha == 0 then return end
        ShowWhileTyping()
    end)
    ShowWhileTyping()
    editBox:ClearAllPoints()
    -- the frame is drawn outside the box: inset by it, so its outer edge is flush with the chat
    local rim = ns.Snap(2) + 2 * ns.PixelSize()
    editBox:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", rim, ns.Snap(4) + rim)
    editBox:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", -rim, ns.Snap(4) + rim)
    editBox:SetHeight(ns.Snap(EDIT_HEIGHT))
    ApplyEditBoxFont(editBox)
end

-- Background and fade-ins (#57) - values taken from Glass ----------------------------------
-- Optional background (Settings > Chat > Background, 0 = off: pure glass look). Behind every
-- message a strip: 12 px fade-in on the left, solid, 96 px fade-out on the right, cod grey. The
-- strips of neighbouring messages touch (each covers half of the gap), the text gets 12 px room
-- on the left. Strips live in Blizzard's clipped line container, so they clip and
-- hover-fade together with the text.
local BG_LEFT, BG_RIGHT = 20, 96          -- gradient widths in px (Glass: 12/96; 12 looked hard here)
local BG_COLOR = { 17 / 255, 17 / 255, 17 / 255 }
-- the text starts on the chat's edge, in line with the tabs, with or without the background (any room
-- read as an indent, #165); the background fades in under the first letters
local TEXT_LEFT, TEXT_RIGHT = 0, 36
local BG_ROOM = 6                         -- shade below the newest / above the oldest message
local NEW_FADE = 0.3                      -- new message fades in while it slides in
local REVEAL_FADE = 0.4                   -- hover: faded messages fade back in

-- Four steps, never fully opaque; older values snap to the nearest step
ns.CHAT_BACKGROUND_STEPS = { 0, 20, 40, 60 }
function ns.ChatBackgroundStep()
    local value, best = ns.db and ns.db.chatBackground or 0, 0
    for _, step in ipairs(ns.CHAT_BACKGROUND_STEPS) do
        if math.abs(step - value) < math.abs(best - value) then best = step end
    end
    return best
end
local function BackgroundStrength() return ns.ChatBackgroundStep() / 100 end

local NONE = {} -- for "x or NONE" in per-frame code: "x or {}" made a new table every frame

-- Brightest line still shown (Blizzard fades every line on its own)
local function MaxLineAlpha(frame)
    local alpha = 0
    for _, line in ipairs(frame.visibleLines or NONE) do
        if line:IsShown() then alpha = math.max(alpha, line:GetAlpha()) end
    end
    return alpha
end

local function NewTexture(container)
    local t = container:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetColorTexture(1, 1, 1, 1) -- SetGradient needs a colour texture (a file texture ignored it)
    return t
end

-- Container width, kept from its size events: GetWidth every frame forced the game to lay out a
-- chat that had just changed (new message) right there, which showed as rare 60 ms stutters.
local function ContainerWidth(frame, container)
    if not frame.muiBandWidth then
        frame.muiBandWidth = container:GetWidth()
        ns.HookScript(container, "OnSizeChanged", "OnSizeChanged ChatStyle.lua:518", function(_, width) frame.muiBandWidth = width end)
    end
    return frame.muiBandWidth
end

local function LineBand(frame, line, container)
    local band = line.muiBand
    if not band then
        band = { left = NewTexture(container), middle = NewTexture(container), right = NewTexture(container) }
        band.middle:SetColorTexture(BG_COLOR[1], BG_COLOR[2], BG_COLOR[3], 1)
        line.muiBand = band
        frame.muiBands = frame.muiBands or {}
        frame.muiBands[#frame.muiBands + 1] = band
    end
    local width = ContainerWidth(frame, container)
    local top, bottom, x = line.muiPadTop or 0, line.muiPadBottom or 0, line.muiInset or 0
    if band.width ~= width or band.top ~= top or band.bottom ~= bottom or band.x ~= x then
        band.width, band.top, band.bottom, band.x = width, top, bottom, x
        band.left:ClearAllPoints() band.middle:ClearAllPoints() band.right:ClearAllPoints()
        -- from the container's left edge to its right edge, vertically around the line
        band.left:SetPoint("TOPLEFT", line, "TOPLEFT", -x, top)
        band.left:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", -x, -bottom)
        band.left:SetWidth(BG_LEFT)
        band.right:SetPoint("TOPLEFT", line, "TOPLEFT", width - x - BG_RIGHT, top)
        band.right:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", width - x - BG_RIGHT, -bottom)
        band.right:SetWidth(BG_RIGHT)
        band.middle:SetPoint("TOPLEFT", band.left, "TOPRIGHT")
        band.middle:SetPoint("BOTTOMRIGHT", band.right, "BOTTOMLEFT")
    end
    return band
end

-- The gradient ends ignore SetAlpha (the gradient owns their vertex colours): bake the alpha
-- into the gradient, like Glass does. Only when it changed.
-- This runs every frame for every fading line: no new tables here. Two colour objects per band are
-- made once and reused (a fresh CreateColor per call made megabytes of garbage a minute, and the
-- garbage collector's work showed as stutters). Steps of 2 % are plenty for a fade.
local function SetBandAlpha(band, alpha)
    alpha = math.floor(alpha * 50 + 0.5) / 50
    if band.alpha == alpha then return end
    band.alpha = alpha
    local r, g, b = BG_COLOR[1], BG_COLOR[2], BG_COLOR[3]
    if not band.clear then band.clear, band.solid = CreateColor(r, g, b, 0), CreateColor(r, g, b, 0) end
    band.solid:SetRGBA(r, g, b, alpha)
    band.left:SetGradient("HORIZONTAL", band.clear, band.solid)
    band.right:SetGradient("HORIZONTAL", band.solid, band.clear)
    band.middle:SetAlpha(alpha)
end

-- named for the stutter recorder: the per-frame loop had rare 50-70 ms spikes
LineBand = ns.PerfProbe("Chat: line bands", LineBand)
SetBandAlpha = ns.PerfProbe("Chat: band alpha", SetBandAlpha)

local function UpdateChatFrame(frame, strength, now)
    local container = frame.FontStringContainer
    if not container or not frame:IsVisible() then return end
    -- hover reveal: container from the old brightness up to full
    local start = frame.muiReveal
    if start then
        local t = (now - start) / REVEAL_FADE
        if t >= 1 then
            frame.muiReveal = nil
            container:SetAlpha(1)
        else
            local from = frame.muiRevealFrom or 0
            container:SetAlpha(from + (1 - from) * t)
        end
    end
    -- background strips: setting x the line's own fade x its fade-in
    for _, band in ipairs(frame.muiBands or NONE) do band.used = false end
    if strength > 0 then
        for _, line in ipairs(frame.visibleLines or NONE) do
            if line:IsShown() then
                local band = LineBand(frame, line, container)
                band.used = true
                local alpha = strength * line:GetAlpha()
                local born = line.muiFadeStart
                if born then
                    local t = (now - born) / NEW_FADE
                    if t >= 1 then line.muiFadeStart = nil else alpha = alpha * t end
                end
                SetBandAlpha(band, alpha)
            end
        end
    end
    for _, band in ipairs(frame.muiBands or NONE) do
        if not band.used then SetBandAlpha(band, 0) end
    end
end

-- Own updater: Blizzard switches a chat frame's OnUpdate off while nothing fades, hooks on it
-- freeze. Reads the setting itself (the chat is styled before the profile is resolved).
local chatDriver = CreateFrame("Frame")
ns.SetOnUpdate(chatDriver, "OnUpdate ChatStyle.lua:611", ns.PerfProbe("Chat: per frame", function()
    local strength, now = BackgroundStrength(), GetTime()
    -- CHAT_FRAMES directly: no new table every frame (ChatFrames() would make garbage at 100 FPS)
    for _, name in ipairs(CHAT_FRAMES or NONE) do
        local frame = _G[name]
        if frame and frame.muiStyled then UpdateChatFrame(frame, strength, now) end
    end
end))

-- New message: fade the newest line in while it slides up (picked up in LayoutLines)
local function FadeInLine(line)
    if not line.muiFadeIn then
        local group = line:CreateAnimationGroup()
        local fade = group:CreateAnimation("Alpha")
        fade:SetFromAlpha(0)
        fade:SetToAlpha(1)
        fade:SetDuration(NEW_FADE)
        fade:SetSmoothing("OUT")
        line.muiFadeIn = group
    end
    line.muiFadeIn:Stop()
    line.muiFadeIn:Play()
    line.muiFadeStart = GetTime()
end

-- Setting changed: relayout (text room) right away
function ns.ApplyChatBackground()
    for _, frame in ipairs(ChatFrames()) do
        if frame.muiStyled then LayoutLines(frame) end
    end
end

local function StyleChatFrame(frame)
    if not frame or frame.muiStyled then return end
    frame.muiStyled = true
    local name = frame:GetName()
    for _, suffix in ipairs(CHAT_FRAME_TEXTURES or {}) do Kill(_G[name .. suffix]) end
    Kill(_G[name .. "ButtonFrame"])
    -- Remove the scrollbar entirely (Blizzard re-shows it on hover and on every update, so
    -- reparent instead of hide); mouse wheel and scroll-to-bottom button remain
    Kill(frame.ScrollBar)
    StyleTab(_G[name .. "Tab"])
    StyleEditBox(_G[name .. "EditBox"])
    -- Blizzard keeps 128 messages: in busy channels the line being read scrolled away
    if frame:GetMaxLines() < CHAT_MAX_LINES then frame:SetMaxLines(CHAT_MAX_LINES) end
    -- MUI font, size from MUI settings, shadow instead of a box
    ApplyChatFont(frame)
    frame:SetShadowOffset(1, -1)
    frame:SetShadowColor(0, 0, 0, 1)
    -- Glass: messages fade, mouseover brings them back (see HoverTicker)
    frame:SetFading(true)
    frame:SetTimeVisible(ChatFadeSeconds()) -- how long a new message stays fully visible
    frame:SetFadeDuration(FADE_SECONDS)
    -- Restack lines after every redraw (spacing, channel gap)
    ns.Hook("Hook ChatStyle.lua:665", frame, "RefreshDisplay", function(self) LayoutLines(self) end)
    if frame ~= ChatFrame2 then -- leave the combat log alone
        -- Glass: new line slides in - the whole text starts one line lower and slides up
        local slide = frame:CreateAnimationGroup()
        local down = slide:CreateAnimation("Translation")
        down:SetDuration(0)
        down:SetOrder(1)
        local up = slide:CreateAnimation("Translation")
        up:SetDuration(SLIDE_SECONDS)
        up:SetOrder(2)
        up:SetSmoothing("OUT")
        frame.muiSlide, frame.muiSlideDown, frame.muiSlideUp = slide, down, up
        WrapAddMessage(frame)
        RestoreHistory(frame)
    end
    ColorTab(frame)
end

-- Fade time changed (Settings > Chat)
function ns.ApplyChatFadeTime()
    for _, frame in ipairs(ChatFrames()) do frame:SetTimeVisible(ChatFadeSeconds()) end
end

-- Font size changed (Settings > Chat)
function ns.ApplyChatFont()
    for _, frame in ipairs(ChatFrames()) do
        ApplyChatFont(frame)
        local editBox = _G[frame:GetName() .. "EditBox"]
        if editBox then ApplyEditBoxFont(editBox) end
    end
end

-- Both chats share one bottom line: the row of the emote bar (left) and micro menu (right), even
-- while the emote bar is off (Chat/SecondChat.lua sits on the same line)
function ns.ChatBottomReserve() return ns.Snap(28) + ns.Snap(28) end -- bar height (EmoteBar SIZE) + gap

-- Chats take the width of the bar below them (emote bar left, micro menu right). A bar with only a
-- few buttons would make the chat too narrow: then the chat keeps its own width (nil).
local MIN_BAR_WIDTH = 280
function ns.ChatWidthFromBar(width)
    if width and width >= MIN_BAR_WIDTH then return width end
end

local chatWaitsForFrames = false
local placingChat -- true while we set the point ourselves (ignored by the guard below)
local function PlaceMainChat()
    if InCombatLockdown() then return end
    local margin = ns.Snap(ns.SCREEN_MARGIN)
    local reserve = ns.ChatBottomReserve()
    placingChat = true
    ChatFrame1:ClearAllPoints()
    ChatFrame1:SetPoint("BOTTOMLEFT", ns.Screen, "BOTTOMLEFT", margin, margin + reserve)
    placingChat = false
    -- At most up to the extra bar (bottom center) and never under player/pet frames (large
    -- unit frames on 16:9 reach that far left; same edge as the party frames)
    local space = ns.HalfWidth() - (ns.ExtraBarWidth and ns.ExtraBarWidth() / 2 or 250) - 2 * margin
        - (ns.LeftBlockReserve and ns.LeftBlockReserve() or 0) -- action bar 7 bottom left
    local edge = ns.LeftOfPlayerEdge and ns.LeftOfPlayerEdge()
    if edge then
        space = math.min(space, edge - (ns.Screen:GetLeft() or 0) - 2 * margin)
    elseif not chatWaitsForFrames then
        chatWaitsForFrames = true -- unit frames not placed yet: retry shortly
        ns.After("Timer ChatStyle.lua:727", 1, PlaceMainChat)
    end
    local size = CHAT_SIZES[ns.db.chatSize] or CHAT_SIZES.medium
    -- flush with the emote bar below (the size setting then only sets the height)
    local width = ns.ChatWidthFromBar(ns.EmoteBarWidth and ns.EmoteBarWidth()) or size[1]
    ChatFrame1:SetSize(ns.Snap(math.min(width, space)), ns.Snap(size[2]))
    if FCF_SavePositionAndDimensions then FCF_SavePositionAndDimensions(ChatFrame1) end
    if ns.PlaceSecondChat then ns.PlaceSecondChat() end -- same size
end

ns.PlaceMainChat = PlaceMainChat

-- Glass --------------------------------------------------------------------------------
-- Tabs (+ copy button, combat log filters) only when needed: mouse over chat, typing or
-- a pulsing tab.

-- Each chat fades its own tabs: main = docked tabs (+ copy button, combat log filters),
-- second = the second chat window's tab and copy button (Chat/SecondChat.lua)
local glass = {
    main = { alpha = 0, target = 0, last = 0, showingAll = false },
    second = { alpha = 0, target = 0, last = 0, showingAll = false },
}

-- Blizzard draws each message as its own font string (frame.visibleLines), each fading on
-- its own - protected ones too. We only re-anchor them (spacing, channel gap), no measuring;
-- Blizzard's container clips what doesn't fit at the top.

-- Channel identity of a line: Blizzard's chat type id, otherwise its color
local function LineKind(info)
    local id = info.extraData and info.extraData[1]
    if type(id) == "number" and not issecretvalue(id) then return id end
    if info.r and not issecretvalue(info.r) and not issecretvalue(info.g) and not issecretvalue(info.b) then
        return ("%.2f%.2f%.2f"):format(info.r, info.g, info.b)
    end
end

-- After every redraw: restack lines
LayoutLines = function(frame)
    local lines = frame.visibleLines
    if not lines or frame:GetInsertMode() == SCROLLING_MESSAGE_FRAME_INSERT_MODE_TOP then return end
    local spacing = CHAT_LINE_SPACING
    local channelGap = ns.Snap(CHANNEL_GAP)
    local x, room = ns.Snap(TEXT_LEFT), ns.Snap(BG_ROOM)
    local width = frame:GetWidth() - ns.Snap(TEXT_LEFT + TEXT_RIGHT)
    local previous, previousKind
    for _, line in ipairs(lines) do
        local info = line.messageInfo
        local kind = info and LineKind(info)
        local gap
        line.muiInset, line.muiPadTop = x, 0
        line:SetWidth(width)
        if previous then
            gap = spacing
            if channelGap > 0 and kind and previousKind and kind ~= previousKind then gap = gap + channelGap end
            line:ClearAllPoints()
            line:SetPoint("BOTTOMLEFT", previous, "TOPLEFT", 0, gap)
            -- background strips meet in the middle of the gap
            line.muiPadBottom, previous.muiPadTop = gap / 2, gap / 2
        else
            line:ClearAllPoints()
            line:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", x, room)
            line.muiPadBottom = room
        end
        line:SetSpacing(spacing) -- also between wrapped lines of one message
        previous, previousKind = line, kind
    end
    if previous then previous.muiPadTop = room end
    -- a message that just came in fades in (only right after it was added)
    local added = frame.muiNewAt
    if added then
        frame.muiNewAt = nil
        if lines[1] and GetTime() - added < 0.2 then FadeInLine(lines[1]) end
    end
end

OnNewMessage = function(frame)
    if frame:IsVisible() and frame:AtBottom() then frame.muiNewAt = GetTime() end
    local slide = frame.muiSlide
    if not (slide and frame == SELECTED_CHAT_FRAME and frame:IsVisible() and frame:AtBottom()) then return end
    local _, size = frame:GetFont()
    local height = (size or 16) + CHAT_LINE_SPACING
    frame.muiSlideDown:SetOffset(0, -height)
    frame.muiSlideUp:SetOffset(0, height)
    slide:Stop()
    slide:Play()
end

-- The second chat window's tab is undocked: Blizzard fades it on its own (FCF_FadeIn/OutChatFrame,
-- FCFTab_UpdateAlpha) to a half-visible resting alpha. Override every such call with the glass alpha.
local settingTab
local function SecondTab()
    local second = ns.SecondChatFrame and ns.SecondChatFrame()
    local tab = second and _G[second:GetName() .. "Tab"]
    if tab and not tab.muiGlassHook then
        tab.muiGlassHook = true
        ns.Hook("Hook ChatStyle.lua:822", tab, "SetAlpha", function(self)
            if settingTab or ns.SecondChatFrame() ~= second then return end
            settingTab = true
            self:SetAlpha(glass.second.alpha)
            settingTab = false
        end)
    end
    return tab
end

local function SetGlassAlpha()
    local main, second = glass.main.alpha, glass.second.alpha
    GeneralDockManager:SetAlpha(main)
    local secondTab = SecondTab()
    if secondTab then secondTab:SetAlpha(second) end
    for _, button in ipairs(copyButtons) do
        local alpha = glass[button.muiGlass].alpha
        button:SetAlpha(alpha)
        button:EnableMouse(alpha > 0.5)
    end
    if CombatLogQuickButtonFrame_Custom then CombatLogQuickButtonFrame_Custom:SetAlpha(main) end
end
ns.ApplyChatGlass = SetGlassAlpha -- second chat window created: take over its tab right away

local function Toward(value, target, step)
    if value < target then return math.min(value + step, target) end
    return math.max(value - step, target)
end

local function GlassOnUpdate(_, elapsed)
    local changed = false
    for _, state in pairs(glass) do
        if state.alpha ~= state.target then
            state.alpha = Toward(state.alpha, state.target, elapsed / GLASS_FADE)
            changed = true
        end
    end
    if changed then SetGlassAlpha() end
end

-- Polled every 0.2 s: walk CHAT_FRAMES directly and cache the tab/edit box lookups (no garbage per tick)
local tabOf, editBoxOf = {}, {}
local function ChatPart(cache, name, suffix)
    local part = cache[name]
    if not part then
        part = _G[name .. suffix]
        cache[name] = part
    end
    return part
end

local function TabFlashing(name)
    local tab = ChatPart(tabOf, name, "Tab")
    return tab and tab.muiFlash and tab.muiFlash:IsPlaying()
end

-- Mouse over chat or typing: keep all messages visible, show tabs and copy button.
-- Toggle fading ONCE on enter/leave - calling ResetAllFadeTimes continuously re-sets every
-- line's text and swallows clicks on links.
local function UpdateGlass(state, active, flashing, now, isSecond, second)
    if active ~= state.showingAll then
        state.showingAll = active
        for _, frame in ipairs(ChatFrames()) do
            if (frame == second) == isSecond then
                local before = active and MaxLineAlpha(frame) or 1
                frame:SetFading(not active)
                if before < 1 and frame.FontStringContainer then -- fade in instead of popping up
                    frame.muiRevealFrom, frame.muiReveal = before, now
                    frame.FontStringContainer:SetAlpha(before)
                end
                if not active then frame:ResetAllFadeTimes() end -- normal visible time from now on
            end
        end
    end
    if active or flashing then state.last = now end
    state.target = now - state.last < TABS_LINGER and 1 or 0
end

local function HoverTicker()
    local second = ns.SecondChatFrame and ns.SecondChatFrame()
    local secondName = second and second:GetName()
    local overSecond = second and second:IsVisible() and second:IsMouseOver(ns.Snap(TAB_HEIGHT + TAB_GAP), 0, 0, 0)
    -- typing = an edit box really has focus (the "active window" stays set without focus);
    -- all edit boxes sit above the main chat
    local typing, mainFlashing = false, false
    for _, name in ipairs(CHAT_FRAMES or {}) do
        local editBox = ChatPart(editBoxOf, name, "EditBox")
        if editBox and editBox:HasFocus() then typing = true end
        if name ~= secondName and TabFlashing(name) then mainFlashing = true end
    end
    local now = GetTime()
    UpdateGlass(glass.main, anchor:IsMouseOver() or typing, mainFlashing, now, false, second)
    UpdateGlass(glass.second, overSecond and true or false, secondName and TabFlashing(secondName), now, true, second)
end

-- Tab dock with some gap above the chat (Blizzard attaches it 3px directly above)
-- Blizzard pads the tab text on both sides: how far our label sits inside its tab
function ns.ChatTabInset(tab)
    local label = tab and tab.muiLabel
    local left, labelLeft = tab and tab:GetLeft(), label and label:GetLeft()
    if not (left and labelLeft) then return 0 end
    return math.max(labelLeft - left, 0)
end

-- shifted left by that padding: the first tab's name lines up with the chat's (and the bar's) edge
local function PlaceTabs(dock, chatFrame)
    local x = -ns.ChatTabInset(_G[chatFrame:GetName() .. "Tab"])
    dock:ClearAllPoints()
    dock:SetPoint("BOTTOMLEFT", chatFrame, "TOPLEFT", x, ns.Snap(TAB_GAP))
    dock:SetPoint("BOTTOMRIGHT", chatFrame, "TOPRIGHT", x, ns.Snap(TAB_GAP))
end

-- Copy icon in a chat's top right corner; fades with the tabs. getFrame returns the chat to copy.
function ns.CreateChatCopyButton(parent, getFrame, yOffset)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(18, 18)
    button:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, yOffset or -2)
    button:SetFrameStrata("MEDIUM")
    local icon = ns.UI.Icon(button, "Copy", 14)
    icon:SetPoint("CENTER")
    ns.SetScript(button, "OnEnter", "OnEnter ChatStyle.lua:942", function(self)
        icon:SetVertexColor(unpack(ns.UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(L["Copy chat"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(button, "OnLeave", "OnLeave ChatStyle.lua:948", function()
        icon:SetVertexColor(unpack(ns.UI.TEXT))
        GameTooltip:Hide()
    end)
    ns.SetScript(button, "OnClick", "OnClick ChatStyle.lua:952", function() CopyChat(getFrame()) end)
    button.muiGlass = (anchor and parent == anchor) and "main" or "second"
    button:SetAlpha(glass[button.muiGlass].alpha)
    copyButtons[#copyButtons + 1] = button
    return button
end

local function Setup()
    anchor = CreateFrame("Frame", "MeredanUIChatAnchor", UIParent)
    anchor:SetPoint("TOPLEFT", ChatFrame1, "TOPLEFT", 0, ns.Snap(TAB_HEIGHT + TAB_GAP))
    anchor:SetPoint("BOTTOMRIGHT", ChatFrame1, "BOTTOMRIGHT", 0, 0)

    DropWhisperTabHistory()
    for _, frame in ipairs(ChatFrames()) do StyleChatFrame(frame) end
    if GeneralDockManager and GeneralDockManager.primary then
        PlaceTabs(GeneralDockManager, GeneralDockManager.primary)
        -- the tab's padding is only measurable once Blizzard has laid out the dock
        ns.After("Timer ChatStyle.lua:969", 1, function() PlaceTabs(GeneralDockManager, GeneralDockManager.primary) end)
    end
    if FCFDock_SetPrimary then ns.Hook("Hook ChatStyle.lua:971", "FCFDock_SetPrimary", PlaceTabs) end
    if FCF_OpenTemporaryWindow then
        ns.Hook("Hook ChatStyle.lua:973", "FCF_OpenTemporaryWindow", function()
            for _, frame in ipairs(ChatFrames()) do StyleChatFrame(frame) end
        end)
    end

    -- Remove side buttons and social button (menu via slash commands, friends via the info bar)
    for _, button in ipairs({ ChatFrameMenuButton, ChatFrameChannelButton, QuickJoinToastButton,
        ChatFrameToggleVoiceDeafenButton, ChatFrameToggleVoiceMuteButton, TextToSpeechButtonFrame }) do
        Kill(button)
    end

    -- Copy button top right (on chat mouseover): copies the selected chat frame
    ns.CreateChatCopyButton(anchor, function() return SELECTED_CHAT_FRAME or ChatFrame1 end)
    SetGlassAlpha()
    ns.SetOnUpdate(anchor, "OnUpdate ChatStyle.lua:987", GlassOnUpdate)
    ns.NewTicker("Timer ChatStyle.lua:988", 0.2, HoverTicker)
    -- Whispers: Blizzard's own alert -> pulse our tab too
    if FCF_StartAlertFlash then ns.Hook("Hook ChatStyle.lua:990", "FCF_StartAlertFlash", FlashTab) end
    -- Blizzard recolors tabs on select/flash: reapply our color
    if FCFTab_UpdateColors then
        ns.Hook("Hook ChatStyle.lua:993", "FCFTab_UpdateColors", function(tab, selected)
            -- Blizzard's chat config window uses this too, with unnamed tabs
            local name = tab and tab.GetName and tab:GetName()
            local frame = name and name:match("^(ChatFrame%d+)Tab$") and _G[name:match("^(ChatFrame%d+)Tab$")]
            if frame then ColorTab(frame, selected and true or false) end
        end)
    end

    if C_AddOns.IsAddOnLoaded("Blizzard_CombatLog") then HookCombatLog() end
    ns.OnLayout(PlaceMainChat) -- also on resolution/scale changes
    -- Guard: if anything else moves the chat (seen after a level-up), move it back and log the
    -- caller to DevLog. Not in Edit Mode; at most every 0.5s (no ping-pong with Blizzard).
    -- A second move inside the 0.5s must not be dropped (the chat would stay where Blizzard put
    -- it): it waits for the rest of the 0.5s instead.
    local lastFix, fixPending = 0, false
    local function FixChat()
        fixPending = false
        lastFix = GetTime()
        if InCombatLockdown() then ns.AfterCombat(PlaceMainChat) else PlaceMainChat() end
    end
    ns.Hook("Hook ChatStyle.lua:1013", ChatFrame1, "SetPoint", function()
        if placingChat then return end
        if EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive() then return end
        if DevLog then DevLog("MeredanUI", "Chat verschoben von: " .. (debugstack(2, 3, 0) or "?"):gsub("\n", " | ")) end
        if fixPending then return end
        fixPending = true
        ns.After("Timer ChatStyle.lua:1019", math.max(0, lastFix + 0.5 - GetTime()), FixChat)
    end)
    ns.ApplyChatTimestamps()
    -- Edit box only while typing (Blizzard's "IM" style instead of "Classic")
    ns.LookCVar("chatStyle", "im")
end

-- Combat log filter buttons ("My actions" ...) in MUI font: muted, white on hover.
-- Blizzard builds them with the load-on-demand combat log and rebuilds them on every change.
local quickNormal, quickHighlight
local function StyleCombatLogButtons()
    if not quickNormal then
        quickNormal = CreateFont("MeredanUIChatQuickButtonFont")
        quickNormal:SetFont(ns.STYLE.font, ns.FontPx(13), "OUTLINE")
        quickNormal:SetTextColor(unpack(ns.UI.MUTED))
        quickHighlight = CreateFont("MeredanUIChatQuickButtonHighlightFont")
        quickHighlight:SetFont(ns.STYLE.font, ns.FontPx(13), "OUTLINE")
        quickHighlight:SetTextColor(1, 1, 1)
    end
    local i = 1
    while _G["CombatLogQuickButtonFrameButton" .. i] do
        local button = _G["CombatLogQuickButtonFrameButton" .. i]
        button:SetNormalFontObject(quickNormal)
        button:SetHighlightFontObject(quickHighlight)
        button:SetWidth(button:GetTextWidth() + 13) -- fit width to the new font
        i = i + 1
    end
end

HookCombatLog = function()
    if not Blizzard_CombatLog_Update_QuickButtons then return end
    ns.Hook("Hook ChatStyle.lua:1050", "Blizzard_CombatLog_Update_QuickButtons", StyleCombatLogButtons)
    StyleCombatLogButtons()
end

ns:On("ADDON_LOADED", "ChatStyle.lua:1054", function(_, name)
    if name == "Blizzard_CombatLog" then HookCombatLog() end
end)

-- Sound when someone mentions you (nickname or character name) in guild, officer, party,
-- raid, instance or say. Whispers have Blizzard's own sound. Protected messages ignored.
local MENTION_EVENTS = { "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_SAY" }
local lastMentionSound = 0

local function Mentions(text, name)
    if not name or name == "" then return false end
    local escaped = name:lower():gsub("(%W)", "%%%1")
    return text:lower():find("%f[%w]" .. escaped .. "%f[%W]") ~= nil
end

local function OnMention(_, message, author, ...)
    if not ns.db.chatMentionSound then return end
    if issecretvalue(message) or issecretvalue(author) then return end
    -- Own messages never play a sound (other addons prefix your nickname to your lines).
    -- Checked via GUID (12th arg) plus name without realm.
    local guid = select(10, ...)
    if guid and not issecretvalue(guid) and guid == UnitGUID("player") then return end
    if author and (Ambiguate(author, "none") == UnitName("player") or author:match("^[^%-]+") == UnitName("player")) then return end
    if not (Mentions(message, UnitName("player")) or Mentions(message, ns.root.nickname)) then return end
    if GetTime() - lastMentionSound < 2 then return end
    lastMentionSound = GetTime()
    PlaySound(SOUNDKIT.TELL_MESSAGE, "Master")
end
for _, event in ipairs(MENTION_EVENTS) do ns:On(event, "ChatStyle.lua:1083", OnMention) end

-- Conversations: event -> message group; all tabs showing that group pulse
local CONVERSATION = {
    CHAT_MSG_GUILD = "GUILD", CHAT_MSG_OFFICER = "OFFICER",
    CHAT_MSG_PARTY = "PARTY", CHAT_MSG_PARTY_LEADER = "PARTY_LEADER",
    CHAT_MSG_RAID = "RAID", CHAT_MSG_RAID_LEADER = "RAID_LEADER",
    CHAT_MSG_INSTANCE_CHAT = "INSTANCE_CHAT", CHAT_MSG_INSTANCE_CHAT_LEADER = "INSTANCE_CHAT_LEADER",
    CHAT_MSG_WHISPER = "WHISPER", CHAT_MSG_BN_WHISPER = "BN_WHISPER",
}
for event, group in pairs(CONVERSATION) do
    ns:On(event, "ChatStyle.lua:1094", function()
        for _, frame in ipairs(ChatFrames()) do
            if frame:ContainsMessageGroup(group) then FlashTab(frame) end
        end
    end)
end

-- Demo (Settings > Chat): test guild message with your name in the guild tab (or General)
-- - shows mention sound and tab pulsing.
local function GuildFrame()
    for _, frame in ipairs(ChatFrames()) do
        if frame ~= ChatFrame1 and frame:ContainsMessageGroup("GUILD") then return frame end
    end
    return ChatFrame1
end

ns.ChatDemo = {
    Start = function()
        local frame = GuildFrame()
        local name = ns.root.nickname or UnitName("player")
        local info = ChatTypeInfo.GUILD
        local text = ("|Hchannel:GUILD|h[Guild]|h Test: %s"):format(L["Hey %s, are you there?"]:format(name))
        frame:AddMessage(text, info.r, info.g, info.b)
        FlashTab(frame)
        lastMentionSound = 0
        OnMention(nil, text, "Test")
        if ns.ChatExtrasDemo then ns.ChatExtrasDemo(ChatFrame1) end
    end,
    Stop = function() end,
    IsActive = function() return false end,
}

ns:On("PLAYER_LOGIN", "ChatStyle.lua:1126", Setup)
-- Blizzard restores saved chat positions on entering the world: place after that
ns:On("PLAYER_ENTERING_WORLD", "ChatStyle.lua:1128", function() ns.After("Timer ChatStyle.lua:1128", 1, PlaceMainChat) end)
-- Blizzard applies its chat position when Edit Mode closes: reapply ours shortly after,
-- outside Blizzard's call chain
EventRegistry:RegisterCallback("EditMode.Exit", function() ns.After("Timer ChatStyle.lua:1131", 0.1, PlaceMainChat) end, PlaceMainChat) -- own owner key

-- Chat setup (Settings > Chat) ------------------------------------------------------------
-- No custom tabs: Blizzard's default (General + Combat Log) plus MUI channel colors.
-- Leaves the Services channel (boost/sales spam). Reset = Blizzard default.

local SERVICES_ZONE_CHANNEL = 42 -- Blizzard's fixed channel id for Services (name is localized)

local function LeaveServicesChannel()
    local list = { GetChannelList() } -- id, name, disabled, id, name, ...
    for i = 2, #list, 3 do
        local name = tostring(list[i])
        local info = C_ChatInfo.GetChannelInfoFromIdentifier(name)
        if info and info.zoneChannelID == SERVICES_ZONE_CHANNEL then LeaveChannelByName(name) end
    end
end

-- Channel colors by channel kind, not name/number (Forever renumbers channels on zone
-- changes). zoneChannelID: 1 General, 2 Trade, 22 LocalDefense, 23 WorldDefense,
-- 26 LookingForGroup. Reapplied on every channel update.
local CHANNEL_COLORS = {
    [1] = function() return ns.UI.ACCENT end, -- General: Surf Green accent
    [2] = { 1, 0.62, 0.36 },                  -- Trade: orange (Blizzard uses the same pink as General)
    [22] = { 1, 0.45, 0.42 },                 -- LocalDefense: red (attacks)
    [23] = { 1, 0.45, 0.42 },                 -- WorldDefense
    [26] = { 0.55, 0.75, 1 },                 -- LookingForGroup: blue
}
local function ApplyChannelColors()
    local list = { GetChannelList() } -- id, name, disabled, id, name, ...
    for i = 1, #list, 3 do
        local id, name = list[i], list[i + 1]
        local info = name and C_ChatInfo.GetChannelInfoFromIdentifier(tostring(name))
        local color = info and CHANNEL_COLORS[info.zoneChannelID]
        if type(color) == "function" then color = color() end
        -- only when it differs: every ChangeChatColor makes Blizzard recolor the whole chat history
        -- (~90 ms), and this runs after every loading screen
        local current = id and ChatTypeInfo["CHANNEL" .. id]
        if color and id and not (current and current.r and math.abs(current.r - color[1]) < 0.01
            and math.abs(current.g - color[2]) < 0.01 and math.abs(current.b - color[3]) < 0.01) then
            ChangeChatColor("CHANNEL" .. id, unpack(color))
        end
    end
end
ns:On("CHANNEL_UI_UPDATE", "ChatStyle.lua:1174", function() ns.After("Timer ChatStyle.lua:1174", 0.5, ApplyChannelColors) end)
ns:On("PLAYER_ENTERING_WORLD", "ChatStyle.lua:1175", function() ns.After("Timer ChatStyle.lua:1175", 3, ApplyChannelColors) end)

function ns.SetupChat()
    if InCombatLockdown() then return ns.Print(L["Not possible in combat."]) end
    FCF_ResetChatWindows() -- baseline: General + Combat Log, extra tabs removed
    ApplyChannelColors()
    LeaveServicesChannel()
    FCF_SelectDockFrame(ChatFrame1)
    for _, frame in ipairs(ChatFrames()) do
        StyleChatFrame(frame)
        ColorTab(frame)
    end
    ns.db.chatFontSize = "medium" -- default
    ns.db.chatSize = "medium"
    ns.ApplyChatFont()
    PlaceMainChat()
    if ns.ApplySecondChat then ns.ApplySecondChat() end -- the reset removed it
    ns.Print(L["Chat set up with mUI colors."])
end

function ns.ResetChat()
    if InCombatLockdown() then return ns.Print(L["Not possible in combat."]) end
    FCF_ResetChatWindows()
    for _, frame in ipairs(ChatFrames()) do StyleChatFrame(frame) end
    PlaceMainChat()
    if ns.ApplySecondChat then ns.ApplySecondChat() end
    ns.Print(L["Chat reset to Blizzard's default."])
end

-- Diagnostics: /mui chatbuttons temporarily restores Blizzard's chat buttons (until /reload)
-- and prints their names to chat + DevLog.
ns.AddCommand("chatbuttons", L["Show Blizzard's chat buttons until /reload"], function()
    if InCombatLockdown() then return ns.Print(L["Not possible in combat."]) end
    local function Report(frame, depth)
        local name = frame:GetName() or ("<" .. (frame:GetObjectType() or "?") .. ">")
        ns.Print("%s%s", string.rep("  ", depth), name)
        if DevLog then DevLog("MUI CHATBTN", depth, name) end
        for _, child in ipairs({ frame:GetChildren() }) do Report(child, depth + 1) end
    end
    -- in a row at screen center (left of the chat would be off screen)
    local x = -150
    for _, button in ipairs({ ChatFrameMenuButton, ChatFrameChannelButton, QuickJoinToastButton,
        ChatFrameToggleVoiceDeafenButton, ChatFrameToggleVoiceMuteButton, TextToSpeechButtonFrame }) do
        if button then
            button:SetParent(UIParent)
            button:ClearAllPoints()
            button:SetPoint("CENTER", UIParent, "CENTER", x, 100)
            button:SetFrameStrata("DIALOG")
            button:SetAlpha(1)
            button:Show()
            x = x + 50
            Report(button, 0)
        end
    end
    ns.Print("Chat-Knöpfe sind bis zum nächsten /reload sichtbar (Bildschirmmitte).")
end, true)
