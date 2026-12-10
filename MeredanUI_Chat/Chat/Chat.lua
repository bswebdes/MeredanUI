-- Chat tweaks (ideas from "CodeName" by solowzrd):
--   Guild nickname: own guild messages get a "(Nick): " prefix (visible to everyone);
--   incoming "(Name): " prefixes are tinted in the sender's class color.
--   Remember last chat type/target per character across login/reload.
-- Midnight locks chat for addons in some situations (boss, M+, PvP); then we touch nothing.
-- C_ChatInfo.InChatMessagingLockdown() reports this, and incoming text may be secret there.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Chat") -- module MeredanUI_Chat

local CHAT_TYPES = { GUILD = true } -- chat types that get the nickname prefix
local MAX_LENGTH = 255

local function Nickname()
    local name = ns.root and ns.root.nickname
    if name and strtrim(name) ~= "" then return strtrim(name) end
end

local function Prefix()
    local name = Nickname()
    return name and ("(" .. name .. "): ")
end

local function Locked()
    return C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
end

local function ChatType(editBox)
    return editBox:GetAttribute("chatType") or editBox.chatType
end

local function StartsWith(text, prefix)
    return text:sub(1, #prefix) == prefix
end

-- Prepend the nickname on Enter. OnKeyDown fires before Blizzard's OnEnterPressed sends
-- the text. Slash commands are left alone.
local function OnKeyDown(editBox, key)
    if key ~= "ENTER" and key ~= "NUMPADENTER" then return end
    local prefix = Prefix()
    if not prefix or Locked() or not CHAT_TYPES[ChatType(editBox)] then return end
    local text = editBox:GetText() or ""
    if text == "" or text:find("^[/!#@?]") or StartsWith(text, prefix) then return end
    editBox:SetText((prefix .. text):sub(1, MAX_LENGTH))
end

-- Forever names ranked spell links "[Thunder Clap (Rank 3)]", but the server only accepts the plain
-- name and sends the link as bare text. Drop the rank from spell links on Enter; the tooltip still
-- shows it.
local function FixSpellLinks(editBox, key)
    if key ~= "ENTER" and key ~= "NUMPADENTER" then return end
    local text = editBox:GetText() or ""
    if text:sub(1, 1) == "/" or not text:find("|Hspell:", 1, true) then return end
    local fixed = text:gsub("(|Hspell:[^|]*|h%[[^%]]-) %([^%(%)]-%d+%)(%]|h)", "%1%2")
    if fixed ~= text then editBox:SetText(fixed) end
end

-- Strip the nickname from messages recalled via history (up/down arrow).
local function OnHistory(editBox, key)
    if key ~= "UP" and key ~= "DOWN" then return end
    local prefix = Prefix()
    if not prefix or Locked() then return end
    ns.After("Timer Chat.lua:52", 0, function()
        local text = editBox:GetText() or ""
        if StartsWith(text, prefix) then editBox:SetText(text:sub(#prefix + 1)) end
    end)
end

-- Sent lines survive /reload and logout; up/down walk them (like Prat). Blizzard's own history only
-- answers Alt+arrows, and without Alt mode (Chat/ChatExtras.lua) it stays silent, so mUI keeps its own
-- list: { type, to, msg } for chat lines (exact chat type and target, channels by name since numbers
-- can change), { cmd } for slash commands. Saved before the nickname is added. Secure commands
-- (/cast, /use, /target ...) are never saved: text put back by addon code counts as tainted and
-- Blizzard could block them. Battle.net whisper targets are only valid in the session they came from.
local SENT_LINES = 40
local walk = {} -- edit box -> { pos, type, tell, channel } while walking with up/down

local function SameEntry(a, b)
    return a and b and a.cmd == b.cmd and a.type == b.type and a.to == b.to and a.msg == b.msg
end

local function RecordSent(editBox, key)
    if key ~= "ENTER" and key ~= "NUMPADENTER" then return end
    local text = editBox:GetText() or ""
    if strtrim(text) == "" then return end
    local entry
    if text:sub(1, 1) == "/" then
        local command = text:match("^(/%S+)")
        if not command or (IsSecureCmd and IsSecureCmd(command)) then return end
        entry = { cmd = text }
    else
        local chatType = ChatType(editBox)
        if not chatType then return end
        entry = { type = chatType, msg = text }
        if chatType == "WHISPER" or chatType == "BN_WHISPER" then
            entry.to = editBox:GetAttribute("tellTarget")
        elseif chatType == "CHANNEL" then
            local target = editBox:GetAttribute("channelTarget")
            local _, name = GetChannelName(target or 0)
            entry.to = name or target
        end
    end
    local sent = ns.char.chatSent or {}
    ns.char.chatSent = sent
    -- older versions saved plain strings: keep them as commands (Blizzard parses "/g text" itself)
    for i, old in ipairs(sent) do
        if type(old) == "string" then sent[i] = { cmd = old } end
    end
    if not SameEntry(sent[#sent], entry) then sent[#sent + 1] = entry end
    while #sent > SENT_LINES do table.remove(sent, 1) end
    walk[editBox] = nil
end

local function SetChat(editBox, chatType, tell, channel)
    if tell then editBox:SetAttribute("tellTarget", tell) end
    if channel then editBox:SetAttribute("channelTarget", channel) end
    editBox:SetAttribute("chatType", chatType)
    if editBox.UpdateHeader then editBox:UpdateHeader() end
end

-- Puts an entry into the edit box; false when its target is gone (left channel, old BNet session)
local function Apply(editBox, entry)
    if type(entry) == "string" then entry = { cmd = entry } end
    if entry.cmd then
        editBox:SetText(entry.cmd)
        return true
    end
    if entry.type == "CHANNEL" then
        local id = GetChannelName(entry.to or 0)
        if not id or id == 0 then return false end
        SetChat(editBox, "CHANNEL", nil, id)
    elseif entry.type == "WHISPER" or entry.type == "BN_WHISPER" then
        if not entry.to then return false end
        if entry.type == "BN_WHISPER" and not BNet_GetBNetIDAccount(entry.to) then return false end
        SetChat(editBox, entry.type, entry.to)
    else
        SetChat(editBox, entry.type)
    end
    editBox:SetText(entry.msg or "")
    return true
end

local function OnArrow(editBox, key)
    if key ~= "UP" and key ~= "DOWN" then return end
    if ns.db.chatArrowKeys == false or Locked() then return end
    if AutoCompleteBox and AutoCompleteBox:IsShown() and AutoCompleteBox.parent == editBox then return end
    local sent = ns.char.chatSent or {}
    if #sent == 0 then return end
    local state = walk[editBox]
    if not state then
        -- remember where the player was, restored when walking back past the newest line
        state = { pos = #sent + 1, type = ChatType(editBox), tell = editBox:GetAttribute("tellTarget"),
            channel = editBox:GetAttribute("channelTarget") }
        walk[editBox] = state
    end
    local step = key == "UP" and -1 or 1
    local pos = state.pos
    repeat
        pos = pos + step
        if pos > #sent then
            state.pos = #sent + 1
            if state.type then SetChat(editBox, state.type, state.tell, state.channel) end
            editBox:SetText("")
            return
        end
        if pos < 1 then return end -- oldest line reached: stay
    until Apply(editBox, sent[pos])
    state.pos = pos
    editBox:SetCursorPosition(#editBox:GetText())
end

local function ResetHistoryPos(editBox) walk[editBox] = nil end

-- Save chat type (and target) on send, restore it on login.
local REMEMBER = {
    SAY = true, YELL = true, GUILD = true, OFFICER = true, PARTY = true, RAID = true,
    INSTANCE_CHAT = true, WHISPER = true, CHANNEL = true,
}
local pendingRestore = false

local function RememberChat(editBox, key)
    if key ~= "ENTER" and key ~= "NUMPADENTER" then return end
    if (editBox:GetText() or "") == "" then return end
    local chatType = ChatType(editBox)
    if not REMEMBER[chatType] then return end
    local target
    if chatType == "WHISPER" then
        target = editBox:GetAttribute("tellTarget")
    elseif chatType == "CHANNEL" then
        target = editBox:GetAttribute("channelTarget")
    end
    ns.char.lastChat = { type = chatType, target = target }
end

local function RestoreChat()
    local last = ns.char and ns.char.lastChat
    local editBox = ChatFrame1EditBox
    if not (last and editBox) then
        pendingRestore = false
        return
    end
    if Locked() or InCombatLockdown() then
        pendingRestore = true -- retry after combat / zone change
        return
    end
    if last.type == "WHISPER" and last.target then editBox:SetAttribute("tellTarget", last.target) end
    if last.type == "CHANNEL" and last.target then editBox:SetAttribute("channelTarget", last.target) end
    editBox:SetAttribute("chatType", last.type)
    editBox:SetAttribute("stickyType", last.type) -- Blizzard resets chatType to this on open
    if editBox.UpdateHeader then editBox:UpdateHeader() end
    pendingRestore = false
end

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "ZONE_CHANGED_NEW_AREA" }) do
    ns:On(event, "Chat.lua:204", function() if pendingRestore then RestoreChat() end end)
end

-- Incoming "(Name): text" -> tint Name in the sender's class color.
local function ColorNickname(_, _, message, author, ...)
    if issecretvalue(message) or issecretvalue(author) then return false, message, author, ... end
    local name, rest = message:match("^%(([^%(%)]+)%)(%s*:.*)$")
    if not name then return false, message, author, ... end
    local guid = select(10, ...) -- 12th chat event argument
    local class = guid and not issecretvalue(guid) and select(2, GetPlayerInfoByGUID(guid))
    local color = class and C_ClassColor.GetClassColor(class)
    if not color then return false, message, author, ... end
    return false, ("(%s)%s"):format(color:WrapTextInColorCode(name), rest), author, ...
end

-- Short channel header in the edit box: "[1]:" instead of "[1. General - Teldrassil]:".
-- Runs after Blizzard's UpdateHeader and resets the text insets.
local function ShortHeader(editBox)
    if ns.db.chatShortChannels == false or editBox:GetChatType() ~= "CHANNEL" then return end
    local header = _G[editBox:GetName() .. "Header"]
    local suffix = _G[editBox:GetName() .. "HeaderSuffix"]
    local localID = editBox:GetChannelTarget()
    if not (header and localID) then return end
    header:SetWidth(0)
    header:SetText(("[%s]: "):format(localID))
    if suffix then suffix:Hide() end
    local language = editBox.UpdateLanguageHeader and editBox:UpdateLanguageHeader() or 0
    editBox:SetTextInsets(15 + header:GetWidth() + language, 13, 0, 0)
end

-- Default tab names follow the client language. Chat windows keep the name from the language they
-- were created in (e.g. "Allgemein" on an English client), so Blizzard's default names in other
-- languages are renamed to this client's. Custom names are left alone. Non-Latin names as byte
-- escapes (Russian, Korean, Chinese): mUI's fonts have no glyphs for them.
local DEFAULT_TABS = {
    { frame = "ChatFrame1", global = "GENERAL", names = { "General", "Allgemein", "Général", "Generale",
        "Geral", "\208\158\208\177\209\137\208\184\208\185", "\236\157\188\235\176\152", "\231\187\188\229\144\136", "\231\182\156\229\144\136" } },
    { frame = "ChatFrame2", global = "COMBAT_LOG", names = { "Combat Log", "Kampflog", "Journal de combat",
        "Registro de combate", "Registro di combattimento", "Registro de Combate", "\208\150\209\131\209\128\208\189\208\176\208\187\32\208\177\208\190\209\143", "\236\160\132\237\136\172\32\234\184\176\235\161\157",
        "\230\136\152\230\150\151\232\174\176\229\189\149", "\230\136\176\233\172\165\231\180\128\233\140\132" } },
}
local function LocalizeTabNames()
    if not FCF_SetWindowName then return end
    for _, tab in ipairs(DEFAULT_TABS) do
        local frame, wanted = _G[tab.frame], _G[tab.global]
        local current = frame and GetChatWindowInfo(frame:GetID())
        if type(wanted) == "string" and current and current ~= wanted and tContains(tab.names, current) then
            FCF_SetWindowName(frame, wanted)
        end
    end
end

ns:On("PLAYER_LOGIN", "Chat.lua:256", function()
    LocalizeTabNames()
    local count = Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatWindows or NUM_CHAT_WINDOWS
    for i = 1, count do
        local editBox = _G["ChatFrame" .. i .. "EditBox"]
        if editBox then
            ns.HookScript(editBox, "OnKeyDown", "OnKeyDown Chat.lua:262", FixSpellLinks)
            ns.HookScript(editBox, "OnKeyDown", "OnKeyDown Chat.lua:262", RecordSent) -- before OnKeyDown adds the nickname
            ns.HookScript(editBox, "OnArrowPressed", "OnArrowPressed Chat.lua:263", OnArrow)
            ns.HookScript(editBox, "OnHide", "OnHide Chat.lua:264", ResetHistoryPos)
            ns.HookScript(editBox, "OnKeyDown", "OnKeyDown Chat.lua:265", OnKeyDown)
            ns.HookScript(editBox, "OnKeyDown", "OnKeyDown Chat.lua:266", OnHistory)
            ns.HookScript(editBox, "OnKeyDown", "OnKeyDown Chat.lua:267", RememberChat)
            if editBox.UpdateHeader then ns.Hook("Hook Chat.lua:268", editBox, "UpdateHeader", ShortHeader) end
        end
    end
    local addFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    addFilter("CHAT_MSG_GUILD", ColorNickname)
    -- Hide "changed/left/joined channel" spam on zone changes; other channel notices stay.
    -- Pitfall: on YOU_CHANGED Blizzard adds the channel to the chat frame (ChatFrame_CheckAddChannel,
    -- runs after filters). Swallowing it without adding mutes General/Trade, so add it here
    -- the same way Blizzard does (main frame, regional channels only).
    local CHANNEL_NOISE = { YOU_CHANGED = true, YOU_LEFT = true, YOU_JOINED = true }
    addFilter("CHAT_MSG_CHANNEL_NOTICE", function(frame, _, notice, _, _, _, _, _, channelID)
        if issecretvalue(notice) or not CHANNEL_NOISE[notice] then return false end
        if notice == "YOU_CHANGED" and frame == DEFAULT_CHAT_FRAME and channelID and C_ChatInfo.IsChannelRegionalForChannelID
            and C_ChatInfo.IsChannelRegionalForChannelID(channelID) then
            frame:AddChannel(C_ChatInfo.GetChannelShortcutForChannelID(channelID))
        end
        return true
    end)
    ns.After("Timer Chat.lua:286", 2, RestoreChat) -- after Blizzard's own chat setup
end)
