-- Chat bubbles in MUI style: flat dark box with 1px border, flat tail at Blizzard's tail position,
-- MUI font, optional class-colour line along the bottom (speaker matched via recent chat messages).
-- Bubbles are skinned via C_ChatBubbles.GetAllChatBubbles() (non-forbidden only).
-- In dungeons/raids bubbles are forbidden to addons; only the font applies there (shared ChatBubbleFont).
local _, ns = ...

local SCAN_INTERVAL = 0.15
local TAIL = ns.MEDIA .. "BubbleTail" -- triangle pointing down
local TAIL_W, TAIL_H = 18, 11
local skinned = setmetatable({}, { __mode = "k" })
local NINE_SLICE = {
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center",
}

local function Enabled() return ns.db and ns.db.chatBubbles ~= false end
local function ClassLineEnabled() return ns.db.chatBubbleClassColor ~= false end

-- Bubbles carry no sender: remember recent player messages and match the bubble text against
-- them. Ring buffer in parallel arrays (no per-message tables).
local RECENT_MAX, RECENT_TTL = 20, 10
local recentText, recentGUID, recentTime, recentNext = {}, {}, {}, 1

local function Remember(_, text, ...)
    if issecretvalue(text) or not text or text == "" then return end
    local guid = select(11, ...) -- 12th event argument (... starts at the 2nd)
    if issecretvalue(guid) or type(guid) ~= "string" or not guid:find("^Player%-") then return end
    recentText[recentNext], recentGUID[recentNext], recentTime[recentNext] = text, guid, GetTime()
    recentNext = recentNext % RECENT_MAX + 1
end

-- Newest match first: a recycled bubble with the same text belongs to the latest speaker
local function SpeakerColor(text)
    local now = GetTime()
    for step = 1, RECENT_MAX do
        local i = (recentNext - step - 1) % RECENT_MAX + 1
        local t = recentTime[i]
        if not t or now - t > RECENT_TTL then return nil end
        if recentText[i] == text then
            local class = select(2, GetPlayerInfoByGUID(recentGUID[i]))
            if issecretvalue(class) or not class then return nil end
            return C_ClassColor.GetClassColor(class)
        end
    end
end

local function ApplyFont()
    if not ChatBubbleFont then return end
    local _, size = ChatBubbleFont:GetFont()
    ChatBubbleFont:SetFont(ns.FontFor("text"), size or 14, "")
    ChatBubbleFont:SetShadowOffset(1, -1)
    ChatBubbleFont:SetShadowColor(0, 0, 0, 0.8)
end

local function Skin(frame)
    for _, key in ipairs(NINE_SLICE) do
        local piece = frame[key]
        if piece then piece:SetAlpha(0) end
    end
    if frame.Tail then frame.Tail:SetAlpha(0) end
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    -- small surface (B15): warm dark fill, black outline, lit material edge on top
    local r, g, b = 0.075, 0.062, 0.045
    bg:SetColorTexture(r, g, b, 1) -- same opacity as the tail (no seam)
    for _, edge in ipairs(ns.AddBorder(frame)) do edge:SetVertexColor(0, 0, 0, 1) end
    local m = ns.Material()
    for i, from in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
        local lit = frame:CreateTexture(nil, "BORDER")
        lit:SetColorTexture(1, 1, 1, 1)
        lit:SetHeight(ns.PixelSize())
        lit:SetPoint(from)
        lit:SetPoint(i == 1 and "TOPRIGHT" or "TOPLEFT", frame, "TOP")
        local faded, full = CreateColor(m.lit[1], m.lit[2], m.lit[3], 0), CreateColor(m.lit[1], m.lit[2], m.lit[3], 0.9)
        if i == 1 then lit:SetGradient("HORIZONTAL", faded, full) else lit:SetGradient("HORIZONTAL", full, faded) end
    end
    -- Tail: black triangle (border) behind a slightly smaller box-colored one; both cover the
    -- bottom border so box and tail blend into each other
    local px = ns.PixelSize()
    local outline = frame:CreateTexture(nil, "OVERLAY", nil, 1)
    outline:SetTexture(TAIL)
    outline:SetVertexColor(0, 0, 0, 1)
    outline:SetSize(ns.Snap(TAIL_W) + 3 * px, ns.Snap(TAIL_H) + 2 * px)
    local fill = frame:CreateTexture(nil, "OVERLAY", nil, 2)
    fill:SetTexture(TAIL)
    fill:SetVertexColor(r, g, b, 1)
    fill:SetSize(ns.Snap(TAIL_W), ns.Snap(TAIL_H))
    -- Class line inside the bottom edge, above the tail: the tail hangs below it and its top
    -- (which overlaps the box by 2px) is hidden behind the line, so the line runs unbroken
    local line = frame:CreateTexture(nil, "OVERLAY", nil, 3)
    line:SetColorTexture(1, 1, 1, 1)
    line:SetSnapToPixelGrid(false)
    line:SetTexelSnappingBias(0)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(2 * px)
    line:Hide()
    skinned[frame] = { outline = outline, fill = fill, line = line }
