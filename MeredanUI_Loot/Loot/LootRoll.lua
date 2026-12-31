-- Need/greed roll frames in mUI style replacing Blizzard's group loot frames. One slim row per
-- roll, stacked downwards:
--
--   +--------------------------------------------------------+
--   |[#] Sword of Slumber      ^ +2.4%   [N][G][D][x]         |  <- need, greed (or transmog),
--   |    Binds when picked up                                |     disenchant (if possible), pass
--   |================================                        |  <- time left in quality color
--   +--------------------------------------------------------+
--
-- Unavailable buttons are dimmed (tooltip gives the reason). Blizzard's frames are reparented to a
-- hidden frame (only the frames, not their container, which is part of Blizzard's layout).
-- Confirmations ("Binds when picked up") are still shown by Blizzard. Settings > Bags.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local WIDTH, HEIGHT = 340, 48
local ICON = 38
local BUTTON = 24
local GAP = 6
local MAX = 6
local EXPIRED_AFTER = 1        -- seconds without time left until a roll counts as over
local LONGEST_ROLL = 600000    -- ms; more time left than this is no real value (roll no longer known)

local holder
local frames = {}
local hidden = CreateFrame("Frame")
hidden:Hide()

local function Enabled() return ns.db.lootRolls ~= false end

-- roll types: RollOnLoot id, icon, label
local ROLLS = {
    need = { id = 1, icon = "RollNeed", label = NEED or "Need" },
    greed = { id = 2, icon = "Gold", label = GREED or "Greed" },
    transmog = { id = 4, icon = "RollTransmog", label = TRANSMOGRIFICATION or "Transmog" },
    disenchant = { id = 3, icon = "RollDisenchant", label = ROLL_DISENCHANT or "Disenchant" },
    pass = { id = 0, icon = "Close", label = PASS or "Pass" },
}

local function QualityColor(quality)
    local r, g, b = C_Item.GetItemQualityColor(quality or Enum.ItemQuality.Common)
    return r or 1, g or 1, b or 1
end

-- Button -----------------------------------------------------------------------------------

local function ButtonEnter(button)
    button.icon:SetVertexColor(unpack(ns.UI.ACCENT))
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    GameTooltip:SetText(button.kind.label, 1, 1, 1)
    if button.reason then GameTooltip:AddLine(button.reason, 1, 0.3, 0.3, true) end
    GameTooltip:Show()
end

local function ButtonLeave(button)
    button.icon:SetVertexColor(unpack(ns.UI.TEXT))
    GameTooltip:Hide()
end

local Restack, RemoveRoll, ShowCountdown, HideCountdown
local function ButtonClick(button)
    local frame = button:GetParent()
    if frame.demo then -- preview: any choice closes the sample roll
        frame:Hide()
        frame.demo, frame.demoAuto = nil, nil
        Restack()
        return
    end
    if not frame.rollID then return end
    if ns.AutoRollCancel then ns.AutoRollCancel(frame.rollID) end -- the player takes over
    RollOnLoot(frame.rollID, button.kind.id)
end

local function CreateButton(frame, kind)
    local button = CreateFrame("Button", nil, frame)
    button:SetSize(ns.Snap(BUTTON), ns.Snap(BUTTON))
    button.kind = kind
    button.icon = ns.UI.Icon(button, kind.icon, BUTTON - 4, ns.UI.TEXT)
    button.icon:SetPoint("CENTER")
    ns.SetScript(button, "OnEnter", "OnEnter LootRoll.lua:79", ButtonEnter)
    ns.SetScript(button, "OnLeave", "OnLeave LootRoll.lua:80", ButtonLeave)
    ns.SetScript(button, "OnClick", "OnClick LootRoll.lua:81", ButtonClick)
    return button
end

local function SetButtonEnabled(button, enabled, reasonIndex)
    button:SetEnabled(enabled)
    button:SetAlpha(enabled and 1 or 0.3)
    button.reason = not enabled and reasonIndex and _G["LOOT_ROLL_INELIGIBLE_REASON" .. reasonIndex] or nil
end

-- Row --------------------------------------------------------------------------------------

local function IconEnter(iconFrame)
    local frame = iconFrame:GetParent()
    GameTooltip:SetOwner(iconFrame, "ANCHOR_RIGHT")
    if frame.demo then
        GameTooltip:SetItemByID(frame.demo)
    else
        GameTooltip:SetLootRollItem(frame.rollID)
    end
    ns.ShowItemCompare(GameTooltip)
    GameTooltip:Show()
    iconFrame.UpdateTooltip = IconEnter -- refresh when Shift changes while hovering
end

-- Countdown of an automatic roll: the bar in the accent colour runs down, the second line says what
-- comes, the button of that roll lights up. A click on any button takes over.
local COUNTDOWN_TEXT = {
    need = "Need in %d s · click to change", greed = "Greed in %d s · click to change",
    disenchant = "Disenchant in %d s · click to change", pass = "Pass in %d s · click to change",
}
function ShowCountdown(frame, kind, left, total)
    if frame.countdown ~= kind then
        frame.countdown = kind
        frame.timer:SetStatusBarColor(unpack(ns.UI.ACCENT))
        frame.info:SetTextColor(unpack(ns.UI.ACCENT))
        for key, button in pairs(frame.buttons) do
            button.icon:SetVertexColor(unpack(key == kind and ns.UI.ACCENT or ns.UI.TEXT))
        end
    end
    frame.timer:SetMinMaxValues(0, total > 0 and total or 1)
    frame.timer:SetValue(left)
    frame.info:SetText(L[COUNTDOWN_TEXT[kind]]:format(math.ceil(left)))
end

function HideCountdown(frame)
    frame.countdown = nil
    local r, g, b = QualityColor(frame.quality)
    frame.timer:SetStatusBarColor(r, g, b)
    frame.timer:SetMinMaxValues(0, frame.duration or 60000)
    frame.info:SetTextColor(unpack(ns.UI.MUTED))
    frame.info:SetText(frame.infoText or "")
    for _, button in pairs(frame.buttons) do button.icon:SetVertexColor(unpack(ns.UI.TEXT)) end
end

local function CreateFrameRow(index)
    local frame = CreateFrame("Frame", nil, holder)
    frame:SetSize(ns.Snap(WIDTH), ns.Snap(HEIGHT))
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.RuneFrame(frame, { small = true }) -- B8 small, like the toasts

    frame.iconFrame = CreateFrame("Button", nil, frame)
    frame.iconFrame:SetSize(ns.Snap(ICON), ns.Snap(ICON))
    frame.iconFrame:SetPoint("LEFT", 5, 0)
    ns.AddSlotBackground(frame.iconFrame)
    frame.border = ns.AddItemFrame(frame.iconFrame, nil, 2) -- quality colour on the item frame
    frame.icon = frame.iconFrame:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(frame.iconFrame, frame.icon, nil, 2)
    frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.count = ns.CreateText(frame.iconFrame, 12, "RIGHT", "OUTLINE")
    frame.count:SetPoint("BOTTOMRIGHT", -1, 2)
    ns.SetScript(frame.iconFrame, "OnEnter", "OnEnter LootRoll.lua:154", IconEnter)
    ns.SetScript(frame.iconFrame, "OnLeave", "OnLeave LootRoll.lua:155", function() GameTooltip:Hide() end)
    ns.SetScript(frame.iconFrame, "OnClick", "OnClick LootRoll.lua:156", function()
        local link = frame.demo and select(2, C_Item.GetItemInfo(frame.demo)) or (frame.rollID and GetLootRollItemLink(frame.rollID))
        if link and IsModifiedClick() then HandleModifiedItemClick(link) end
    end)

    -- buttons on the right, pass outermost
    frame.buttons = {}
    for _, key in ipairs({ "pass", "disenchant", "greed", "transmog", "need" }) do
        frame.buttons[key] = CreateButton(frame, ROLLS[key])
    end

    frame.name = ns.CreateText(frame, 13, "LEFT")
    frame.name:SetPoint("TOPLEFT", frame.iconFrame, "TOPRIGHT", 8, -3)
    frame.name:SetWordWrap(false)
    frame.info = ns.UI.Text(frame, 11, "LEFT", ns.UI.MUTED)
    frame.info:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -3)
    frame.upgrade = ns.UI.Icon(frame, "Upgrade", 14, ns.UPGRADE_COLOR or ns.UI.ACCENT)

    frame.timer = CreateFrame("StatusBar", nil, frame)
    frame.timer:SetPoint("BOTTOMLEFT", 1, 1)
    frame.timer:SetPoint("BOTTOMRIGHT", -1, 1)
    frame.timer:SetHeight(ns.Snap(3))
    frame.timer:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    ns.SetOnUpdate(frame.timer, "OnUpdate LootRoll.lua:179", function(bar, elapsed)
        -- automatic roll (AutoRoll.lua): the bar and the second line show its countdown instead
        local kind, left, total
        if frame.demo and frame.demoAuto then
            frame.demoAutoLeft = (frame.demoAutoLeft or 5) - elapsed
            if frame.demoAutoLeft <= 0 then frame.demoAutoLeft = 5 end -- the preview loops
            kind, left, total = frame.demoAuto, frame.demoAutoLeft, 5
        elseif frame.rollID and ns.AutoRollPending then
            kind, left, total = ns.AutoRollPending(frame.rollID)
        end
        if kind then
            ShowCountdown(frame, kind, left, total)
            return
        end
        if frame.countdown then HideCountdown(frame) end
        if frame.demo then
            frame.demoLeft = math.max((frame.demoLeft or 0) - elapsed, 0)
            bar:SetValue(frame.demoLeft)
        elseif frame.rollID then
            local timeLeft = GetLootRollTimeLeft(frame.rollID) or 0
            if timeLeft > LONGEST_ROLL then timeLeft = 0 end
            bar:SetValue(timeLeft)
            -- the game normally ends a roll with CANCEL_LOOT_ROLL; without it the row would stay forever
            frame.expired = timeLeft <= 0 and (frame.expired or 0) + elapsed or 0
            if frame.expired >= EXPIRED_AFTER then RemoveRoll(frame.rollID) end
        end
    end)

    frames[index] = frame
    return frame
end

-- lay out visible buttons (greed OR transmog, disenchant optional)
local function LayoutButtons(frame)
    local order = { "pass" }
    if frame.buttons.disenchant:IsShown() then order[#order + 1] = "disenchant" end
    order[#order + 1] = frame.buttons.transmog:IsShown() and "transmog" or "greed"
    order[#order + 1] = "need"
    local previous
    for _, key in ipairs(order) do
        local button = frame.buttons[key]
        button:ClearAllPoints()
        if previous then
            button:SetPoint("RIGHT", previous, "LEFT", -ns.Snap(GAP), 0)
        else
            button:SetPoint("RIGHT", -6, 2)
        end
        previous = button
    end
    frame.name:SetPoint("RIGHT", previous, "LEFT", -8, 0)
    frame.upgrade:ClearAllPoints()
    frame.upgrade:SetPoint("RIGHT", previous, "LEFT", -6, 0)
end

local function Fill(frame, data)
    frame.icon:SetTexture(data.texture)
    frame.name:SetText(data.name or "")
    local r, g, b = QualityColor(data.quality)
    frame.name:SetTextColor(r, g, b)
    if data.quality and data.quality >= Enum.ItemQuality.Uncommon then ns.PaintItemEdges(frame.border, r, g, b, 1) else ns.PaintItemEdges(frame.border) end
    frame.timer:SetStatusBarColor(r, g, b)
    frame.timer:SetMinMaxValues(0, data.duration or 60000)
    frame.quality, frame.duration = data.quality, data.duration or 60000
    frame.count:SetText(data.count and data.count > 1 and data.count or "")
    frame.infoText = data.bindOnPickUp and (ITEM_BIND_ON_PICKUP or "Binds when picked up") or ""
    if frame.countdown then HideCountdown(frame) end
    frame.info:SetText(frame.infoText)

    SetButtonEnabled(frame.buttons.need, data.canNeed, data.reasonNeed)
    frame.buttons.transmog:SetShown(data.canTransmog and true or false)
    frame.buttons.greed:SetShown(not data.canTransmog)
    SetButtonEnabled(frame.buttons.greed, data.canGreed, data.reasonGreed)
    frame.buttons.disenchant:SetShown(data.canDisenchant and true or false)
    SetButtonEnabled(frame.buttons.pass, true)
    LayoutButtons(frame)

    local upgrade = data.link and ns.UpgradePercent and ns.UpgradePercent(data.link)
    frame.upgrade:SetShown(upgrade and upgrade > 0 or false)
end

-- any roll frame shown (the level-up display keeps its list out of their way)
function ns.LootRollsActive()
    for _, frame in ipairs(frames) do
        if frame:IsShown() then return true end
    end
    return false
end

function Restack()
    local y = 0
    for _, frame in ipairs(frames) do
        if frame:IsShown() then
            frame:ClearAllPoints()
            frame:SetPoint("TOP", holder, "TOP", 0, -y)
            y = y + ns.Snap(HEIGHT) + ns.Snap(4) + 2 * ns.SmallFrameReach() -- clear of both frames
        end
    end
    if ns.LevelUpRefresh then ns.LevelUpRefresh() end
end

local function FreeFrame()
    for _, frame in ipairs(frames) do
        if not frame:IsShown() then return frame end
    end
    if #frames < MAX then return CreateFrameRow(#frames + 1) end
end

-- Rolls ------------------------------------------------------------------------------------

local function AddRoll(rollID, duration)
    for _, frame in ipairs(frames) do
        if frame:IsShown() and frame.rollID == rollID then return end
    end
    local texture, name, count, quality, bindOnPickUp, canNeed, canGreed, canDisenchant, reasonNeed,
        reasonGreed, _, _, canTransmog = GetLootRollItemInfo(rollID)
    if not name then return end
    local frame = FreeFrame()
    if not frame then return end
    frame.rollID, frame.demo, frame.expired = rollID, nil, 0
    Fill(frame, {
        texture = texture, name = name, count = count, quality = quality, bindOnPickUp = bindOnPickUp,
        canNeed = canNeed, canGreed = canGreed, canDisenchant = canDisenchant, canTransmog = canTransmog,
        reasonNeed = reasonNeed, reasonGreed = reasonGreed, duration = duration,
        link = GetLootRollItemLink(rollID),
    })
    frame:Show()
    Restack()
    if ns.AutoRollBegin then ns.AutoRollBegin(rollID) end -- automatic roll: countdown in this row
end

function RemoveRoll(rollID)
    for _, frame in ipairs(frames) do
        if frame.rollID == rollID and not frame.demo then
            frame:Hide()
            frame.rollID = nil
        end
    end
    Restack()
end

local function RemoveAll()
    for _, frame in ipairs(frames) do
        if not frame.demo then frame:Hide(); frame.rollID = nil end
    end
    Restack()
end

-- hide Blizzard's frames (only the frames; their container stays in Blizzard's layout)
local function HideBlizzard()
    for i = 1, 4 do
        local frame = _G["GroupLootFrame" .. i]
        if frame then frame:SetParent(hidden) end
    end
end

-- Test mode (/mui t): two sample rolls ------------------------------------------------------

local DEMO = {
    { item = 19019, quality = Enum.ItemQuality.Legendary, canNeed = true, canGreed = true, bindOnPickUp = true },
    { item = 16795, quality = Enum.ItemQuality.Epic, canNeed = false, canGreed = true, canDisenchant = true, reasonNeed = 1 },
    -- automatic roll with its countdown (Settings > Loot > Rolls)
    { item = 15210, quality = Enum.ItemQuality.Uncommon, canNeed = true, canGreed = true, auto = "greed" },
}

function ns.LootRollTestStart()
    if not holder or not Enabled() then return end
    for _, demo in ipairs(DEMO) do
        local frame = FreeFrame()
        if not frame then break end
        frame.rollID, frame.demo, frame.demoLeft = nil, demo.item, 60
        frame.demoAuto, frame.demoAutoLeft = demo.auto, 5
        Fill(frame, {
            texture = C_Item.GetItemIconByID(demo.item), name = C_Item.GetItemNameByID(demo.item) or L["Example item"],
            quality = demo.quality, count = 1, bindOnPickUp = demo.bindOnPickUp, canNeed = demo.canNeed,
            canGreed = demo.canGreed, canDisenchant = demo.canDisenchant, reasonNeed = demo.reasonNeed, duration = 60,
        })
        frame:Show()
    end
    Restack()
end

function ns.LootRollTestStop()
    for _, frame in ipairs(frames) do
        if frame.demo then frame:Hide(); frame.demo, frame.demoAuto = nil, nil end
    end
    Restack()
end

-- Setup ------------------------------------------------------------------------------------

-- top center in the upper third, stacks downwards
local function PlaceDefault()
    local _, cy = UIParent:GetCenter()
    ns.PlaceFromCenter(holder, "TOP", 0, cy * 0.55)
end

ns:On("PLAYER_LOGIN", "LootRoll.lua:370", function()
    if not Enabled() then return end
    holder = CreateFrame("Frame", "MeredanUILootRolls", UIParent)
    holder:SetSize(ns.Snap(WIDTH), ns.Snap(HEIGHT))
    holder:SetFrameStrata("HIGH")
    ns.layoutFrames.lootroll = holder
    ns.OnLayout(PlaceDefault)
    PlaceDefault()
    HideBlizzard()
    for _, demo in ipairs(DEMO) do C_Item.RequestLoadItemDataByID(demo.item) end -- preload names for the demo

    ns:On("START_LOOT_ROLL", "LootRoll.lua:381", function(_, rollID, duration) AddRoll(rollID, duration) end)
    ns:On("CANCEL_LOOT_ROLL", "LootRoll.lua:382", function(_, rollID) RemoveRoll(rollID) end)
    ns:On("CANCEL_ALL_LOOT_ROLLS", "LootRoll.lua:383", RemoveAll)
    -- rolls already in progress (e.g. after /reload)
    for _, rollID in ipairs(GetActiveLootRollIDs and GetActiveLootRollIDs() or {}) do
        AddRoll(rollID, C_Loot.GetLootRollDuration(rollID))
    end
end)
