-- Gossip window (WoW Forever): replaces Blizzard's gossip frame - greeting, quests and dialog options.
-- Two sources: GOSSIP_SHOW (C_GossipInfo) and QUEST_GREETING (quest-only NPCs, legacy API).
-- Blizzard still decides whether its frame opens (it may auto-pick a single option); we only show
-- when its hidden-parked frame IsShown afterwards. Closing ours ends the conversation.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local WIDTH, PAD = 520, 18
local ROW_H, ROW_GAP = 40, 6

local hidden = CreateFrame("Frame")
hidden:Hide()

local window, list, greeting
local rows, headers = {}, {}
local source -- "gossip" or "greeting"
local serverClosed = false -- GOSSIP_CLOSED hid the window: the game ended the gossip already

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.gossipWindow ~= false
        and not ns.OtherAddon(ns.NPC_ADDONS) -- e.g. Immersion: ours stays off
end

-- Content -----------------------------------------------------------------------------------------

local function QuestRow(info, active)
    -- "!" new quest, yellow "?" ready to turn in, grey "?" not complete yet
    local complete = info.isComplete
    local sign = active and "?" or "!"
    local color = (active and not complete) and { 0.55, 0.55, 0.55 } or { 1, 0.82, 0 }
    local level = info.questLevel and info.questLevel > 0 and L["Level %d"]:format(info.questLevel) or ""
    return { sign = sign, signColor = color, text = info.title or "", level = level,
        muted = (active and not complete) or info.isTrivial, onClick = info.onClick }
end

