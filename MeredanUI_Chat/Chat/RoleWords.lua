-- Role words in chat: "need tank, heal" -> (shield) tank, (plus) heal in role colours.
-- Whole words only, original spelling kept. Links, textures and coloured spans stay untouched
-- (the LFG tag from Chat/LFGHighlight.lua and item links included). Secret text is skipped.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local EVENTS = {
    "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
}

local ROLES = {
    TANK = { icon = "RoleTank", hex = "5fa0ff" },
    HEALER = { icon = "RoleHeal", hex = "5fd16b" },
    DAMAGER = { icon = "RoleDamage", hex = "ff6a5a" },
}
for _, role in pairs(ROLES) do
    local h = role.hex
    role.color = { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end

-- lowercase word -> role
local WORDS = {
    tank = "TANK", tanks = "TANK", maintank = "TANK", mt = "TANK",
    healer = "HEALER", healers = "HEALER", heal = "HEALER", heals = "HEALER",
    heiler = "HEALER", heilerin = "HEALER",
    dps = "DAMAGER", dd = "DAMAGER", dds = "DAMAGER",
}

local prefix = {} -- role .. size -> icon + colour code

-- Icon follows the chat font size; yOffset -3: centred on the text in chat. Icon set from the
-- settings (flat/3D, like the group frames); 3D icons have their colour baked in.
local function IconSize()
    local font = ChatFrame1 and select(2, ChatFrame1:GetFont())
    return math.max(12, math.floor((font or 14) + 0.5))
end
local function RoleIcon(role)
    local r = ROLES[role]
    if ns.Icons3D() then return ns.UI.IconMarkup(r.icon .. "3D", IconSize(), { 1, 1, 1 }, -3) end
    return ns.UI.IconMarkup(r.icon, IconSize(), r.color, -3)
end

local function Prefix(role)
    local key = role .. IconSize() .. (ns.Icons3D() and "3D" or "")
    if not prefix[key] then prefix[key] = RoleIcon(role) .. "|cff" .. ROLES[role].hex end
    return prefix[key]
end

-- "2dps" counts too: digits stay in front of the icon
local function Word(word)
    local digits, rest = word:match("^(%d*)(%a+)$")
    local role = rest and WORDS[rest:lower()]
    if not role then return nil end
    return digits .. Prefix(role) .. rest .. "|r"
end

local function Plain(text) return (text:gsub("%w+", Word)) end

-- Escape sequences that end at a closing code: everything up to it stays as it is
local CLOSE = { H = "|h", T = "|t", A = "|a", K = "|k" }

local function Highlight(text)
    if not text:find("%w") then return text end
    local out, pos, depth, len = {}, 1, 0, #text
    while pos <= len do
        local bar = text:find("|", pos, true)
        local plain = text:sub(pos, (bar or len + 1) - 1)
        if plain ~= "" then out[#out + 1] = depth == 0 and Plain(plain) or plain end
        if not bar then break end
        local code = text:sub(bar + 1, bar + 1)
        local stop
        if code == "c" then
            depth = depth + 1
            -- |cAARRGGBB or |cnNAME:
            stop = text:sub(bar + 2, bar + 2) == "n" and text:find(":", bar + 3, true) or bar + 9
        elseif code == "r" then
            depth = math.max(0, depth - 1)
            stop = bar + 1
        elseif code == "H" then
            local data = text:find("|h", bar + 2, true)            -- end of link data
            stop = data and select(2, text:find("|h", data + 2, true)) -- end of link text
        elseif CLOSE[code] then
            stop = select(2, text:find(CLOSE[code], bar + 2, true))
        else
            stop = bar + 1 -- "||" and anything unknown
        end
        stop = math.min(stop or len, len)
        out[#out + 1] = text:sub(bar, stop)
        pos = stop + 1
    end
    return table.concat(out)
end

local function Enabled() return ns.db.chatRoleWords ~= false end

-- Blizzard's own role icon in system lines ("X is now [shield] Tank.", written straight into the
-- chat, past the event filters): its atlas sits below the text. mUI's role icon instead, centred like
-- the role words (only the icon, the word keeps Blizzard's colour). Called from the chat's AddMessage.
local ATLAS_ROLE = { Tank = "TANK", Healer = "HEALER", DPS = "DAMAGER" }
function ns.ChatRoleAtlas(text)
    if not text:find("RoleIcon", 1, true) then return text end
    return (text:gsub("|A:UI%-LFG%-RoleIcon%-(%a+)%-Micro%-GroupFinder:[^|]*|a", function(kind)
        local role = ATLAS_ROLE[kind]
        return role and RoleIcon(role) or nil
    end))
end

function ns.ChatRoleWords(text)
    if not Enabled() or issecretvalue(text) or type(text) ~= "string" then return text end
    return Highlight(text)
end

local function Filter(_, _, message, ...)
    if not Enabled() or issecretvalue(message) or type(message) ~= "string" then return false, message, ... end
    return false, Highlight(message), ...
end

-- Loads after the other chat files (TOC): LFGHighlight and the spam brake must see the plain words
ns:On("PLAYER_LOGIN", "RoleWords.lua:122", function()
    local addFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    for _, event in ipairs(EVENTS) do addFilter(event, Filter) end
end)
