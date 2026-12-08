-- Quest window (WoW Forever): replaces Blizzard's QuestFrame - accept, progress and reward pages;
-- the picked reward gets a Surf Green border. QuestFrame stays parked invisibly and still decides
-- WHEN it opens (item/area quests as popups etc.); ours only follows. QUEST_GREETING is handled by
-- NPC/Gossip.lua. Closing ends the quest interaction (CloseQuest).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local WIDTH, PAD = 520, 18
local CARD_H, CARD_GAP = 52, 8

local hidden = CreateFrame("Frame")
hidden:Hide()

local window, list, body, objHeader, objText, rewardHeader, extraLine, footerNote
local primary, secondary
local cards = {}
local mode       -- "detail", "progress", "complete"
local choice     -- picked reward index
local bestChoice -- choice with the highest vendor value (Comfort)

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.questWindow ~= false
        and not ns.OtherAddon(ns.NPC_ADDONS) -- e.g. Immersion: ours stays off
end

local function QualityColor(quality)
    if quality then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        if r then return r, g, b end
    end
    return 1, 1, 1
end

-- Reward cards ------------------------------------------------------------------------------------

local function Card(i)
    if cards[i] then return cards[i] end
    local UI = ns.UI
    local card = CreateFrame("Button", nil, list.child)
    card:SetHeight(CARD_H)
    card.bg = UI.Box(card, ns.PARCHMENT_CARD)
    card.pick = ns.AddBorder(card, true)
    for _, edge in ipairs(card.pick) do
        edge:SetVertexColor(unpack(UI.ACCENT))
        edge:Hide()
    end
    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(38, 38)
    holder:SetPoint("LEFT", 7, 0)
    ns.AddSlotBackground(holder)
    card.border = ns.AddItemFrame(holder, nil, 2)
    card.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, card.icon, nil, 2)
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.count = ns.CreateText(holder, 11, "RIGHT", "OUTLINE")
    card.count:SetPoint("BOTTOMRIGHT", -2, 2)
    card.name = UI.Text(card, 13, "LEFT")
    card.name:SetPoint("TOPLEFT", holder, "TOPRIGHT", 10, -3)
    card.name:SetPoint("RIGHT", -8, 0)
    card.sub = UI.Text(card, 11, "LEFT", UI.MUTED)
    card.sub:SetPoint("BOTTOMLEFT", holder, "BOTTOMRIGHT", 10, 3)
    card.sub:SetPoint("RIGHT", -8, 0)
    -- Comfort: gold coin badge on the icon's top left corner for the choice with the highest vendor value
    local badge = CreateFrame("Frame", nil, card)
    badge:SetSize(18, 18)
    badge:SetPoint("CENTER", holder, "TOPLEFT", 2, -2)
    badge:SetFrameLevel(holder:GetFrameLevel() + 5)
    card.coin = badge:CreateTexture(nil, "OVERLAY")
    card.coin:SetAllPoints()
    card.coin:SetTexture(237618) -- interface/moneyframe/ui-goldicon
    card.coin:Hide()
    -- upgrade arrow like the bags' (any gain counts), top right: the coin has the top left
    card.upgrade = CreateFrame("Frame", nil, card)
    card.upgrade:SetSize(18, 18)
    card.upgrade:SetPoint("CENTER", holder, "TOPRIGHT", -2, -2)
    card.upgrade:SetFrameLevel(holder:GetFrameLevel() + 5)
    local shadow = UI.Icon(card.upgrade, "Upgrade", 18, { 0, 0, 0, 0.9 })
    shadow:SetPoint("CENTER", 1, -1)
    shadow:SetDrawLayer("OVERLAY", 1)
    local arrow = UI.Icon(card.upgrade, "Upgrade", 18, ns.UPGRADE_COLOR)
    arrow:SetPoint("CENTER")
    arrow:SetDrawLayer("OVERLAY", 2)
    card.upgrade:Hide()
    ns.SetScript(card, "OnEnter", "OnEnter Quest.lua:73", function(self)
        self.bg:SetColorTexture(unpack(ns.PARCHMENT_CARD_HOVER))
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetQuestItem(self.kind, self.index)
        if self.coin:IsShown() then GameTooltip:AddLine(L["Highest sell value"], 1, 0.82, 0) end
        ns.ShowItemCompare(GameTooltip)
        GameTooltip:Show()
        self.UpdateTooltip = self:GetScript("OnEnter") -- refresh compare when shift changes while hovering
    end)
    ns.SetScript(card, "OnLeave", "OnLeave Quest.lua:82", function(self)
        self.bg:SetColorTexture(unpack(ns.PARCHMENT_CARD))
        GameTooltip:Hide()
    end)
    ns.SetScript(card, "OnClick", "OnClick Quest.lua:86", function(self)
        if HandleModifiedItemClick(GetQuestItemLink(self.kind, self.index)) then return end
        if self.kind == "choice" then
            choice = self.index
            window.Layout()
        end
    end)
    cards[i] = card
    return card