local function Collect()
    local quests, options = {}, {}
    local text
    if source == "greeting" then
        text = GetGreetingText()
        -- Like Blizzard's greeting: title/status per index, level via quest ID
        local function Level(questID)
            return questID and C_QuestLog.GetQuestDifficultyLevel and C_QuestLog.GetQuestDifficultyLevel(questID)
        end
        for i = 1, GetNumActiveQuests() do
            local title, complete = GetActiveTitle(i)
            quests[#quests + 1] = QuestRow({ title = title, questLevel = Level(GetActiveQuestID and GetActiveQuestID(i)),
                isComplete = complete, isTrivial = IsActiveQuestTrivial and IsActiveQuestTrivial(i),
                onClick = function() SelectActiveQuest(i) end }, true)
        end
        for i = 1, GetNumAvailableQuests() do
            local trivial, _, _, _, questID = GetAvailableQuestInfo(i)
            quests[#quests + 1] = QuestRow({ title = GetAvailableTitle(i), questLevel = Level(questID),
                isTrivial = trivial, onClick = function() SelectAvailableQuest(i) end }, false)
        end
    else
        text = C_GossipInfo.GetText()
        for _, info in ipairs(C_GossipInfo.GetActiveQuests() or {}) do
            local questID = info.questID
            info.onClick = function() C_GossipInfo.SelectActiveQuest(questID) end
            quests[#quests + 1] = QuestRow(info, true)
        end
        for _, info in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
            local questID = info.questID
            info.onClick = function() C_GossipInfo.SelectAvailableQuest(questID) end
            quests[#quests + 1] = QuestRow(info, false)
        end
        local list = C_GossipInfo.GetOptions() or {}
        table.sort(list, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
        for _, option in ipairs(list) do
            local index = option.orderIndex
            options[#options + 1] = { text = option.name or "", icon = option.overrideIconID or option.icon,
                onClick = function() C_GossipInfo.SelectOptionByIndex(index) end }
        end
    end
    return text or "", quests, options
end

-- Trainer names ------------------------------------------------------------------------------------
-- A profession trainer names who teaches the next rank: that name becomes a link to a map pin

local LANG = { deDE = "de", frFR = "fr", esES = "es", esMX = "es", ptBR = "pt" }
local trainers -- { name, entry }, longest name first

local function Trainers()
    if trainers then return trainers end
    trainers = {}
    local locale = GetLocale()
    local lang = LANG[locale]
    local english = locale == "enUS" or locale == "enGB"
    for _, entry in ipairs(ns.PROFESSION_TRAINERS or {}) do
        local name = lang and entry[lang] or entry[1]
        -- "Una" is also an ordinary word in Spanish, Portuguese and Italian
        if english or #name > 3 then trainers[#trainers + 1] = { name = name, entry = entry } end
    end
    table.sort(trainers, function(a, b) return #a.name > #b.name end)
    return trainers
end

-- letters incl. the bytes of accented ones
local function IsLetter(text, i)
    local byte = i >= 1 and text:byte(i)
    return byte and (byte >= 128 or text:sub(i, i):find("%w") ~= nil) or false
end

local function FindName(text, name)
    local from, to = text:find(name, 1, true)
    while from do
        if not IsLetter(text, from - 1) and not IsLetter(text, to + 1) then return from, to end
        from, to = text:find(name, to + 1, true)
    end
end

local function LinkTrainers(text)
    if not ns.Readable(text) or text == "" then return text, false end
    local UI = ns.UI
    local speaker = ns.Plain(UnitName("npc"))
    local hits, profession = {}, nil
    for i, t in ipairs(Trainers()) do
        if t.name == speaker then profession = t.entry.p end
        local from, to = FindName(text, t.name)
        if from and t.name ~= speaker then
            local free = true
            for _, hit in ipairs(hits) do
                if from <= hit.to and to >= hit.from then free = false end
            end
            if free then hits[#hits + 1] = { from = from, to = to, index = i } end
        end
    end
    -- "His name's Rotgath": a trainer naming a colleague of the same profession by first name; only the
    -- first one in the text (the next may just be mentioned), a namesake on this map wins
    if #hits == 0 and profession then
        local here = C_Map.GetBestMapForUnit("player")
        local best
        for i, t in ipairs(Trainers()) do
            local first = not t.entry.titled and t.entry.p == profession and t.name ~= speaker and t.name:match("^(%S+)%s")
            local from, to
            if first and #first > 3 then from, to = FindName(text, first) end
            if from and (not best or from < best.from or from == best.from and t.entry[2] == here) then
                best = { from = from, to = to, index = i }
            end
        end
        hits[1] = best
    end
    table.sort(hits, function(a, b) return a.from > b.from end) -- back to front: positions stay valid
    local c = UI.ACCENT
    for _, hit in ipairs(hits) do
        text = ("%s|cff%02x%02x%02x|Haddon:MeredanUI:trainer:%d|h%s%s|h|r%s"):format(text:sub(1, hit.from - 1),
            math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), hit.index, UI.IconMarkup("Pin", 13, c, -5), -- -5: centred on the letters (measured; the line spacing lifts it)
            text:sub(hit.from, hit.to), text:sub(hit.to + 1))
    end
    return text, #hits > 0
end

local function TrainerOf(link)
    local index = link and link:match("^addon:MeredanUI:trainer:(%d+)")
    return index and Trainers()[tonumber(index)]
end

local function ShowTrainer(t)
    local map, x, y = t.entry[2], t.entry[3], t.entry[4]
    if C_Map.CanSetUserWaypointOnMap(map) then
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    if ns.OpenWorldMap and not InCombatLockdown() then
        ns.OpenWorldMap(map)
    else
        ns.Print(L["Map pin set: %s"], t.name)
    end
end

-- Rows -------------------------------------------------------------------------------------------

local function Row(i)
    if rows[i] then return rows[i] end
    local UI = ns.UI
    local row = CreateFrame("Button", nil, list.child)
    row:SetHeight(ROW_H)
    row.bg = UI.Box(row, ns.PARCHMENT_CARD)
    row.sign = UI.Text(row, 17, "CENTER")
    row.sign:SetPoint("LEFT", 10, 0)
    row.sign:SetWidth(20)
    local holder = CreateFrame("Frame", nil, row)
    holder:SetSize(20, 20)
    holder:SetPoint("LEFT", 10, 0)
    ns.AddItemFrame(holder, nil, 1)
    row.iconHolder = holder
    row.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, row.icon, nil, 1)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.right = UI.Text(row, 11, "RIGHT", UI.MUTED)
    row.right:SetPoint("RIGHT", -12, 0)
    row.arrow = UI.Icon(row, "ChevronDown", 10, UI.MUTED)
    row.arrow:SetPoint("RIGHT", -12, 0)
    row.arrow:SetRotation(math.pi / 2)
    row.text = UI.Text(row, 13, "LEFT")
    row.text:SetPoint("LEFT", 42, 0)
    row.text:SetPoint("RIGHT", row.right, "LEFT", -10, 0)
    ns.SetScript(row, "OnEnter", "OnEnter Gossip.lua:202", function(self) self.bg:SetColorTexture(unpack(ns.PARCHMENT_CARD_HOVER)) end)
    ns.SetScript(row, "OnLeave", "OnLeave Gossip.lua:203", function(self) self.bg:SetColorTexture(unpack(ns.PARCHMENT_CARD)) end)
    ns.SetScript(row, "OnClick", "OnClick Gossip.lua:204", function(self)
        PlaySound(SOUNDKIT.IG_QUEST_LIST_SELECT)
        if self.onClick then self.onClick() end
    end)
    rows[i] = row
    return row
end

local function Header(i)
    if headers[i] then return headers[i] end
    local header = ns.UI.Heading(list.child, 12, "LEFT")
    headers[i] = header
    return header
end

local function Layout()
    if not (window and window:IsShown()) then return end
    local UI = ns.UI
    local text, quests, options = Collect()
    local width = list:GetWidth()
    greeting:SetWidth(width)
    local linked
    text, linked = LinkTrainers(text)
    greeting:SetText(text)
    list.child:EnableMouse(linked)
    greeting:SetShown(text ~= "")
    local y = text ~= "" and (greeting:GetStringHeight() + 18) or 0
    local r, h = 0, 0
    local function Section(title, entries, isQuest)
        if #entries == 0 then return end
        h = h + 1
        local header = Header(h)
        header:SetText(title)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", 0, -y)
        header:Show()
        y = y + 20
        for _, entry in ipairs(entries) do
            r = r + 1
            local row = Row(r)
            row.onClick = entry.onClick
            row.sign:SetShown(isQuest)
            row.iconHolder:SetShown(not isQuest)
            row.arrow:SetShown(not isQuest)
            row.right:SetShown(isQuest)
            if isQuest then
                row.sign:SetText(entry.sign)
                row.sign:SetTextColor(unpack(entry.signColor))
                row.right:SetText(entry.level)
            else
                row.icon:SetTexture(entry.icon or 132053)
            end
            row.text:SetText(entry.text)
            row.text:SetTextColor(unpack(entry.muted and UI.MUTED or UI.TEXT))
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", list.child, "RIGHT")
            row:Show()
            y = y + ROW_H + ROW_GAP
        end
        y = y + 12
    end
    Section(L["Quests"], quests, true)
    Section(L["Conversation"], options, false)
    for i = r + 1, #rows do rows[i]:Hide() end
    for i = h + 1, #headers do headers[i]:Hide() end
    list:SetContentHeight(y)
end

-- Window ----------------------------------------------------------------------------------------

local function CreateWindow()
    local UI = ns.UI
    window = ns.CreateNpcWindow("MeredanUIGossip", WIDTH, ns.NPC_HEIGHT, "gossip")
    window.replaceable = true -- quest/merchant/trainer windows replace gossip instead of docking beside it
    ns.WatchBlizzardFrame(window, function() return source == "greeting" and QuestFrame or GossipFrame end)
    -- One parchment for all content (like the quest window)
    local paper = ns.CreateParchmentPanel(window)
    paper:SetPoint("TOPLEFT", PAD, -ns.NPC_HEADER_BOTTOM - 22)
    paper:SetPoint("BOTTOMRIGHT", -PAD, 56)
    list = UI.ScrollArea(paper)
    list:SetPoint("TOPLEFT", 34, -30)
    list:SetPoint("BOTTOMRIGHT", -40, 28)
    greeting = UI.Text(list.child, 14, "LEFT", ns.PARCHMENT_TEXT)
    greeting:SetPoint("TOPLEFT")
    greeting:SetWordWrap(true)
    greeting:SetSpacing(4)
    list.child:SetHyperlinksEnabled(true)
    ns.SetScript(list.child, "OnHyperlinkClick", "OnHyperlinkClick Gossip.lua", function(_, link)
        local t = TrainerOf(link)
        if t then ShowTrainer(t) end
    end)
    ns.SetScript(list.child, "OnHyperlinkEnter", "OnHyperlinkEnter Gossip.lua", function(self, link)
        local t = TrainerOf(link)
        local zone = t and C_Map.GetMapInfo(t.entry[2])
        if not zone then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT")
        GameTooltip:SetText(("%s  |cffffffff%.1f, %.1f|r"):format(zone.name, t.entry[3], t.entry[4])) -- like the map
        GameTooltip:Show()
    end)
    ns.SetScript(list.child, "OnHyperlinkLeave", "OnHyperlinkLeave Gossip.lua", GameTooltip_Hide)
    local goodbye = UI.Button(window, GOODBYE or "Goodbye", function() window:Hide() end, 110)
    goodbye:SetHeight(30)
    goodbye:SetPoint("BOTTOMRIGHT", -PAD, 16)
    ns.HookScript(window, "OnShow", "OnShow Gossip.lua:308", function()
        PlaySound(SOUNDKIT.IG_QUEST_LIST_OPEN)
        list:ScrollToTop()
        Layout()
    end)
    ns.HookScript(window, "OnHide", "OnHide Gossip.lua:313", function()
        PlaySound(SOUNDKIT.IG_QUEST_LIST_CLOSE)
        -- The game already closed the gossip (an option opened the bank, a vendor ...): ending the
        -- interaction now would close that next window right away
        if serverClosed then
            serverClosed = false
            return
        end
        -- Only end our own, still running interaction (otherwise it would hit the next NPC)
        if source == "greeting" then
            if ns.StillInteracting("QuestGiver", QuestFrame) then CloseQuest() end
        elseif ns.StillInteracting("Gossip", GossipFrame) then
            C_GossipInfo.CloseGossip()
        end
    end)
end

-- Show ours only if Blizzard's frame actually opened (checked one frame later)
local function ShowFor(kind, blizzard, unit)
    ns.After("Timer Gossip.lua:332", 0, function()
        if not (blizzard and blizzard:IsShown()) then return end
        source = kind
        window:SetNpc(unit)
        if window:IsShown() then Layout() else window:Show() end
    end)
end

ns:On("PLAYER_LOGIN", "Gossip.lua:340", function()
    if not Enabled() or not GossipFrame then return end
    CreateWindow()
    -- Park invisibly: Blizzard only checks IsShown, and OnShow/OnHide do not fire while parked
    GossipFrame:SetParent(hidden)
    ns:On("GOSSIP_SHOW", "Gossip.lua:345", function() ShowFor("gossip", GossipFrame, "npc") end)
    ns:On("GOSSIP_CLOSED", "Gossip.lua:346", function()
        if source == "gossip" and window:IsShown() then
            serverClosed = true
            window:Hide()
        end
    end)
    ns.OnQuestsChanged("Gossip.lua:352", function() if window:IsShown() then Layout() end end)
    -- Quest-only NPCs greet via Blizzard's QuestFrame, which NPC/Quest.lua parks
    ns:On("QUEST_GREETING", "Gossip.lua:354", function() ShowFor("greeting", QuestFrame, "questnpc") end)
    ns:On("QUEST_FINISHED", "Gossip.lua:355", function() if source == "greeting" and window:IsShown() then window:Hide() end end)
    for _, event in ipairs({ "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE" }) do
        -- Quest picked: close the greeting without ending the quest interaction
        ns:On(event, "Gossip.lua:358", function()
            if source == "greeting" and window:IsShown() then
                source = nil
                window:Hide()
            end
        end)
    end
end)

ns.GossipWindowEnabled = Enabled