end

-- Bubbles are recycled: refresh only when the text changes. Unmatched text is retried on the
-- next scan (the chat event may arrive after the bubble)
local function UpdateLine(frame, skin)
    local fs = frame.String
    local text = fs and fs:GetText()
    if issecretvalue(text) or not text or not ClassLineEnabled() then
        skin.line:Hide()
        skin.text = nil
        return
    end
    if text == skin.text then return end
    local color = SpeakerColor(text)
    skin.text = color and text or nil
    if color then
        skin.line:SetVertexColor(color.r, color.g, color.b, 1)
        skin.line:Show()
    else
        skin.line:Hide()
    end
end

-- Hang our tail on Blizzard's (hidden) tail: it moves with it in the same frame (no jumps between
-- scans while the speaker moves). Only the height is ours: the top sits 2px inside the box.
local function PlaceTail(frame, tail)
    local blizz = frame.Tail
    local px = ns.PixelSize()
    local bottom, top = frame:GetBottom(), blizz and blizz:GetTop()
    for _, tex in ipairs({ tail.outline, tail.fill }) do
        tex:ClearAllPoints()
        if bottom and top then
            tex:SetPoint("TOP", blizz, "TOP", 0, bottom - top + 2 * px)
        else
            tex:SetPoint("TOP", frame, "BOTTOM", 0, 2 * px)
        end
    end
end

local function Scan()
    if not Enabled() then return end
    for _, bubble in ipairs(C_ChatBubbles.GetAllChatBubbles(false) or {}) do
        if not bubble:IsForbidden() then
            local frame = bubble:GetChildren()
            if frame and not frame:IsForbidden() then
                if not skinned[frame] then Skin(frame) end
                PlaceTail(frame, skinned[frame])
                UpdateLine(frame, skinned[frame])
            end
        end
    end
end

-- Bubbles only appear after say/yell/party chat: scan for a few seconds after such a message
-- instead of all the time
local BUBBLE_EVENTS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_PARTY" }
local PLAYER_EVENTS = { CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true }
local SCAN_WINDOW = 8
local scanUntil, scanTicker = 0, nil
local function ScanTick()
    Scan()
    if GetTime() > scanUntil and scanTicker then
        scanTicker:Cancel()
        scanTicker = nil
    end
end

ns:On("PLAYER_LOGIN", function()
    if not Enabled() or not C_ChatBubbles then return end
    ApplyFont()
    for _, event in ipairs(BUBBLE_EVENTS) do
        local remember = PLAYER_EVENTS[event]
        ns:On(event, function(...)
            if remember then Remember(...) end
            -- skin new bubbles at once (and next frame, if Blizzard creates it after the event):
            -- otherwise the original bubble flashes up until the first scan
            Scan()
            C_Timer.After(0, Scan)
            scanUntil = GetTime() + SCAN_WINDOW
            if not scanTicker then scanTicker = C_Timer.NewTicker(SCAN_INTERVAL, ScanTick) end
        end)
    end
end)