end

local function SubLine(link, count)
    local parts = {}
    if link then
        local _, itemType, subType, equipLoc, _, classID = C_Item.GetItemInfoInstant(link)
        if classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor then
            if subType and subType ~= "" then parts[#parts + 1] = subType end
            local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
            if slot and slot ~= subType then parts[#parts + 1] = slot end
        elseif itemType then
            parts[#parts + 1] = itemType
        end
    end
    if count and count > 1 then parts[#parts + 1] = L["%d per purchase"]:format(count) end
    return table.concat(parts, " · ")
end

-- Build -------------------------------------------------------------------------------------------

local function ItemEntries(kind, num)
    local entries = {}
    for i = 1, num do
        local name, texture, count, quality, isUsable = GetQuestItemInfo(kind, i)
        if name then
            local link = GetQuestItemLink(kind, i)
            entries[#entries + 1] = { kind = kind, index = i, name = name, texture = texture, count = count,
                quality = quality, usable = isUsable, sub = SubLine(link, count) }
        end
    end
    return entries
end

-- Index of the choice reward worth the most at a vendor (nil: not shown / unknown / all worthless)
local function BestChoice(choices)
    if #choices < 2 or (ns.db and ns.db.questBestReward == false) then return nil end
    local best, bestValue = nil, 0
    for _, item in ipairs(choices) do
        local link = GetQuestItemLink(item.kind, item.index)
        local price = link and select(11, C_Item.GetItemInfo(link))
        if not price then return nil end -- item data not loaded yet: GET_ITEM_INFO_RECEIVED relayouts
        local value = price * math.max(item.count or 1, 1)
        if value > bestValue then best, bestValue = item.index, value end
    end
    return best
end

local function Layout()
    if not (window and window:IsShown()) then return end
    local UI = ns.UI
    local width = list:GetWidth()
    local y = 0
    local function Place(region, gap)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", 0, -y)
        region:SetWidth(width)
        region:Show()
        y = y + (region.GetStringHeight and region:GetStringHeight() or region:GetHeight()) + (gap or 16)
    end

    -- Header: small "NPC - level" on top, quest title in gold below
    local questID = GetQuestID and GetQuestID()
    local level = questID and C_QuestLog.GetQuestDifficultyLevel and C_QuestLog.GetQuestDifficultyLevel(questID)
    local npc = UnitName("questnpc") or UnitName("npc") or ""
    window.npcTitle:SetText(npc .. ((level and level > 0) and (" · " .. L["Level %d"]:format(level)) or ""))
    window.npcName:SetText(GetTitleText() or "")

    -- Text and objectives per mode
    local objectives
    if mode == "detail" then
        body:SetText(GetQuestText() or "")
        objectives = GetObjectiveText()
    elseif mode == "progress" then
        body:SetText(GetProgressText() or "")
    else
        body:SetText(GetRewardText() or "")
    end
    Place(body, 18)
    objHeader:Hide()
    objText:Hide()
    if objectives and objectives ~= "" then
        objHeader:SetText(QUEST_OBJECTIVES or L["Objectives"])
        Place(objHeader, 6)
        objText:SetText(objectives)
        Place(objText, 18)
    end

    -- Cards: required items on progress, otherwise rewards (choices + fixed)
    local groups = {}
    bestChoice = nil
    if mode == "progress" then
        local items = ItemEntries("required", GetNumQuestItems())
        if #items > 0 then groups[#groups + 1] = { title = L["Required"], items = items } end
    else
        local choices = ItemEntries("choice", GetNumQuestChoices())
        if #choices == 1 then choice = 1 end
        bestChoice = BestChoice(choices)
        if #choices > 0 then
            groups[#groups + 1] = { title = #choices > 1 and L["Choose a reward"] or L["You receive"], items = choices, pick = #choices > 1 }
        end
        local rewards = ItemEntries("reward", GetNumQuestRewards())
        if #rewards > 0 then groups[#groups + 1] = { title = L["You also receive"], items = rewards } end
    end
    local n = 0
    local cardW = (width - CARD_GAP) / 2
    for gi, group in ipairs(groups) do
        local header = rewardHeader[gi]
        if not header then
            header = UI.Heading(list.child, 12, "LEFT")
            rewardHeader[gi] = header
        end
        header:SetText(group.title)
        Place(header, 8)
        for i, item in ipairs(group.items) do
            n = n + 1
            local card = Card(n)
            card.kind, card.index = item.kind, item.index
            card.icon:SetTexture(item.texture)
            card.icon:SetVertexColor(1, item.usable == false and 0.25 or 1, item.usable == false and 0.25 or 1)
            card.count:SetText(item.count and item.count > 1 and item.count or "")
            local r, g, b = QualityColor(item.quality)
            card.name:SetText(item.name)
            card.name:SetTextColor(r, g, b)
            local edge = (item.quality and item.quality >= Enum.ItemQuality.Uncommon) and { r, g, b } or ns.Material().item
            for _, e in ipairs(card.border) do e:SetVertexColor(edge[1], edge[2], edge[3], 1) end
            card.sub:SetText(item.sub)
            local picked = group.pick and choice == item.index and item.kind == "choice"
            for _, e in ipairs(card.pick) do e:SetShown(picked) end
            card.coin:SetShown(item.kind == "choice" and bestChoice == item.index)
            local link = (item.kind == "choice" or item.kind == "reward") and GetQuestItemLink(item.kind, item.index)
            local better = link and ((ns.FillsEmptySlot and ns.FillsEmptySlot(link))
                or ((ns.UpgradePercent and ns.UpgradePercent(link) or 0) > 0))
            card.upgrade:SetShown(better and true or false)
            card:SetWidth(cardW)
            card:ClearAllPoints()
            local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
            card:SetPoint("TOPLEFT", col * (cardW + CARD_GAP), -(y + row * (CARD_H + CARD_GAP)))
            card:Show()
        end
        local rows = math.ceil(#group.items / 2)
        y = y + rows * CARD_H + math.max(rows - 1, 0) * CARD_GAP + 16
    end
    for i = #groups + 1, #rewardHeader do rewardHeader[i]:Hide() end
    for i = n + 1, #cards do cards[i]:Hide() end

    -- Extras: XP and money (on progress: required money)
    local extras = {}
    if mode == "progress" then
        local money = GetQuestMoneyToGet()
        if money and money > 0 then extras[#extras + 1] = (REQUIRED_MONEY or L["Required"]) .. " " .. GetMoneyString(money, true) end
    else
        local xp = GetRewardXP and GetRewardXP()
        if xp and xp > 0 then extras[#extras + 1] = L["%d XP"]:format(xp) end
        local money = GetRewardMoney()
        if money and money > 0 then extras[#extras + 1] = GetMoneyString(money, true) end
    end
    if #extras > 0 then
        extraLine:SetText(ns.UI.ACCENT_HEX .. L["Also"] .. "|r   " .. table.concat(extras, "    "))
        Place(extraLine, 8)
    else
        extraLine:Hide()
    end
    list:SetContentHeight(y)

    -- Buttons per mode
    if mode == "detail" then
        primary.Text:SetText(QuestGetAutoAccept and QuestGetAutoAccept() and (OKAY or "OK") or (ACCEPT or "Accept"))
        secondary.Text:SetText(DECLINE or "Decline")
        secondary:SetShown(not (QuestGetAutoAccept and QuestGetAutoAccept()))
        primary:SetEnabled(true)
    elseif mode == "progress" then
        primary.Text:SetText(CONTINUE or "Continue")
        secondary.Text:SetText(CANCEL or "Cancel")
        secondary:Show()
        primary:SetEnabled(IsQuestCompletable())
    else
        primary.Text:SetText(COMPLETE_QUEST or "Complete Quest")
        secondary:Hide()
        primary:SetEnabled(GetNumQuestChoices() <= 1 or choice ~= nil)
    end
    primary.Text:SetTextColor(unpack(primary:IsEnabled() and UI.ACCENT or UI.MUTED))
    footerNote:SetText(mode == "complete" and GetNumQuestChoices() > 1 and not choice and L["Choose a reward first."] or "")
end

local function Primary()
    if mode == "detail" then
        if QuestGetAutoAccept and QuestGetAutoAccept() then AcknowledgeAutoAcceptQuest() else AcceptQuest() end
    elseif mode == "progress" then
        CompleteQuest()
    else
        if GetNumQuestChoices() > 1 and not choice then return end
        GetQuestReward(choice or 1)
    end
    PlaySound(SOUNDKIT.IG_QUEST_LIST_COMPLETE)
end

local function Secondary()
    if mode == "detail" then DeclineQuest() else window:Hide() end
end

-- Window ---------------------------------------------------------------------------------------

local function CreateWindow()
    local UI = ns.UI
    window = ns.CreateNpcWindow("MeredanUIQuest", WIDTH, ns.NPC_HEIGHT, "quest")
    ns.WatchBlizzardFrame(window, function() return QuestFrame end)
    window.Layout = Layout
    -- Header flipped: small "NPC - level" on top, large gold quest title below
    window.npcName:ClearAllPoints()
    window.npcTitle:ClearAllPoints()
    window.npcTitle:SetPoint("TOPLEFT", window.header, "TOPLEFT", PAD + 46 + 14, -PAD - 4)
    window.npcTitle:SetPoint("RIGHT", window.header, "RIGHT", -PAD - 36, 0)
    window.npcName:SetPoint("TOPLEFT", window.npcTitle, "BOTTOMLEFT", 0, -5)
    window.npcName:SetPoint("RIGHT", window.npcTitle, "RIGHT")
    ns.SetFont(window.npcName, 17, "", "display")
    window.npcName:SetTextColor(1, 0.82, 0)

    -- One parchment for all content; the list scrolls on it
    local paper = ns.CreateParchmentPanel(window)
    paper:SetPoint("TOPLEFT", PAD, -ns.NPC_HEADER_BOTTOM - 22)
    paper:SetPoint("BOTTOMRIGHT", -PAD, 56)
    list = UI.ScrollArea(paper)
    list:SetPoint("TOPLEFT", 34, -30)
    list:SetPoint("BOTTOMRIGHT", -40, 28)
    body = UI.Text(list.child, 14, "LEFT", ns.PARCHMENT_TEXT)
    body:SetWordWrap(true)
    body:SetSpacing(4)
    objHeader = UI.Heading(list.child, 12, "LEFT")
    objText = UI.Text(list.child, 13, "LEFT", ns.PARCHMENT_TEXT)
    objText:SetWordWrap(true)
    objText:SetSpacing(3)
    rewardHeader = {}
    extraLine = UI.Text(list.child, 13, "LEFT", ns.PARCHMENT_TEXT)

    primary = UI.Button(window, "", Primary, 130)
    primary:SetHeight(30)
    primary:SetPoint("BOTTOMRIGHT", -PAD, 12)
    secondary = UI.Button(window, "", Secondary, 110)
    secondary:SetHeight(30)
    secondary:SetPoint("RIGHT", primary, "LEFT", -8, 0)
    footerNote = UI.Text(window, 12, "LEFT", UI.MUTED)
    footerNote:SetPoint("BOTTOMLEFT", PAD, 21)

    ns.HookScript(window, "OnShow", "OnShow Quest.lua:334", function() PlaySound(SOUNDKIT.IG_QUEST_LIST_OPEN) end)
    ns.HookScript(window, "OnHide", "OnHide Quest.lua:335", function()
        PlaySound(SOUNDKIT.IG_QUEST_LIST_CLOSE)
        GameTooltip:Hide()
        if ns.StillInteracting("QuestGiver", QuestFrame) then CloseQuest() end -- only our own, still running interaction
    end)
end

local function ShowMode(newMode)
    ns.After("Timer Quest.lua:343", 0, function()
        -- Blizzard decides: only if its parked frame actually opened
        if not QuestFrame:IsShown() then return end
        mode = newMode
        choice = nil
        window:SetNpc("questnpc", GetTitleText(), "")
        if window:IsShown() then
            list:ScrollToTop()
            Layout()
        else
            window:Show()
            list:ScrollToTop()
            Layout()
        end
    end)
end

ns:On("PLAYER_LOGIN", "Quest.lua:360", function()
    if not Enabled() or not QuestFrame then return end
    CreateWindow()
    -- Park invisibly: Blizzard only checks IsShown, and OnShow/OnHide do not fire while parked
    QuestFrame:SetParent(hidden)
    -- While parked, the quest panels' OnShow never runs, so QuestInfo_Display sets no template and
    -- QUEST_ITEM_UPDATE would call QuestInfo_ShowRewards with a nil template (Lua error
    -- "ACTIVE_TEMPLATE nil" in QuestInfo.lua). Our window refreshes itself.
    QuestFrame:UnregisterEvent("QUEST_ITEM_UPDATE")
    -- Blizzard's shared quest info frames (rewards, ...) would otherwise float on screen: they are only
    -- reparented when Blizzard's quest frame shows, but still refresh on QUEST_ITEM_UPDATE. The world
    -- map reparents its own parts.
    for _, name in ipairs({ "QuestInfoFrame", "QuestInfoObjectivesFrame", "QuestInfoSpecialObjectivesFrame",
        "QuestInfoTimerFrame", "QuestInfoRequiredMoneyFrame", "QuestInfoRewardsFrame", "MapQuestInfoRewardsFrame" }) do
        local frame = _G[name] -- parentless frames from QuestInfo.xml
        if frame and frame:GetParent() ~= WorldMapFrame and not (frame:GetParent() and frame:GetParent():IsVisible()) then
            frame:SetParent(hidden)
        end
    end
    ns:On("QUEST_DETAIL", "Quest.lua:379", function() ShowMode("detail") end)
    ns:On("QUEST_PROGRESS", "Quest.lua:380", function() ShowMode("progress") end)
    ns:On("QUEST_COMPLETE", "Quest.lua:381", function() ShowMode("complete") end)
    ns:On("QUEST_FINISHED", "Quest.lua:382", function() if window:IsShown() then window:Hide() end end)
    ns:On("QUEST_ITEM_UPDATE", "Quest.lua:383", function() if window:IsShown() then Layout() end end)
    -- item data comes in bursts: one layout per frame
    local layoutPending
    ns:On("GET_ITEM_INFO_RECEIVED", "Quest.lua:386", function()
        if layoutPending or not window:IsShown() then return end
        layoutPending = true
        ns.After("Timer Quest.lua:389", 0, function()
            layoutPending = nil
            if window:IsShown() then Layout() end
        end)
    end)
end)
