-- Whisper manager (setting whisperManager, BETA, off by default; #186): one window for all
-- whisper conversations, in game and Battle.net.
--
--   [Whisper  …  pin pop close]        list "top" (E):  [<] E K B S M [>]
--   [list] [name, level, zone   ]      list "left" (D): a column with arrows up/down + wheel
--   [list] [history             ]      history as chat lines, or messenger style: speech bubbles (whisperView)
--   [list] [input        ][Send ]
--
-- A speech bubble left of the chat's copy button opens it; it flashes with the unread count.
-- Docked, the window opens upwards from the chat tabs and lies above the raid frames (they don't
-- move). Popped out it can be dragged; pin keeps it where it is.
-- History per character in ns.char.whispers, at most MAX_LINES per person, no age limit; a closed
-- conversation comes back with its history when that player writes again. Secret texts (in
-- instances) are never stored. Blizzard's whisper tabs are off while this is on (whisperMode inline).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local MAX_LINES = 500
local GAP = 4             -- window above the chat's input line
local CELL = { top = 28, left = 30 }
local CELL_GAP = 6
local HEIGHT = 330          -- same for both list positions: on the left = narrower history, on top = lower
local POP_WIDTH = 440
local BN_COLOR = { 0.51, 0.77, 1 } -- Blizzard's Battle.net friend blue
local GOLD = { 0.85, 0.64, 0.25 }
local FONT_SIZES = { small = 12, medium = 14, large = 17 } -- same steps as the chat
local LINE_SPACING = 3
-- Speech bubbles: yours right in bronze, theirs left in dark; at most this share of the width
local BUBBLE_MAX = 0.78
local BUBBLE_PAD_X, BUBBLE_PAD_Y = 8, 4
local GAP_SAME, GAP_CHANGE = 3, 8 -- between bubbles of one sender / when the sender changes
local BUBBLE_MINE = { 0.231, 0.18, 0.11, 1 }
local BUBBLE_MINE_EDGE = { 0.42, 0.325, 0.196, 1 }
local BUBBLE_THEIRS = { 0.129, 0.106, 0.082, 1 }
local BUBBLE_THEIRS_EDGE = { 0.227, 0.188, 0.149, 1 }

local window, bubble
local demo -- sample conversations while the preview runs (never saved)

local function Enabled() return ns.db and ns.db.whisperManager == true end
local function Layout() return ns.db.whisperList == "left" and "left" or "top" end
local function Bubbles() return ns.db.whisperView == "messenger" end

-- Data ---------------------------------------------------------------------------------------
-- Conversations: { name, class, bn, tag, lines = { { time, inbound, text } }, unread, last, closed }.
-- In game whispers belong to the character (ns.char.whispers.convos), Battle.net ones to you: they
-- live account-wide (ns.root.bnWhispers), so every character shows the same Battle.net history.
-- Window state (selected, popped, pinned, pos) stays per character.
local function AccountConvos()
    local root = ns.root
    if not root then return {} end
    root.bnWhispers = root.bnWhispers or {}
    return root.bnWhispers
end

-- Battle.net conversations saved per character before (one time): merge into the account's
local function MoveBNetToAccount(store)
    if store.bnMoved then return end
    store.bnMoved = true
    local account = AccountConvos()
    for key, convo in pairs(store.convos) do
        if key:find("^b:") then
            local shared = account[key]
            if not shared then
                account[key] = convo
            else
                local seen = {}
                for _, line in ipairs(shared.lines) do seen[line[1] .. (line[2] and "<" or ">") .. line[3]] = true end
                for _, line in ipairs(convo.lines or {}) do
                    if not seen[line[1] .. (line[2] and "<" or ">") .. line[3]] then shared.lines[#shared.lines + 1] = line end
                end
                table.sort(shared.lines, function(a, b) return a[1] < b[1] end)
                while #shared.lines > MAX_LINES do table.remove(shared.lines, 1) end
                shared.unread = math.max(shared.unread or 0, convo.unread or 0)
                shared.last = math.max(shared.last or 0, convo.last or 0)
                if not convo.closed then shared.closed = nil end
            end
            store.convos[key] = nil
        end
    end
end

local function Store()
    if demo then return demo end
    local char = ns.char
    if not char then return { convos = {} } end
    char.whispers = char.whispers or { convos = {} }
    char.whispers.convos = char.whispers.convos or {}
    MoveBNetToAccount(char.whispers)
    return char.whispers
end

-- All conversations of this character: its own plus the account's Battle.net ones (a fresh table:
-- read from it, never add to it - new ones go through Home)
local function Convos()
    local store = Store()
    if demo then return store.convos end
    local all = {}
    for key, convo in pairs(store.convos) do all[key] = convo end
    for key, convo in pairs(AccountConvos()) do all[key] = convo end
    return all
end

-- Where a conversation is saved
local function Home(key)
    if demo then return demo.convos end
    if key:find("^b:") then return AccountConvos() end
    return Store().convos
end

-- Open conversations, newest first
local function OpenList()
    local list = {}
    for key, convo in pairs(Convos()) do
        if not convo.closed then list[#list + 1] = key end
    end
    local convos = Convos()
    table.sort(list, function(a, b) return (convos[a].last or 0) > (convos[b].last or 0) end)
    return list
end

local function TotalUnread()
    local count = 0
    for _, convo in pairs(Convos()) do
        if not convo.closed then count = count + (convo.unread or 0) end
    end
    return count
end

-- Battle.net friend of a stored conversation (account ids only last a session: look up by BattleTag)
local function BNetAccount(tag)
    if not (tag and C_BattleNet and BNGetNumFriends) then return end
    for i = 1, BNGetNumFriends() do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        if info and info.battleTag == tag then return info end
    end
end

local CLASS_BY_NAME
local function ClassFile(localized)
    if not localized or issecretvalue(localized) then return end
    if not CLASS_BY_NAME then
        CLASS_BY_NAME = {}
        for file, name in pairs(LOCALIZED_CLASS_NAMES_MALE or {}) do CLASS_BY_NAME[name] = file end
        for file, name in pairs(LOCALIZED_CLASS_NAMES_FEMALE or {}) do CLASS_BY_NAME[name] = file end
    end
    return CLASS_BY_NAME[localized]
end

local function ClassRGB(class)
    local c = class and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.91, 0.9, 0.87
end

local Refresh -- forward

local function Record(key, fields, inbound, text)
    local store = Store()
    local convo = Convos()[key]
    if not convo then
        convo = { lines = {}, unread = 0 }
        Home(key)[key] = convo
    end
    for k, v in pairs(fields) do if v ~= nil then convo[k] = v end end
    local lines = convo.lines
    lines[#lines + 1] = { time(), inbound, text }
    if #lines > MAX_LINES then table.remove(lines, 1) end
    convo.last = time()
    convo.closed = nil
    -- you whispered someone from the normal chat (or anywhere): the window opens on that
    -- conversation, without taking the cursor - the chat input stays yours
    if not inbound then
        store.selected = key
        if not (window and window:IsShown()) then ns.ToggleWhispers(true) end
    end
    local reading = window and window:IsShown() and store.selected == key
    if inbound and not reading then convo.unread = (convo.unread or 0) + 1 end
    if not store.selected or Convos()[store.selected] == nil or Convos()[store.selected].closed then
        store.selected = key
    end
    Refresh()
end

-- Key of a player's conversation: an existing one with the same name, else a new one
local function PlayerKey(name)
    local short = Ambiguate(name, "none")
    for key, convo in pairs(Convos()) do
        if not convo.bn and Ambiguate(convo.name, "none") == short then return key end
    end
    return "p:" .. name
end

-- keys of who whispered you last (Reply) and who you whispered last (Re-Whisper);
-- nil = leave the key to Blizzard
local lastInbound, lastOutbound

local function OnWhisper(event, text, sender, _, _, _, _, _, _, _, _, _, guid, bnID)
    if not Enabled() or demo then return end
    local inbound = event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_BN_WHISPER"
    -- a whisper we can't store (secret, odd sender) is the newest one: then R stays Blizzard's
    if inbound then lastInbound = nil else lastOutbound = nil end
    if issecretvalue(text) or issecretvalue(sender) then return end
    if not text or not sender or sender == "" then return end
    if event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_WHISPER_INFORM" then
        local class
        if guid and not issecretvalue(guid) and guid ~= "" then
            local _, file = GetPlayerInfoByGUID(guid)
            class = file
        end
        local key = PlayerKey(sender)
        Record(key, { name = sender, class = class, bn = false }, inbound, text)
        if inbound then lastInbound = key else lastOutbound = key end
    else
        if not bnID or issecretvalue(bnID) then return end
        local info = C_BattleNet.GetAccountInfoByID(bnID)
        local tag = info and info.battleTag
        if not tag or issecretvalue(tag) then return end
        Record("b:" .. tag, { name = tag:match("^([^#]+)") or tag, tag = tag, bn = true }, inbound, text)
        if inbound then lastInbound = "b:" .. tag else lastOutbound = "b:" .. tag end
    end
end

-- Who the selected conversation is: name line + detail line (level, class, zone)
local GUILD_CACHE, guildScan = {}, 0
local function GuildInfo(name)
    if not IsInGuild() then return end
    if GetTime() - guildScan > 60 then
        guildScan = GetTime()
        wipe(GUILD_CACHE)
        for i = 1, GetNumGuildMembers() do
            local full, _, _, level, className, zone, _, _, online, _, file = GetGuildRosterInfo(i)
            if full and not issecretvalue(full) then
                GUILD_CACHE[Ambiguate(full, "none")] = { level = level, className = className, zone = zone, online = online, class = file }
            end
        end
    end
    return GUILD_CACHE[Ambiguate(name, "none")]
end

local function PlayerDetails(convo)
    local short = Ambiguate(convo.name, "none")
    if UnitExists(short) and UnitIsPlayer(short) then -- group member
        local className, file = UnitClass(short)
        return UnitLevel(short), className, nil, file
    end
    local friend = C_FriendList.GetFriendInfo and C_FriendList.GetFriendInfo(short)
    if friend and friend.connected then
        return friend.level, friend.className, friend.area, ClassFile(friend.className)
    end
    local member = GuildInfo(short)
    if member and member.online then return member.level, member.className, member.zone, member.class end
end

local function DetailLine(convo)
    if convo.detail then return convo.detail end -- preview's made-up players
    local parts = {}
    if convo.bn then
        local info = BNetAccount(convo.tag)
        if not info then return "" end
        local game = info.gameAccountInfo
        if not (game and game.isOnline) then return L["Offline"] end
        if game.clientProgram == BNET_CLIENT_WOW and game.characterName and game.characterName ~= "" then
            local file = ClassFile(game.className)
            local r, g, b = ClassRGB(file)
            parts[1] = L["plays %s"]:format(("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, game.characterName))
            if game.characterLevel and game.characterLevel > 0 then
                parts[#parts + 1] = (game.className and game.className ~= "") and ("%s %d %s"):format(LEVEL, game.characterLevel, game.className)
                    or ("%s %d"):format(LEVEL, game.characterLevel)
            end
            if game.areaName and game.areaName ~= "" then parts[#parts + 1] = game.areaName end
        else
            parts[1] = (game.richPresence and game.richPresence ~= "") and game.richPresence or L["Battle.net app"]
        end
        return table.concat(parts, "  ·  ")
    end
    local level, className, zone, file = PlayerDetails(convo)
    if file and not convo.class then convo.class = file end
    if level and level > 0 then parts[#parts + 1] = className and ("%s %d %s"):format(LEVEL, level, className) or ("%s %d"):format(LEVEL, level) end
    if zone and zone ~= "" then parts[#parts + 1] = zone end
    return table.concat(parts, "  ·  ")
end

-- Window ---------------------------------------------------------------------------------------
local UI
local cells = {}
local offset = 0

local function ChatAnchor() return _G.MeredanUIChatAnchor end

local function Place()
    if not window then return end
    local store = Store()
    window:ClearAllPoints()
    if store.popped then
        local pos = store.pos
        window:SetSize(POP_WIDTH, HEIGHT)
        if pos then
            window:SetPoint(pos[1], UIParent, pos[1], pos[2], pos[3])
        else
            window:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        end
    else
        -- above the chat's input line (it opens above the tabs), always the same spot: no jumping
        local anchor = ChatAnchor() or ChatFrame1
        -- the window's frame reaches beyond its edge: keep that clear of the input line too
        local y = ns.Snap(GAP) + (ns.ChatEditBoxSpace and ns.ChatEditBoxSpace() or 0)
            + ns.Snap(2) + 2 * ns.PixelSize() -- the deep frame's band and edge (below too)
        -- the deep frame is drawn outside the window's edge: inset by it, so the outer edge is
        -- flush with the chat input line and the chat below
        local rim = ns.Snap(2) + 2 * ns.PixelSize()
        window:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", rim, y)
        window:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", -rim, y)
        window:SetHeight(HEIGHT)
    end
    window.pin:SetShown(store.popped == true)
    ns.SetIcon(window.pop.icon, store.popped and "PopIn" or "PopOut")
    window.pin.icon:SetVertexColor(unpack(store.pinned and GOLD or UI.TEXT))
end

local function SavePosition()
    local point, _, _, x, y = window:GetPoint(1)
    Store().pos = { point, x, y }
end

local function Visible() -- how many cells fit in the list
    local layout = Layout()
    local room = layout == "top" and (window.list:GetWidth() - 2 * (20 + CELL_GAP)) or (window.list:GetHeight() - 2 * (16 + CELL_GAP))
    return math.max(1, math.floor((room + CELL_GAP) / (CELL[layout] + CELL_GAP)))
end

local function Select(key)
    local store = Store()
    store.selected = key
    local convo = Convos()[key]
    if convo then convo.unread = 0 end
    Refresh() -- no focus: you may be walking (W); a click into the input line types
end

local function CloseConvo(key)
    local store = Store()
    local convo = Convos()[key]
    if not convo then return end
    convo.closed, convo.unread = true, 0
    if store.selected == key then store.selected = OpenList()[1] end
    Refresh()
end

-- Closing only hides the card: the history stays and comes back with the next whisper
StaticPopupDialogs["MEREDANUI_WHISPER_CLOSE"] = {
    text = L["Close the conversation with %s?"] .. "\n\n|cff9a9183" .. L["Nothing is lost. When you write again, it is back with its history."] .. "|r",
    button1 = CLOSE, button2 = CANCEL,
    OnAccept = function(_, key) if key then CloseConvo(key) end end,
    timeout = 0, hideOnEscape = 1, whileDead = 1,
}

local function CellTooltip(cell)
    local convo = cell.key and Convos()[cell.key]
    if not convo then return end
    GameTooltip:SetOwner(cell, Layout() == "top" and "ANCHOR_BOTTOM" or "ANCHOR_RIGHT")
    if convo.bn then
        GameTooltip:SetText(convo.name, BN_COLOR[1], BN_COLOR[2], BN_COLOR[3])
        local info = BNetAccount(convo.tag)
        local game = info and info.gameAccountInfo
        if game and game.isOnline and game.clientProgram == BNET_CLIENT_WOW and game.characterName and game.characterName ~= "" then
            GameTooltip:AddLine(game.characterName, ClassRGB(ClassFile(game.className)))
        end
    else
        GameTooltip:SetText(Ambiguate(convo.name, "none"), ClassRGB(convo.class))
    end
    GameTooltip:Show()
end

local function Cell(index)
    local cell = cells[index]
    if cell then return cell end
    cell = CreateFrame("Button", nil, window.list)
    cell.fill = UI.Box(cell, UI.FIELD, true)
    cell.edges = ns.AddBorder(cell, true)
    -- white letter on a card in class colour; the font's line box sits a little high: 1 px down
    cell.letter = ns.CreateText(cell, 14, "CENTER", nil, "display")
    cell.letter:SetPoint("CENTER", 1, -1)
    cell.letter:SetTextColor(1, 1, 1)
    cell.bnet = cell:CreateTexture(nil, "OVERLAY")
    cell.bnet:SetAtlas("battlenet-clienticon-app")
    cell.bnet:SetSize(12, 12)
    cell.bnet:SetPoint("BOTTOMLEFT", -3, -3)
    cell.badge = CreateFrame("Frame", nil, cell)
    cell.badge:SetSize(14, 14)
    cell.badge:SetPoint("TOPRIGHT", 5, 5)
    cell.badge:SetFrameLevel(cell:GetFrameLevel() + 2)
    UI.Box(cell.badge, { GOLD[1], GOLD[2], GOLD[3], 1 }, true)
    cell.badge.text = ns.CreateText(cell.badge, 9, "CENTER", nil, "bold")
    cell.badge.text:SetPoint("CENTER", 0, 0)
    cell.badge.text:SetTextColor(0.1, 0.07, 0.02)
    cell.badge.text:SetShadowOffset(0, 0)
    -- small X in the top right corner while the mouse is on the card (in place of the unread count)
    local close = CreateFrame("Button", nil, cell)
    close:SetSize(13, 13)
    close:SetPoint("TOPRIGHT", 5, 5)
    close:SetFrameLevel(cell:GetFrameLevel() + 3)
    UI.Box(close, { 0.07, 0.06, 0.05, 1 }, true)
    close.edges = ns.AddBorder(close, true)
    for _, e in ipairs(close.edges) do e:SetVertexColor(0.45, 0.4, 0.33, 1) end
    close.icon = UI.Icon(close, "Close", 9)
    close.icon:SetPoint("CENTER")
    close:Hide()
    cell.close = close
    local function Leave()
        if cell:IsMouseOver() then return end -- moved onto the X: still on the card
        cell.hover = nil
        close:Hide()
        GameTooltip:Hide()
        Refresh()
    end
    ns.SetScript(close, "OnEnter", "OnEnter Whispers.lua:417", function(self)
        self.icon:SetVertexColor(unpack(UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(CLOSE, 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(close, "OnLeave", "OnLeave Whispers.lua:423", function(self)
        self.icon:SetVertexColor(unpack(UI.TEXT))
        GameTooltip:Hide()
        Leave()
    end)
    ns.SetScript(close, "OnClick", "OnClick Whispers.lua:428", function()
        local convo = cell.key and Convos()[cell.key]
        if not convo then return end
        local name = convo.bn and convo.name or Ambiguate(convo.name, "none")
        StaticPopup_Show("MEREDANUI_WHISPER_CLOSE", name, nil, cell.key)
    end)

    ns.SetScript(cell, "OnEnter", "OnEnter Whispers.lua:435", function(self)
        self.hover = true
        close:Show()
        Refresh()
        CellTooltip(self)
    end)
    ns.SetScript(cell, "OnLeave", "OnLeave Whispers.lua:441", Leave)
    ns.SetScript(cell, "OnClick", "OnClick Whispers.lua:442", function(self)
        if self.key then Select(self.key) end
    end)
    cells[index] = cell
    return cell
end

local function Badge(cell, count)
    cell.badge:SetShown(count and count > 0 and not cell.hover) -- the X takes the corner on hover
    if count and count > 0 then cell.badge.text:SetText(count > 9 and "9+" or count) end
end

local function LayoutList(keys)
    local layout = Layout()
    local size = CELL[layout]
    local visible = Visible()
    offset = math.max(0, math.min(offset, #keys - visible))
    local before, after = offset > 0, offset + visible < #keys
    local back, forward = window.back, window.forward
    back:ClearAllPoints(); forward:ClearAllPoints()
    if layout == "top" then
        back:SetSize(20, size); forward:SetSize(20, size)
        back.icon:SetRotation(-math.pi / 2); forward.icon:SetRotation(math.pi / 2)
        back:SetPoint("LEFT", window.list, "LEFT", 0, 0)
    else
        back:SetSize(size, 16); forward:SetSize(size, 16)
        back.icon:SetRotation(math.pi); forward.icon:SetRotation(0)
        back:SetPoint("TOP", window.list, "TOP", 0, 0)
    end
    back:SetShown(before); forward:SetShown(after)
    -- unread beyond the arrows: a dot on the arrow
    local unreadBefore, unreadAfter = false, false
    local convos = Convos()
    for i, key in ipairs(keys) do
        if (convos[key].unread or 0) > 0 then
            if i <= offset then unreadBefore = true elseif i > offset + visible then unreadAfter = true end
        end
    end
    back.dot:SetShown(unreadBefore); forward.dot:SetShown(unreadAfter)

    local selected = Store().selected
    local prev = before and back or nil
    for i = 1, math.max(#cells, visible) do
        local key = keys[offset + i]
        local cell = (key and i <= visible) and Cell(i) or cells[i]
        if cell then
            if key and i <= visible then
                local convo = convos[key]
                cell.key = key
                cell:SetSize(size, size)
                cell:ClearAllPoints()
                if layout == "top" then
                    if prev then cell:SetPoint("LEFT", prev, "RIGHT", CELL_GAP, 0)
                    else cell:SetPoint("LEFT", window.list, "LEFT", before and (20 + CELL_GAP) or 0, 0) end
                else
                    if prev then cell:SetPoint("TOP", prev, "BOTTOM", 0, -CELL_GAP)
                    else cell:SetPoint("TOP", window.list, "TOP", 0, before and -(16 + CELL_GAP) or 0) end
                end
                prev = cell
                local name = convo.bn and convo.name or Ambiguate(convo.name, "none")
                cell.letter:SetText(strupper(strsub(name, 1, 1)))
                local r, g, b
                if convo.bn then r, g, b = BN_COLOR[1], BN_COLOR[2], BN_COLOR[3] else r, g, b = ClassRGB(convo.class) end
                -- darkened so the white letter reads on every class colour (Priest, Rogue)
                local shade = (key == selected) and 0.75 or (cell.hover and 0.65 or 0.5)
                cell.fill:SetColorTexture(r * shade, g * shade, b * shade, 1)
                cell.bnet:SetShown(convo.bn == true)
                for _, e in ipairs(cell.edges) do
                    if key == selected then e:SetVertexColor(1, 1, 1, 1) else e:SetVertexColor(r, g, b, 1) end
                end
                Badge(cell, convo.unread)
                cell:Show()
            else
                cell.key = nil
                cell:Hide()
            end
        end
    end
    if layout == "top" then
        forward:SetPoint("LEFT", prev or window.list, prev and "RIGHT" or "LEFT", prev and CELL_GAP or 0, 0)
    else
        forward:SetPoint("TOP", prev or window.list, prev and "BOTTOM" or "TOP", 0, prev and -CELL_GAP or 0)
    end
end

-- Name in the history lines (setting whisperNames): "full" = Merdina Rabenstein, "first" = Merdina,
-- "initial" = Merdina R., "initials" = M. R. The header and the hover tip always show the full name.
local function ShortName(name)
    local mode = ns.db.whisperNames
    if mode ~= "first" and mode ~= "initial" and mode ~= "initials" then return name end
    local first, rest = name:match("^(%S+)%s+(.+)$")
    if not first then return name end
    if mode == "first" then return first end
    if mode == "initials" then return strsub(first, 1, 1) .. ". " .. strsub(rest, 1, 1) .. "." end
    return first .. " " .. strsub(rest, 1, 1) .. "."
end

local function LineText(convo, line)
    local stamp = ns.db.whisperTimestamps == false and "" or ("|cff8a8378%s|r "):format(date("%H:%M", line[1]))
    local who
    if convo.bn then
        who = ("|cff%02x%02x%02x%s|r"):format(BN_COLOR[1] * 255, BN_COLOR[2] * 255, BN_COLOR[3] * 255, convo.name)
    else
        local r, g, b = ClassRGB(convo.class)
        local short = ShortName(Ambiguate(convo.name, "none"))
        who = ("|Hplayer:%s|h|cff%02x%02x%02x%s|r|h"):format(convo.name, r * 255, g * 255, b * 255, short)
    end
    local format = line[2] and (convo.bn and CHAT_BN_WHISPER_GET or CHAT_WHISPER_GET)
        or (convo.bn and CHAT_BN_WHISPER_INFORM_GET or CHAT_WHISPER_INFORM_GET)
    format = format or (line[2] and "%s: " or "> %s: ")
    return stamp .. format:format("[" .. who .. "]") .. line[3]
end

-- Speech bubbles ---------------------------------------------------------------------------------
local bubbleFrames = {}
local bubbleSig -- what the bubbles show now: only lay them out again when it changes

local function Bubble(index)
    local b = bubbleFrames[index]
    if b then return b end
    local parent = window.bubbles.child
    b = CreateFrame("Frame", nil, parent)
    b.fill = b:CreateTexture(nil, "BACKGROUND")
    b.fill:SetAllPoints()
    b.edges = ns.AddBorder(b, true)
    -- own font string (not ns.CreateText): its size follows whisperFontSize, not the global style
    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetFont(ns.FontFor("text"), 12, "")
    b.text:SetJustifyH("LEFT")
    b.text:SetPoint("TOPLEFT", BUBBLE_PAD_X, -BUBBLE_PAD_Y)
    b.text:SetWordWrap(true)
    b.text:SetNonSpaceWrap(true)
    b.text:SetShadowOffset(1, -1)
    b.text:SetShadowColor(0, 0, 0, 1)
    b.time = UI.Text(parent, 10, "LEFT", UI.MUTED)
    -- item and player links in the text: the frame takes the clicks of its own font strings
    b:EnableMouse(true)
    b:SetHyperlinksEnabled(true)
    ns.SetScript(b, "OnHyperlinkClick", "OnHyperlinkClick Whispers.lua bubble", function(_, link, text, button)
        SetItemRef(link, text, button, DEFAULT_CHAT_FRAME)
    end)
    -- the wheel over a bubble scrolls the history (bubbles take the mouse for their links)
    b:EnableMouseWheel(true)
    ns.SetScript(b, "OnMouseWheel", "OnMouseWheel Whispers.lua bubble", function(_, delta) window.bubbles:Scroll(delta) end)
    bubbleFrames[index] = b
    return b
end

local function ShowBubbles(convo, info)
    local area = window.bubbles
    local width = area:GetWidth()
    if not width or width < 20 then return end -- not laid out yet: the next frame shows them
    local size = FONT_SIZES[ns.db.whisperFontSize] or FONT_SIZES.medium
    local stamps = ns.db.whisperTimestamps ~= false
    local lines = convo.lines
    local last = lines[#lines]
    local areaHeight = area:GetHeight()
    local sig = table.concat({ tostring(convo), #lines, last and last[1] or 0, last and last[3] or "", width, areaHeight, size, tostring(stamps) }, "|")
    if sig == bubbleSig then return end
    bubbleSig = sig

    area.child:SetWidth(width)
    local maxText = math.floor(width * BUBBLE_MAX) - 2 * BUBBLE_PAD_X
    local font = ns.FontFor("text")
    local y = 0
    for i, line in ipairs(lines) do
        local b = Bubble(i)
        local mine = not line[2]
        b.text:SetFont(font, size, "")
        b.text:SetTextColor(info.r, info.g, info.b)
        b.text:SetWidth(maxText)
        b.text:SetText(line[3])
        local textWidth = math.min(math.ceil(b.text:GetUnboundedStringWidth()) + 1, maxText)
        b.text:SetWidth(textWidth)
        local height = math.ceil(b.text:GetStringHeight()) + 2 * BUBBLE_PAD_Y
        b:SetSize(textWidth + 2 * BUBBLE_PAD_X, height)
        b.fill:SetColorTexture(unpack(mine and BUBBLE_MINE or BUBBLE_THEIRS))
        for _, e in ipairs(b.edges) do e:SetVertexColor(unpack(mine and BUBBLE_MINE_EDGE or BUBBLE_THEIRS_EDGE)) end
        local prev = lines[i - 1]
        if prev then y = y + ((not prev[2]) ~= mine and GAP_CHANGE or GAP_SAME) end
        b.y, b.mine = y, mine
        b:Show()
        y = y + height
        -- time under the last bubble of each minute
        local nextLine = lines[i + 1]
        local showTime = stamps and (not nextLine or math.floor(nextLine[1] / 60) ~= math.floor(line[1] / 60))
        b.time:ClearAllPoints()
        if showTime then
            b.time:SetText(date("%H:%M", line[1]))
            b.time:SetPoint(mine and "TOPRIGHT" or "TOPLEFT", b, mine and "BOTTOMRIGHT" or "BOTTOMLEFT", 0, -2)
            b.time:Show()
            y = y + 2 + math.ceil(b.time:GetStringHeight())
        else
            b.time:Hide()
        end
    end
    -- few messages sit at the bottom, right above the input line (like the chat)
    local pad = math.max(0, math.floor(areaHeight - y))
    for i = 1, #lines do
        local b = bubbleFrames[i]
        local point = b.mine and "TOPRIGHT" or "TOPLEFT"
        b:ClearAllPoints()
        b:SetPoint(point, area.child, point, 0, -(b.y + pad))
    end
    for i = #lines + 1, #bubbleFrames do
        bubbleFrames[i]:Hide()
        bubbleFrames[i].time:Hide()
    end
    area:SetContent(y + pad)
    area:ScrollToBottom()
end

local function ShowConvo()
    local store = Store()
    local convo = store.selected and Convos()[store.selected]
    local history = window.history
    local bubbles = Bubbles()
    history:Clear()
    history:SetShown(not bubbles)
    window.bubbles:SetShown(bubbles)
    if not bubbles then bubbleSig = nil end
    if not convo or convo.closed then
        if bubbles then
            for _, b in ipairs(bubbleFrames) do b:Hide(); b.time:Hide() end
            bubbleSig = nil
        end
        window.bnet:Hide()
        window.name:SetText("")
        window.detail:SetText("")
        window.empty:Show()
        return
    end
    window.empty:Hide()
    if convo.bn then
        window.name:SetText(convo.name)
        window.name:SetTextColor(unpack(BN_COLOR))
    else
        window.name:SetText(Ambiguate(convo.name, "none"))
        window.name:SetTextColor(ClassRGB(convo.class))
    end
    window.bnet:SetShown(convo.bn == true)
    window.name:ClearAllPoints()
    window.name:SetPoint("TOPLEFT", window.conv, "TOPLEFT", convo.bn and 18 or 0, 0)
    window.detail:SetText(DetailLine(convo))
    local info = ChatTypeInfo[convo.bn and "BN_WHISPER" or "WHISPER"]
    if bubbles then return ShowBubbles(convo, info) end
    for _, line in ipairs(convo.lines) do
        history:AddMessage(LineText(convo, line), info.r, info.g, info.b)
    end
    history:ScrollToBottom()
end

local function UpdateBubble()
    if not bubble then return end
    local unread = TotalUnread()
    bubble.badge:SetShown(unread > 0)
    if unread > 0 then bubble.badge.text:SetText(unread > 9 and "9+" or unread) end
    if unread > 0 then
        if not bubble.pulse:IsPlaying() then bubble.pulse:Play() end
        bubble.icon:SetVertexColor(unpack(GOLD))
    else
        bubble.pulse:Stop()
        bubble.icon:SetAlpha(1)
        bubble.icon:SetVertexColor(unpack((window and window:IsShown()) and UI.ACCENT or UI.TEXT))
    end
end

function Refresh()
    UpdateBubble()
    if not (window and window:IsShown()) then return end
    local store = Store()
    local keys = OpenList()
    if store.selected and (not Convos()[store.selected] or Convos()[store.selected].closed) then
        store.selected = keys[1]
    end
    -- reading the selected conversation marks it read
    local convo = store.selected and Convos()[store.selected]
    if convo and (convo.unread or 0) > 0 then convo.unread = 0; UpdateBubble() end
    LayoutList(keys)
    ShowConvo()
end

local function Arrow(onClick)
    local button = UI.IconButton(window, "ChevronDown", onClick, 18)
    UI.Box(button, UI.FIELD, true)
    button.dot = button:CreateTexture(nil, "OVERLAY")
    button.dot:SetSize(6, 6)
    button.dot:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
    button.dot:SetPoint("TOPRIGHT", 2, 2)
    return button
end

local function Send()
    local store = Store()
    local convo = store.selected and Convos()[store.selected]
    local text = strtrim(window.input:GetText() or "")
    if not convo or text == "" then return end
    if demo then
        window.input:SetText("")
        return
    end
    -- In chat lockdown (boss fights) addons may not send: hand over to Blizzard's input line
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        if convo.bn then
            local info = BNetAccount(convo.tag)
            if info and ChatFrameUtil and ChatFrameUtil.SendBNetTell then ChatFrameUtil.SendBNetTell(info.accountName) end
        elseif ChatFrameUtil and ChatFrameUtil.SendTell then
            ChatFrameUtil.SendTell(convo.name)
        end
        ns.Print(L["Whispers can't be sent from mUI right now. Use the chat input line."])
        return
    end
    if convo.bn then
        local info = BNetAccount(convo.tag)
        if not (info and info.gameAccountInfo and info.gameAccountInfo.isOnline) then
            return ns.Print(L["%s is offline."]:format(convo.name))
        end
        C_BattleNet.SendWhisper(info.bnetAccountID, text)
    else
        C_ChatInfo.SendChatMessage(text, "WHISPER", nil, convo.name)
    end
    window.input:SetText("")
end

local function Build()
    UI = ns.UI
    window = CreateFrame("Frame", "MeredanUIWhispers", UIParent)
    -- like Blizzard's windows: MEDIUM + toplevel. Above the raid frames (same strata, raised when it
    -- opens), but other windows can lie on top of it - whichever was clicked last is in front
    window:SetFrameStrata("MEDIUM")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:Hide()
    UI.Box(window, ns.STYLE.panelColor, true)
    -- the HUD's deep frame like the damage meter (no window rim): it belongs to the chat
    ns.AddDeepShell(window, ns.Snap(2), { shadow = 12 })
    tinsert(UISpecialFrames, "MeredanUIWhispers")
    ns.SetScript(window, "OnDragStart", "OnDragStart Whispers.lua:782", function(self)
        local store = Store()
        if store.popped and not store.pinned then self:StartMoving() end
    end)
    ns.SetScript(window, "OnDragStop", "OnDragStop Whispers.lua:786", function(self)
        self:StopMovingOrSizing()
        if Store().popped then SavePosition() end
    end)
    ns.SetScript(window, "OnShow", "OnShow Whispers.lua:790", function()
        window:Raise() -- in front of the raid frames and of windows opened before it
        Refresh()
        ns.After("Timer Whispers.lua:793", 0, Refresh) -- list size is known one frame later
    end)
    ns.SetScript(window, "OnHide", "OnHide Whispers.lua:795", function()
        window.input:ClearFocus()
        UpdateBubble()
    end)

    window.title = UI.Title(window, 14, "LEFT")
    window.title:SetPoint("TOPLEFT", 12, -10)
    window.title:SetText(L["Whisper"])
    local close = UI.IconButton(window, "Close", function() window:Hide() end, 20)
    close:SetPoint("TOPRIGHT", -8, -7)
    window.pop = UI.IconButton(window, "PopOut", function()
        local store = Store()
        store.popped = not store.popped
        if store.popped and not store.pos then
            -- first pop out: where it is now, so it doesn't jump
            local left, top = window:GetLeft(), window:GetTop()
            if left and top then store.pos = { "TOPLEFT", left, top - UIParent:GetHeight() } end
        end
        Place()
    end, 20)
    window.pop:SetPoint("RIGHT", close, "LEFT", -4, 0)
    window.pin = UI.IconButton(window, "Pin", function()
        local store = Store()
        store.pinned = not store.pinned
        Place()
    end, 20)
    window.pin:SetPoint("RIGHT", window.pop, "LEFT", -4, 0)
    ns.HookScript(window.pin, "OnLeave", "OnLeave Whispers.lua:822", function(self)
        self.icon:SetVertexColor(unpack(Store().pinned and GOLD or UI.TEXT))
    end)
    for button, tip in pairs({ [close] = CLOSE, [window.pop] = "pop", [window.pin] = "pin" }) do
        ns.HookScript(button, "OnEnter", "OnEnter Whispers.lua:826", function(self)
            local text = tip
            if tip == "pop" then text = Store().popped and L["Back to the chat"] or L["Detach from the chat"] end
            if tip == "pin" then text = Store().pinned and L["Unpin"] or L["Pin in place"] end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(text, 1, 1, 1)
            GameTooltip:Show()
        end)
        ns.HookScript(button, "OnLeave", "OnLeave Whispers.lua:834", function() GameTooltip:Hide() end)
    end

    window.list = CreateFrame("Frame", nil, window)
    window.list:SetClipsChildren(false)
    window.list:EnableMouseWheel(true)
    ns.SetScript(window.list, "OnMouseWheel", "OnMouseWheel Whispers.lua:840", function(_, delta)
        if Layout() ~= "left" then return end -- the row on top has arrows only
        offset = offset - delta
        Refresh()
    end)
    window.back = Arrow(function() offset = offset - math.max(1, Visible() - 1); Refresh() end)
    window.forward = Arrow(function() offset = offset + math.max(1, Visible() - 1); Refresh() end)

    window.conv = CreateFrame("Frame", nil, window)
    window.bnet = window.conv:CreateTexture(nil, "OVERLAY")
    window.bnet:SetAtlas("battlenet-clienticon-app")
    window.bnet:SetSize(14, 14)
    window.bnet:SetPoint("TOPLEFT", 0, -1)
    window.name = ns.CreateText(window.conv, 14, "LEFT", nil, "display") -- headline font (Cinzel or mUI)
    window.detail = UI.Text(window.conv, 11, "LEFT", UI.MUTED)
    window.detail:SetPoint("TOPLEFT", window.name, "BOTTOMLEFT", 0, -3)
    window.detail:SetPoint("RIGHT", window.conv, "RIGHT", 0, 0)
    window.detail:SetWordWrap(false)
    local line = window.conv:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.23, 0.19, 0.15, 1)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 0, -36)
    line:SetPoint("TOPRIGHT", 0, -36)

    local history = CreateFrame("ScrollingMessageFrame", nil, window.conv)
    history:SetPoint("TOPLEFT", 0, -42)
    history:SetPoint("RIGHT", 0, 0)
    history:SetShadowOffset(1, -1)
    history:SetJustifyH("LEFT")
    history:SetFading(false)
    history:SetMaxLines(MAX_LINES)
    history:SetHyperlinksEnabled(true)
    history:EnableMouseWheel(true)
    ns.SetScript(history, "OnMouseWheel", "OnMouseWheel Whispers.lua:873", function(self, delta)
        if delta > 0 then self:ScrollUp() else self:ScrollDown() end
    end)
    ns.SetScript(history, "OnHyperlinkClick", "OnHyperlinkClick Whispers.lua:876", function(_, link, text, button)
        -- a name left-clicked here: answer in our own line (Blizzard would open its chat input)
        if link:find("^player:") and button == "LeftButton" then
            window.input:SetFocus()
            return
        end
        -- Blizzard's handlers want a real chat frame (its edit box), not this history
        SetItemRef(link, text, button, DEFAULT_CHAT_FRAME)
    end)
    window.history = history

    -- the same history as speech bubbles (setting whisperView): a plain scroll frame, no bar,
    -- wheel scrolls like the chat lines
    local bubbles = CreateFrame("ScrollFrame", nil, window.conv)
    bubbles:SetPoint("TOPLEFT", history, "TOPLEFT")
    bubbles:SetPoint("BOTTOMRIGHT", history, "BOTTOMRIGHT")
    bubbles:SetClipsChildren(true)
    bubbles:Hide()
    bubbles.child = CreateFrame("Frame", nil, bubbles)
    bubbles.child:SetSize(1, 1)
    bubbles:SetScrollChild(bubbles.child)
    local function Range() return math.max(bubbles.child:GetHeight() - bubbles:GetHeight(), 0) end
    function bubbles:SetContent(height)
        self.child:SetHeight(math.max(height, 1))
        self:UpdateScrollChildRect()
    end
    function bubbles:ScrollToBottom() self:SetVerticalScroll(Range()) end
    function bubbles:Scroll(delta)
        self:SetVerticalScroll(math.min(math.max(self:GetVerticalScroll() - delta * 40, 0), Range()))
    end
    bubbles:EnableMouseWheel(true)
    ns.SetScript(bubbles, "OnMouseWheel", "OnMouseWheel Whispers.lua bubbles", function(self, delta) self:Scroll(delta) end)
    ns.SetScript(bubbles, "OnSizeChanged", "OnSizeChanged Whispers.lua bubbles", function(self, width)
        self.child:SetWidth(math.max(width, 1))
        if self:IsShown() then ShowConvo() end -- docked/popped out: wrap again for the new width
    end)
    window.bubbles = bubbles

    window.empty = UI.Text(window.conv, 12, "CENTER", UI.MUTED)
    window.empty:SetPoint("CENTER", history, "CENTER")
    window.empty:SetText(L["No whispers yet."])

    local send = UI.Button(window.conv, L["Send"], Send, 64)
    send:SetPoint("BOTTOMRIGHT", 0, 0)
    local input = UI.EditBox(window.conv, 26)
    input:SetPoint("BOTTOMLEFT", 0, 0)
    input:SetPoint("RIGHT", send, "LEFT", -6, 0)
    input:SetMaxLetters(255)
    ns.SetScript(input, "OnEnterPressed", "OnEnterPressed Whispers.lua:924", function(self)
        if strtrim(self:GetText() or "") == "" then self:ClearFocus() return end
        Send()
    end)
    ns.SetScript(input, "OnEscapePressed", "OnEscapePressed Whispers.lua:928", function(self) self:ClearFocus() end)
    -- focused by the Reply key: that key's letter arrives as the first char, Blizzard's own line
    -- never sees it, ours does - take it out again
    input:HookScript("OnChar", function(self, char)
        if not self.dropKeyChar then return end
        self.dropKeyChar = nil
        local text, pos = self:GetText(), self:GetCursorPosition()
        if pos >= #char and text:sub(pos - #char + 1, pos) == char then
            self:SetText(text:sub(1, pos - #char) .. text:sub(pos + 1))
            self:SetCursorPosition(pos - #char)
        end
    end)
    window.input, window.send = input, send
    history:SetPoint("BOTTOM", input, "TOP", 0, 8)

    -- Shift-click on an item (bags, chat, professions ...) while typing here puts the link into
    -- this line. Blizzard only fills its own chat lines: we follow after it, when none of them took it.
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        ns.Hook("Hook Whispers.lua:946", ChatFrameUtil, "InsertLink", function(link)
            if type(link) == "string" and input:HasFocus() then input:Insert(link) end
        end)
    end
end

-- Inner layout of list and conversation for the chosen list position
local function ArrangeInside()
    local layout = Layout()
    window.list:ClearAllPoints()
    window.conv:ClearAllPoints()
    if layout == "top" then
        window.list:SetPoint("TOPLEFT", 12, -40)
        window.list:SetPoint("TOPRIGHT", -12, -40)
        window.list:SetHeight(CELL.top)
        window.conv:SetPoint("TOPLEFT", window.list, "BOTTOMLEFT", 0, -12)
        window.conv:SetPoint("BOTTOMRIGHT", -12, 12)
    else
        window.list:SetPoint("TOPLEFT", 12, -40)
        window.list:SetPoint("BOTTOMLEFT", 12, 12)
        window.list:SetWidth(CELL.left)
        window.conv:SetPoint("TOPLEFT", window.list, "TOPRIGHT", 12, 0)
        window.conv:SetPoint("BOTTOMRIGHT", -12, 12)
    end
end

-- Font size of the history and the input line (setting whisperFontSize), chat's body text font
local function ApplyFont()
    if not window then return end
    local size = FONT_SIZES[ns.db.whisperFontSize] or FONT_SIZES.medium
    window.history:SetFont(ns.FontFor("text"), size, "")
    window.history:SetSpacing(LINE_SPACING)
    window.input:SetFont(ns.FontFor("text"), size, "")
    -- larger text: input line and button grow with it
    local height = math.max(26, size + 12)
    window.input:SetHeight(height)
    window.send:SetHeight(height)
    -- Blizzard's message frame only re-lays existing lines on the next message: show them again
    if window:IsShown() then Refresh() end
end
ns.ApplyWhisperFont = ApplyFont

-- typing in the whisper window (other shift-click users, like the auction house, step back)
function ns.WhisperTyping() return window and window.input:HasFocus() or false end

function ns.ToggleWhispers(show)
    if not window then Build() end
    if show == nil then show = not window:IsShown() end
    if show then
        if not window.fontApplied then ApplyFont(); window.fontApplied = true end
        ArrangeInside()
        Place()
        window:Show()
    else
        window:Hide()
    end
end

-- Speech bubble left of the chat's copy button: visible with the chat tabs, and always while
-- something is unread or the window is open.
local function BuildBubble()
    local anchor = ChatAnchor()
    if not anchor then return end
    UI = ns.UI
    bubble = CreateFrame("Button", nil, anchor)
    bubble:SetSize(18, 18)
    bubble:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -24, -2)
    bubble:SetFrameStrata("MEDIUM")
    bubble.icon = UI.Icon(bubble, "Whisper", 14)
    bubble.icon:SetPoint("CENTER")
    bubble.pulse = bubble.icon:CreateAnimationGroup()
    bubble.pulse:SetLooping("BOUNCE")
    local fade = bubble.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.35)
    fade:SetDuration(0.7)
    bubble.badge = CreateFrame("Frame", nil, bubble)
    bubble.badge:SetSize(14, 12)
    bubble.badge:SetPoint("TOPRIGHT", 7, 5)
    UI.Box(bubble.badge, { GOLD[1], GOLD[2], GOLD[3], 1 }, true)
    bubble.badge.text = ns.CreateText(bubble.badge, 9, "CENTER", nil, "bold")
    bubble.badge.text:SetPoint("CENTER", 0, 0)
    bubble.badge.text:SetTextColor(0.1, 0.07, 0.02)
    bubble.badge.text:SetShadowOffset(0, 0)
    bubble.badge:Hide()
    ns.SetScript(bubble, "OnEnter", "OnEnter Whispers.lua:1031", function(self)
        self.icon:SetVertexColor(unpack(UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(L["Whisper"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(bubble, "OnLeave", "OnLeave Whispers.lua:1037", function()
        GameTooltip:Hide()
        UpdateBubble()
    end)
    ns.SetScript(bubble, "OnClick", "OnClick Whispers.lua:1041", function() ns.ToggleWhispers() end)
    -- follow the chat tabs' fade, but stay while unread or open
    ns.NewTicker("Timer Whispers.lua:1043", 0.1, function()
        if not bubble:IsShown() then return end
        local tabs = GeneralDockManager and GeneralDockManager:GetAlpha() or 1
        local want = (TotalUnread() > 0 or (window and window:IsShown())) and 1 or tabs
        if math.abs(bubble:GetAlpha() - want) > 0.01 then bubble:SetAlpha(want) end
        bubble:EnableMouse(want > 0.5)
    end)
end

-- Hide whispers in the normal chat (option): the window has them
local HIDE_EVENTS = { "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM" }
local function HideInChat()
    return Enabled() and ns.db.whisperHideInChat == true
end
-- Blizzard remembers who to answer (R = reply, Tab = next person) only for whispers it shows in
-- the chat: for the hidden ones we tell it ourselves
local TELL_TYPE = { CHAT_MSG_WHISPER = "WHISPER", CHAT_MSG_BN_WHISPER = "BN_WHISPER" }
for _, event in ipairs(HIDE_EVENTS) do
    -- a secret text (instances) never reaches the window: then it must stay in the chat
    ChatFrame_AddMessageEventFilter(event, function(_, ev, text, sender)
        if issecretvalue(text) or issecretvalue(sender) then return false end
        if not HideInChat() then return false end
        local tellType = TELL_TYPE[ev]
        if tellType and sender and sender ~= "" and ChatFrameUtil and ChatFrameUtil.SetLastTellTarget then
            ChatFrameUtil.SetLastTellTarget(sender, tellType)
        end
        return true
    end)
end

function ns.ApplyWhispers()
    local on = Enabled()
    -- Blizzard's own whisper tabs would show everything twice
    ns.LookCVar("whisperMode", on and "inline" or nil)
    if on and not bubble then BuildBubble() end
    if bubble then bubble:SetShown(on) end
    if not on and window then window:Hide() end
    if window and window:IsShown() then
        ArrangeInside()
        Place()
    end
    offset = 0
    Refresh()
end

for _, event in ipairs(HIDE_EVENTS) do ns:On(event, "Whispers.lua:1088", OnWhisper) end

-- Reply (R) and Re-Whisper (Shift-R) with the manager on: answer in our window, on the tab of
-- that person, so you always see who you write to. Blizzard opens its chat line first (if it
-- knows someone); taking the focus closes it again. Unknown person (secret, never stored):
-- Blizzard's line stays.
local function AnswerIn(key)
    if not Enabled() or not key then return end
    local convo = Convos()[key]
    if not convo then return end
    convo.closed = nil
    ns.ToggleWhispers(true)
    Select(key)
    local input = window.input
    input.dropKeyChar = true
    input:SetFocus()
    -- a key without a letter (F5, mouse button) sends no char: forget it right after this frame
    ns.After("Timer Whispers.lua:1105", 0, function() input.dropKeyChar = nil end)
end
-- Keybinds "Next whisper" / "Previous whisper" (Options > Keybindings > MeredanUI): the next or
-- previous tab, window open, cursor in the input. Bindings don't fire while you type in a field.
function MeredanUI_CycleWhispers(dir)
    if not Enabled() then return end
    local list = OpenList()
    if #list == 0 then return end
    local at = 0
    local selected = Store().selected
    for i, key in ipairs(list) do if key == selected then at = i end end
    -- closed window: the key first opens the tab you were on
    if at == 0 then
        at = dir > 0 and 1 or #list
    elseif window and window:IsShown() then
        at = (at - 1 + dir) % #list + 1
    end
    AnswerIn(list[at])
end

if ChatFrameUtil and ChatFrameUtil.ReplyTell then
    ns.Hook("Hook Whispers.lua:1126", ChatFrameUtil, "ReplyTell", function() AnswerIn(lastInbound) end)
end
if ChatFrameUtil and ChatFrameUtil.ReplyTell2 then
    ns.Hook("Hook Whispers.lua:1129", ChatFrameUtil, "ReplyTell2", function() AnswerIn(lastOutbound) end)
end
ns:On("BN_FRIEND_INFO_CHANGED", "Whispers.lua:1131", function() if window and window:IsShown() then ShowConvo() end end)
ns:On("PLAYER_LOGIN", "Whispers.lua:1132", function()
    ns.After("Timer Whispers.lua:1133", 0, ns.ApplyWhispers) -- after the chat's anchor exists
end)

-- Preview (/mui t, Whisper page): sample conversations, nothing is saved
local function DemoLine(ago, inbound, text) return { time() - ago, inbound, text } end
ns.WhisperDemo = {
    Start = function()
        local was = Enabled()
        -- made-up players (Forever names have a last name), so a screenshot shows nobody real
        local tea = "|cffffffff|Hitem:7676::::::::60:::::|h[Thistle Tea]|h|r"
        demo = { convos = {
            ["p:Elara Dawnmere"] = { name = "Elara Dawnmere", class = "MAGE", unread = 0, last = time(),
                detail = LEVEL .. " 34 Mage  ·  Shadowfang Keep", lines = {
                DemoLine(420, true, "hey, still need a tank for Shadowfang?"), DemoLine(400, false, "yes! we are 4, invite incoming"),
                DemoLine(380, true, "great, on my way"), DemoLine(200, true, "at the entrance now"),
                DemoLine(190, false, "perfect, bring some " .. tea .. " if you have"), DemoLine(60, true, "got 5, see you inside") } },
            ["b:Kolja#2817"] = { name = "Kolja", tag = "Kolja#2817", bn = true, unread = 1, last = time() - 600, lines = {
                DemoLine(900, true, "you on tonight?"), DemoLine(840, false, "yep, after this dungeon"),
                DemoLine(600, true, "need anything from the AH?") } },
            ["p:Brann Holt"] = { name = "Brann Holt", class = "WARRIOR", unread = 2, last = time() - 3000, lines = {
                DemoLine(3100, true, "thx for the port!"), DemoLine(3000, true, "owe you one") } },
            ["p:Sira Vex"] = { name = "Sira Vex", class = "ROGUE", unread = 0, last = time() - 5000, lines = {
                DemoLine(5000, true, "wts " .. tea .. " 3g") } },
            ["p:Mara Lightwell"] = { name = "Mara Lightwell", class = "PRIEST", unread = 0, last = time() - 7000, lines = {
                DemoLine(7000, true, "gn :)") } },
        }, selected = "p:Elara Dawnmere" }
        demo.wasOn = was
        if not bubble then BuildBubble() end
        if bubble then bubble:Show() end
        ns.ToggleWhispers(true)
    end,
    Stop = function()
        if not demo then return end
        local was = demo.wasOn
        demo = nil
        if window then window:Hide() end
        if bubble then bubble:SetShown(was) end
        Refresh()
    end,
    IsActive = function() return demo ~= nil end,
}
