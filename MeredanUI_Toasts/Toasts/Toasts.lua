-- Toasts: slim mUI notifications replacing Blizzard's large popups - loot, gold, currencies,
-- renown, achievements, quests, level up, new collectibles/recipes. Stacked downward right of the
-- damage meter; identical items merge (x2). Held back during boss encounters. Taken-over events
-- are unregistered from AlertFrame; Blizzard keeps the rest (garrison, dungeon completion ...).
--
--   [icon]  Loot                 x2   <- title: small, muted
--   [icon]  Blade of the Storm        <- name and border in quality color
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Toasts") -- module MeredanUI_Toasts
local L = ns.L
local Readable = ns.Readable

local WIDTH, HEIGHT, GAP = 240, 40, 14 -- gap clears the small window frame of two toasts
local MAX_LINES = 3        -- long texts wrap and the toast grows (one line = HEIGHT)
local MAX_SHOWN = 5
local HOLD = 5             -- seconds visible (paused while hovered)
local FADE_IN, FADE_OUT = 0.2, 0.5
local SLIDE_SPEED = 12     -- slide: fraction of remaining distance per second (ease-out)
local FLASH_TIME = 0.4     -- flash duration when a count goes up
local MERGE_WINDOW = 3     -- seconds: dedupe the same loot from chat and loot toast
local MAX_STICKY = 3       -- roll results that stay: more wait in the queue and move up when one closes
-- Retail: Rare and up; Forever: Uncommon and up (greens are real upgrades while leveling)
local MIN_QUALITY = ns.IS_FOREVER and Enum.ItemQuality.Uncommon or Enum.ItemQuality.Rare
local DEFAULT_ICON = 134400 -- question mark

local function Enabled() return ns.db.toasts ~= false end

-- Background: gradient in the toast color (quality or text color), strong left, fading right.
-- Blizzard's toast art does not work cropped to a thin strip (only border/icon fragments show).

-- Events mUI takes over (unregistered from Blizzard's AlertFrame)
local TAKEN_OVER = {
    "ACHIEVEMENT_EARNED", "CRITERIA_EARNED", "LOOT_ITEM_ROLL_WON", "SHOW_LOOT_TOAST",
    "SHOW_LOOT_TOAST_UPGRADE", "SHOW_LOOT_TOAST_LEGENDARY_LOOTED", "QUEST_TURNED_IN", "QUEST_LOOT_RECEIVED",
    "NEW_PET_ADDED", "NEW_MOUNT_ADDED", "NEW_TOY_ADDED", "TRANSMOG_COLLECTION_SOURCE_ADDED",
    "TRANSMOG_COSMETIC_COLLECTION_SOURCE_ADDED", "NEW_RECIPE_LEARNED",
}

-- Holder ------------------------------------------------------------------------------------
-- right of the first damage meter window; top left corner without a meter

local holder = CreateFrame("Frame", "MeredanUIToasts", UIParent)
holder:SetSize(WIDTH, HEIGHT)
holder:SetFrameStrata("HIGH")

local function PlaceHolder()
    holder:ClearAllPoints()
    local margin = ns.Snap(ns.SCREEN_MARGIN)
    -- mUI meter (DamageMeter/DamageMeter.lua), else Details' first window, else Blizzard's
    local meter, meterTop, meterRight = ns.layoutFrames.damagemeter, nil, nil
    if not (meter and meter:IsVisible()) and ns.DetailsMeterFrame then meter, meterTop, meterRight = ns.DetailsMeterFrame() end
    meter = meter or DamageMeterSessionWindow1
    -- only next to a visible meter; top edge keeps the screen margin
    -- the toast's small window frame counts: its outer edge lines up with the meter's / the margin
    local reach = ns.SmallFrameReach()
    -- quest tracker on the left (setting): toasts stay right of it and its item bar, so nothing overlaps
    -- when they stack down past the meter or when there is no meter
    local tracker = ns.TrackerLeftReach and ns.TrackerLeftReach()
    if meter and meter:IsVisible() and meter:GetLeft() and meter:GetTop() then
        local top = math.min(meterTop or meter:GetTop(), UIParent:GetTop() - ns.TopMargin())
        local left = math.max(meterRight or meter:GetRight(), tracker or 0)
        holder:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left + ns.Snap(10) + reach, top - reach)
    elseif tracker then
        holder:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", tracker + ns.Snap(10) + reach, UIParent:GetTop() - ns.TopMargin() - reach)
    else
        holder:SetPoint("TOPLEFT", ns.Screen, "TOPLEFT", margin + reach, -ns.TopMargin() - reach)
    end
end

ns.PlaceToastHolder = PlaceHolder -- called by the mUI meter on show/hide
ns.TOAST_WIDTH, ns.TOAST_HEIGHT, ns.TOAST_GAP = WIDTH, HEIGHT, GAP
ns.ToastHolder = holder

-- Body text of toasts and the queue entries: one rule for all (no outline: lighter to read,
-- shadow for contrast; wraps up to MAX_LINES)
function ns.StyleToastText(fs)
    fs:SetFont(ns.STYLE.font, ns.FontPx(11), "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    fs:SetMaxLines(MAX_LINES)
end

-- Toast frames ------------------------------------------------------------------------------

local pool, shown, queue = {}, {}, {}
local Layout, Release
local ShowRollPanel, HideRollPanel -- roll results (#52), below

-- Seconds a toast stays: its own hold (roll results: setting, math.huge = until closed) or HOLD
local function HoldOf(toast) return toast.data and toast.data.hold or HOLD end

-- still over the toast or one of its parts (close button, icon)? Then a child took the mouse.
local function StillOver(toast) return toast:IsVisible() and toast:IsMouseOver() end

local function CreateToast()
    local toast = CreateFrame("Button", nil, holder)
    toast:SetSize(ns.Snap(WIDTH), ns.Snap(HEIGHT))
    local bg = toast:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.RuneFrame(toast, { small = true }) -- B8 small
    toast.flash = toast:CreateTexture(nil, "BORDER")
    toast.flash:SetAllPoints()
    toast.flash:SetColorTexture(1, 1, 1, 1)
    toast.flash:SetBlendMode("ADD")
    toast.flash:SetAlpha(0)

    local size = ns.Snap(HEIGHT - 8)
    toast.icon = CreateFrame("Frame", nil, toast)
    toast.icon:SetSize(size, size)
    toast.icon:SetPoint("TOPLEFT", ns.Snap(4), -ns.Snap(4)) -- stays at the top when the toast grows
    ns.AddSlotBackground(toast.icon)
    toast.edges = ns.AddItemFrame(toast.icon, nil, 2) -- quality colour on the item frame
    toast.icon.tex = toast.icon:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(toast.icon, toast.icon.tex, nil, 2)
    toast.icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    toast.count = toast:CreateFontString(nil, "OVERLAY")
    toast.count:SetFont(ns.STYLE.font, ns.FontPx(13), "OUTLINE")
    toast.count:SetPoint("RIGHT", toast, "TOPRIGHT", -ns.Snap(8), -ns.Snap(HEIGHT) / 2)
    toast.title = ns.UI.Heading(toast, 10, "LEFT") -- Cinzel
    toast.title:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", ns.Snap(8), -1)
    toast.title:SetPoint("RIGHT", toast.count, "LEFT", -ns.Snap(6), 0)
    toast.title:SetJustifyH("LEFT")
    toast.text = toast:CreateFontString(nil, "OVERLAY")
    ns.StyleToastText(toast.text)
    toast.text:SetJustifyH("LEFT")
    toast.text:SetJustifyV("TOP")
    toast.text:SetWordWrap(true)
    toast.text:SetMaxLines(MAX_LINES)
    -- one line sits where it always did (bottom on the icon's bottom); more lines grow downward
    toast.text:SetText("X")
    toast.lineHeight = toast.text:GetStringHeight()
    toast.text:SetPoint("TOPLEFT", toast.icon, "BOTTOMRIGHT", ns.Snap(8), 1 + toast.lineHeight)

    -- close button (roll results that stay): only while hovered
    toast.close = ns.UI.IconButton(toast, "Close", function(self)
        local parent = self:GetParent()
        HideRollPanel(parent)
        GameTooltip:Hide()
        Release(parent)
    end, 18)
    toast.close:SetPoint("TOPRIGHT", -ns.Snap(4), -ns.Snap(4))
    toast.close:Hide()
    -- roll results with a time: a small round countdown in the close button's place while the
    -- time runs (Blizzard's cooldown swipe, round like the gamepad bars)
    local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
    toast.timerBase = toast:CreateTexture(nil, "OVERLAY")
    toast.timerBase:SetSize(13, 13)
    toast.timerBase:SetPoint("CENTER", toast.close, "CENTER")
    toast.timerBase:SetTexture(ROUND)
    toast.timerBase:SetVertexColor(0.3, 0.3, 0.3, 0.6)
    toast.timerBase:Hide()
    toast.timer = CreateFrame("Cooldown", nil, toast, "CooldownFrameTemplate")
    toast.timer:SetAllPoints(toast.timerBase)
    toast.timer:SetSwipeTexture(ROUND)
    toast.timer:SetSwipeColor(ns.UI.ACCENT[1], ns.UI.ACCENT[2], ns.UI.ACCENT[3], 0.9)
    -- not reversed: the swipe starts full and shrinks, so the coloured part is the time left
    toast.timer:SetDrawEdge(false)
    toast.timer:SetDrawBling(false)
    toast.timer:SetHideCountdownNumbers(true)
    function toast:StartTimer()
        local hold = self.data and self.data.hold
        if not hold or hold == math.huge then return self:StopTimer() end
        self.timerBase:Show()
        self.timer:SetCooldown(GetTime(), hold)
        self.timer:Show()
    end
    function toast:StopTimer()
        self.timer:Clear()
        self.timer:Hide()
        self.timerBase:Hide()
    end
    ns.HookScript(toast.close, "OnLeave", "OnLeave Toasts.lua:178", function(self)
        local parent = self:GetParent()
        if not StillOver(parent) then parent:GetScript("OnLeave")(parent) end
    end)
    -- roll results: the item tooltip sits on the icon, the toast itself shows the rolls
    ns.SetScript(toast.icon, "OnEnter", "OnEnter Toasts.lua:183", function(self)
        local parent = self:GetParent()
        local data = parent.data
        if not (data and data.rolls and data.link) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT", 0, self:GetHeight())
        GameTooltip:SetHyperlink(data.link)
        if data.link:find("|Hitem:") then ns.ShowItemCompare(GameTooltip) end
        GameTooltip:Show()
    end)
    ns.SetScript(toast.icon, "OnLeave", "OnLeave Toasts.lua:192", function(self)
        GameTooltip:Hide()
        local parent = self:GetParent()
        if not StillOver(parent) then parent:GetScript("OnLeave")(parent) end
    end)

    ns.SetScript(toast, "OnEnter", "OnEnter Toasts.lua:198", function(self)
        self.hovered = true
        self.seen = true -- roll results: their time only runs once you've looked at them
        self:StopTimer() -- the close button takes the countdown's place
        self:SetAlpha(1)
        local data = self.data
        if data and data.closable then self.close:Show() end
        -- own tooltip content (data.tooltip(GameTooltip)), e.g. the trainer's recommended spells
        if data and data.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT", 0, self:GetHeight())
            data.tooltip(GameTooltip)
            GameTooltip:Show()
            return
        end
        if data and data.rolls then
            ShowRollPanel(self, data.rolls)
            return
        end
        if data and data.link then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT", 0, self:GetHeight())
            GameTooltip:SetHyperlink(data.link)
            if data.link:find("|Hitem:") then ns.ShowItemCompare(GameTooltip) end
            GameTooltip:Show()
            self.UpdateTooltip = self:GetScript("OnEnter") -- refresh on Shift while hovered
        end
    end)
    -- Toasts with an action (data.onClick): click runs it, then the toast fades out
    ns.SetScript(toast, "OnMouseUp", "OnMouseUp Toasts.lua:225", function(self, button)
        local data = self.data
        if button == "LeftButton" and data and data.onClick and not data.demo then
            data.onClick()
            self.hovered = false
            self.age = math.max(self.age, HOLD)
        end
    end)
    ns.SetScript(toast, "OnLeave", "OnLeave Toasts.lua:233", function(self)
        if StillOver(self) then return end -- moved onto the close button or the icon
        self.hovered = false
        if self.data and self.data.hold then
            self.age = FADE_IN -- roll results: the set time starts when the mouse leaves
            self:StartTimer()
        else
            self.age = math.min(self.age, HOLD) -- stay briefly after mouse leaves
        end
        self.close:Hide()
        HideRollPanel(self)
        GameTooltip:Hide()
    end)
    -- Fade via OnUpdate alpha; hovering pauses the timer
    ns.SetOnUpdate(toast, "OnUpdate Toasts.lua:247", function(self, elapsed)
        -- slide to stack position
        if self.y ~= self.targetY then
            local rest = self.targetY - self.y
            self.y = math.abs(rest) < 0.5 and self.targetY or self.y + rest * math.min(1, elapsed * SLIDE_SPEED)
            self:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, self.y)
        end
        if self.flashLeft > 0 then
            self.flashLeft = math.max(self.flashLeft - elapsed, 0)
            self.flash:SetAlpha(0.35 * self.flashLeft / FLASH_TIME)
        end
        if self.hovered then return end
        local hold = HoldOf(self)
        -- until closed, or (roll results with a time) until hovered once
        if self.age >= FADE_IN and (hold == math.huge or (self.data.hold and not self.seen)) then
            return self:SetAlpha(1)
        end
        self.age = self.age + elapsed
        if self.age < FADE_IN then
            self:SetAlpha(self.age / FADE_IN)
        elseif self.age < FADE_IN + hold then
            self:SetAlpha(1)
        elseif self.age < FADE_IN + hold + FADE_OUT then
            self:SetAlpha(1 - (self.age - FADE_IN - hold) / FADE_OUT)
        else
            Release(self)
        end
    end)
    return toast
end

local function Render(toast)
    local data = toast.data
    toast.icon:SetMouseMotionEnabled(data.rolls ~= nil)
    toast.icon:SetMouseClickEnabled(false)
    -- no filter mode here: TRILINEAR on game icon files (BLP) crashes the Forever client
    toast.icon.tex:SetTexture(data.icon or DEFAULT_ICON)
    -- the name is the main thing in friend toasts: a larger title there (data.titleSize)
    if toast.titleSize ~= (data.titleSize or 10) then
        toast.titleSize = data.titleSize or 10
        ns.SetFont(toast.title, toast.titleSize, nil, "display")
    end
    toast.title:SetText(data.title)
    toast.text:SetText(data.text)
    local r, g, b = 1, 1, 1
    if data.quality and ITEM_QUALITY_COLORS[data.quality] then
        local color = ITEM_QUALITY_COLORS[data.quality]
        r, g, b = color.r, color.g, color.b
    elseif data.color then
        r, g, b = unpack(data.color)
    end
    toast.text:SetTextColor(r, g, b)
    -- Quality-coloured item frame only for Uncommon+ items, otherwise the material edge
    local colored = data.quality and data.quality >= Enum.ItemQuality.Uncommon
    if colored then ns.PaintItemEdges(toast.edges, r, g, b, 1) else ns.PaintItemEdges(toast.edges) end
    local count = data.countText or (data.count and data.count > 1 and ("×" .. data.count)) or ""
    toast.count:SetText(count)
    -- text width: up to the count (or the right edge); extra lines make the toast taller
    local left = ns.Snap(4) + toast.icon:GetWidth() + ns.Snap(8)
    local right = ns.Snap(8) + (count ~= "" and toast.count:GetUnboundedStringWidth() + ns.Snap(6) or 0)
    toast.text:SetWidth(ns.Snap(WIDTH) - left - right)
    local lines = math.max(1, math.floor(toast.text:GetStringHeight() / toast.lineHeight + 0.5))
    toast.height = ns.Snap(HEIGHT) + math.ceil((lines - 1) * toast.lineHeight)
    toast:SetHeight(toast.height)
end

-- Stack positions: new toasts snap in place, existing ones slide up in OnUpdate
function Layout()
    local top = ns.toastReserve or 0 -- space taken by sticky entries (Toasts/QueueStatus.lua)
    local y = top
    -- roll results that stay (#52) get the fixed places at the top; the passing toasts run below
    -- them, so coming and going loot doesn't push them around
    local order = {}
    for _, toast in ipairs(shown) do if toast.data and toast.data.hold then order[#order + 1] = toast end end
    for _, toast in ipairs(shown) do if not (toast.data and toast.data.hold) then order[#order + 1] = toast end end
    for _, toast in ipairs(order) do
        toast.targetY = -y
        y = y + (toast.height or ns.Snap(HEIGHT)) + ns.Snap(GAP)
        if not toast.y then
            toast.y = toast.targetY
            toast:ClearAllPoints()
            toast:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, toast.y)
        end
    end
end

local function Show(data)
    if #shown == 0 then PlaceHolder() end -- meter may have moved
    local toast = table.remove(pool) or CreateToast()
    toast.data, toast.age, toast.hovered, toast.flashLeft, toast.seen = data, 0, false, 0, false
    toast:SetAlpha(0)
    Render(toast)
    shown[#shown + 1] = toast
    Layout()
    toast:Show()
    -- plugins (MeredanUI_API.On("ToastShown")): a small handle, not mUI's internals
    if ns.FirePluginEvent then
        ns.FirePluginEvent("ToastShown", {
            kind = data.rolls and "roll" or "other", title = data.title, seen = toast.seen, frame = toast,
            StartTimer = function() if toast.data == data and toast.StartTimer then toast:StartTimer() end end,
        })
    end
    if DevLog then -- silent trace: where the toast lands
        DevLog("MeredanUI", ("Toast gezeigt: %s @ %s/%s sichtbar=%s"):format(tostring(data.title),
            tostring(holder:GetLeft()), tostring(holder:GetTop()), tostring(toast:IsVisible())))
    end
end

-- Midnight: C_InstanceEncounter; older clients: global function
local EncounterInProgress = (C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress) or IsEncounterInProgress
local function Paused() return EncounterInProgress and EncounterInProgress() or false end

-- Next queued toast that may show: roll results that stay wait while MAX_STICKY are up,
-- other toasts pass them in the queue
local function NextIndex()
    local sticky = 0
    for _, toast in ipairs(shown) do if toast.data and toast.data.hold then sticky = sticky + 1 end end
    for i, data in ipairs(queue) do
        if not data.hold or sticky < MAX_STICKY then return i end
    end
end

local function Pump()
    while #queue > 0 and #shown < MAX_SHOWN and not Paused() do
        local index = NextIndex()
        if not index then return end
        Show(table.remove(queue, index))
    end
end

function Release(toast)
    toast:Hide()
    toast.close:Hide()
    toast:StopTimer()
    HideRollPanel(toast)
    toast.data, toast.y = nil, nil
    for i, t in ipairs(shown) do
        if t == toast then table.remove(shown, i) break end
    end
    pool[#pool + 1] = toast
    Layout()
    Pump()
end

-- New toast; same key updates the existing one (shown or queued) instead
local function Add(data)
    if data.key then
        for _, toast in ipairs(shown) do
            local old = toast.data
            if old.key == data.key then
                if data.merge then data.merge(old, data) end
                toast.age = math.min(toast.age, FADE_IN) -- restart timer
                if toast.timer:IsShown() then toast:StartTimer() end -- countdown restarts with it
                toast.flashLeft = FLASH_TIME
                Render(toast)
                Layout()
                return
            end
        end
        for _, old in ipairs(queue) do
            if old.key == data.key then
                if data.merge then data.merge(old, data) end
                return
            end
        end
    end
    queue[#queue + 1] = data
    Pump()
end

local function MergeCount(old, new) old.count = (old.count or 1) + (new.count or 1) end

-- Loot -------------------------------------------------------------------------------------

local recentLoot = {} -- link -> time (chat and loot toast report the same loot)

local function SeenRecently(link)
    local now, seen = GetTime(), recentLoot[link]
    recentLoot[link] = now
    return seen and now - seen < MERGE_WINDOW
end

local function AddItem(link, quantity, title, force)
    if not link or SeenRecently(link) then return end
    local item = Item:CreateFromItemLink(link)
    if item:IsItemEmpty() then return end
    item:ContinueOnItemLoad(function()
        local quality = item:GetItemQuality() or 0
        local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(link)
        if not force and quality < MIN_QUALITY and classID ~= Enum.ItemClass.Questitem then return end
        Add({
            key = "item:" .. link, title = title or (ns.FishingToastTitle and ns.FishingToastTitle(link)) or L["Loot"],
            text = item:GetItemName(), link = link,
            icon = item:GetItemIcon(), quality = quality, count = quantity or 1, merge = MergeCount,
        })
    end)
end

-- Own loot from chat (mobs, chests, quest rewards): link and quantity parsed locale-independently,
-- player via GUID. In instances the text may be a secret value -> skip.
ns:On("CHAT_MSG_LOOT", "Toasts.lua:447", function(_, text, _, _, _, _, _, _, _, _, _, _, guid)
    if not Enabled() or issecretvalue(text) or issecretvalue(guid) then return end
    local link = text:match("|c.-|Hitem:.-|h.-|h|r") or text:match("|Hitem:.-|h.-|h")
    if not link then return end
    if guid ~= UnitGUID("player") then
        if ns.GroupLootFromChat then ns.GroupLootFromChat(link, guid) end
        return
    end
    local quantity = tonumber(text:match("|hx(%d+)") or text:match("|h|rx(%d+)")) or 1 -- "%sx%d"
    AddItem(link, quantity)
end)

-- Group loot ------------------------------------------------------------------------------
-- Roll results from C_LootHistory (winner, all rolls) and loot party members get without a roll
-- (chat). Group only, same quality threshold as own loot. Hovering a roll toast lists all rolls.
local function GroupLootEnabled() return Enabled() and ns.db.toastsGroupLoot ~= false and IsInGroup() end
local wonLinks = {} -- link -> time: don't repeat it as party member loot

local ROLL_STATE = {}
local function RollStateText(state)
    if not next(ROLL_STATE) and Enum.EncounterLootDropRollState then
        local S = Enum.EncounterLootDropRollState
        ROLL_STATE[S.NeedMainSpec] = NEED or "Need"
        ROLL_STATE[S.NeedOffSpec] = (NEED or "Need") .. " (" .. L["off-spec"] .. ")"
        ROLL_STATE[S.Transmog] = TRANSMOGRIFICATION or "Transmog"
        ROLL_STATE[S.Greed] = GREED or "Greed"
        ROLL_STATE[S.NoRoll] = L["no roll yet"]
        ROLL_STATE[S.Pass] = PASS or "Pass"
    end
    return ROLL_STATE[state] or "?"
end

local function ClassColored(name, class)
    local color = class and RAID_CLASS_COLORS[class]
    return color and color:WrapTextInColorCode(name) or name
end

-- Tooltip lines "Name   Need 87 [check]"
function ns.AddRollLines(tooltip, rolls)
    tooltip:AddLine(" ")
    for _, roll in ipairs(rolls) do
        local right = RollStateText(roll.state) .. (roll.roll and (" " .. roll.roll) or "")
        if roll.isWinner then right = right .. " |A:common-icon-checkmark:12:12|a" end
        local r, g, b = 0.8, 0.8, 0.8
        if roll.isWinner then r, g, b = unpack(ns.UI.ACCENT) end
        tooltip:AddDoubleLine(ClassColored(roll.playerName or "?", roll.playerClass), right, 1, 1, 1, r, g, b)
    end
end

-- Compact roll list next to a roll result (#52): same icons as the mUI roll frame
-- (Loot/LootRoll.lua). Loot history knows no disenchant state.
local ROLL_ICON
local function RollIcon(state)
    if not ROLL_ICON and Enum.EncounterLootDropRollState then
        local S = Enum.EncounterLootDropRollState
        ROLL_ICON = {
            [S.NeedMainSpec] = { "RollNeed", { 0.9, 0.76, 0.36 } },
            [S.NeedOffSpec] = { "RollNeed", { 0.7, 0.62, 0.42 } },
            [S.Transmog] = { "RollTransmog", { 0.56, 0.8, 0.71 } },
            [S.Greed] = { "Gold", { 0.79, 0.79, 0.79 } },
            [S.NoRoll] = { "Hourglass", { 0.48, 0.47, 0.44 } },
            [S.Pass] = { "Close", { 0.48, 0.47, 0.44 } },
        }
    end
    return ROLL_ICON and ROLL_ICON[state] or { "Hourglass", { 0.48, 0.47, 0.44 } }
end

local ROLL_ROW, ROLL_PAD = 20, 8
local rollPanel
local function RollPanel()
    if rollPanel then return rollPanel end
    local UI = ns.UI
    rollPanel = CreateFrame("Frame", nil, UIParent)
    rollPanel:SetFrameStrata("TOOLTIP")
    rollPanel:SetWidth(ns.Snap(190))
    local bg = rollPanel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.RuneFrame(rollPanel, { small = true })
    rollPanel.rows = {}
    function rollPanel:Row(i)
        if self.rows[i] then return self.rows[i] end
        local row = CreateFrame("Frame", nil, self)
        row:SetHeight(ROLL_ROW)
        row:SetPoint("TOPLEFT", ROLL_PAD, -ROLL_PAD - (i - 1) * ROLL_ROW)
        row:SetPoint("RIGHT", -ROLL_PAD, 0)
        row.icon = UI.Icon(row, "RollNeed", 14)
        row.icon:SetPoint("LEFT")
        row.roll = UI.Text(row, 12, "RIGHT")
        row.roll:SetPoint("LEFT", row.icon, "RIGHT", 2, 0)
        row.roll:SetWidth(30)
        row.check = UI.Icon(row, "Check", 13, UI.ACCENT)
        row.check:SetPoint("RIGHT")
        row.name = UI.Text(row, 12, "LEFT")
        row.name:SetPoint("LEFT", row.roll, "RIGHT", 10, 0)
        row.name:SetPoint("RIGHT", row.check, "LEFT", -4, 0)
        row.name:SetWordWrap(false)
        self.rows[i] = row
        return row
    end
    return rollPanel
end

ShowRollPanel = function(toast, rolls)
    local panel = RollPanel()
    for i, roll in ipairs(rolls) do
        local row = panel:Row(i)
        local spec = RollIcon(roll.state)
        ns.SetIcon(row.icon, spec[1])
        row.icon:SetVertexColor(unpack(spec[2]))
        row.roll:SetText(roll.roll or "–")
        row.roll:SetTextColor(unpack(roll.isWinner and ns.UI.ACCENT or (roll.roll and ns.UI.TEXT or ns.UI.MUTED)))
        row.name:SetText(ClassColored(roll.playerName or "?", roll.playerClass))
        row.check:SetShown(roll.isWinner and true or false)
        row:Show()
    end
    for i = #rolls + 1, #panel.rows do panel.rows[i]:Hide() end
    panel:SetHeight(ns.Snap(2 * ROLL_PAD + #rolls * ROLL_ROW))
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", toast, "TOPRIGHT", ns.Snap(12) + ns.SmallFrameReach() * 2, 0)
    panel.owner = toast
    panel:Show()
end

HideRollPanel = function(toast)
    if rollPanel and rollPanel.owner == toast then
        rollPanel:Hide()
        rollPanel.owner = nil
    end
end

-- How long roll results stay (setting, seconds; 0 = until closed)
local function RollHold()
    local seconds = ns.db.rollResultHold or 0
    return seconds > 0 and seconds or math.huge
end

local function Quality(link)
    local quality = C_Item.GetItemQualityByID(link)
    return Readable(quality) and quality or nil
end

ns:On("LOOT_HISTORY_UPDATE_DROP", "Toasts.lua:589", function(_, encounterID, lootListKey)
    if not GroupLootEnabled() or not C_LootHistory then return end
    local info = C_LootHistory.GetSortedInfoForDrop(encounterID, lootListKey)
    if not info or not (info.winner or info.allPassed) or not Readable(info.itemHyperlink) then return end
    local link = info.itemHyperlink
    local quality = Quality(link)
    if quality and quality < MIN_QUALITY then return end
    local winner = info.winner
    local title, text = L["Everyone passed"], C_Item.GetItemNameByID(link) or link
    if winner then
        title = L["Won · %s"]:format(RollStateText(winner.state) .. (winner.roll and (" " .. winner.roll) or ""))
        local who = winner.isSelf and L["you"] or winner.playerName or "?"
        text = text .. "  " .. ns.UI.ArrowMarkup(11) .. " " .. ClassColored(who, winner.playerClass)
        wonLinks[link] = GetTime()
        if winner.isSelf then recentLoot[link] = GetTime() end -- avoid a duplicate own loot toast
    end
    Add({
        key = "drop:" .. encounterID .. ":" .. lootListKey, title = title, text = text, link = link,
        icon = C_Item.GetItemIconByID(link), quality = quality, rolls = info.rollInfos,
        hold = RollHold(), closable = true, -- #52: stays until closed or the set time after hovering
    })
end)

-- Party member loot (chat): wait briefly - if it came from a roll, the roll toast covers it
function ns.GroupLootFromChat(link, guid)
    -- some loot lines (e.g. after rolls) come without a player GUID
    if not GroupLootEnabled() or not Readable(guid) or guid == "" then return end
    ns.After("Timer Toasts.lua:616", 1.5, function()
        local won = wonLinks[link]
        if won and GetTime() - won < 15 then return end
        local quality = Quality(link)
        if not quality or quality < MIN_QUALITY then return end
        local _, class, _, _, _, name = GetPlayerInfoByGUID(guid)
        if not Readable(name) or not name then return end
        Add({
            key = "group:" .. guid .. ":" .. link, title = L["Loot · %s"]:format(ClassColored(name, class)),
            text = C_Item.GetItemNameByID(link) or link, link = link, icon = C_Item.GetItemIconByID(link),
            quality = quality, count = 1, merge = MergeCount,
        })
    end)
end

-- Gold: every gain, merged
local lastMoney

local function MoneyText(copper)
    return C_CurrencyInfo.GetCoinTextureString(copper)
end

ns:On("PLAYER_ENTERING_WORLD", "Toasts.lua:638", function() lastMoney = GetMoney() end)
ns:On("PLAYER_MONEY", "Toasts.lua:639", function()
    local money = GetMoney()
    local gain = lastMoney and money - lastMoney or 0
    lastMoney = money
    if not Enabled() or gain <= 0 then return end
    Add({
        key = "money", title = L["Gold"], icon = 133784, amount = gain, text = MoneyText(gain),
        color = { 1, 0.82, 0 },
        merge = function(old, new) old.amount = old.amount + new.amount; old.text = MoneyText(old.amount) end,
    })
end)

-- Currencies
local QUESTION_MARK_ICON = 134400 -- INV_Misc_QuestionMark
ns:On("CURRENCY_DISPLAY_UPDATE", "Toasts.lua:653", function(_, currencyID, _, change)
    if not Enabled() or not currencyID or not change or change <= 0 then return end
    local info = C_CurrencyInfo.GetCurrencyInfo(currencyID)
    if not info or info.isHeader or not info.discovered or not info.name or info.name == "" then return end
    -- hidden tracker currencies (Retail: "12.x Professions - Tracker - ...") have no icon of their own
    if not info.iconFileID or info.iconFileID == QUESTION_MARK_ICON then return end
    Add({
        key = "currency:" .. currencyID, title = L["Currency"], text = info.name, icon = info.iconFileID,
        quality = info.quality, count = change, countText = "+" .. BreakUpLargeNumbers(change),
        link = C_CurrencyInfo.GetCurrencyLink(currencyID),
        merge = function(old, new)
            old.count = old.count + new.count
            old.countText = "+" .. BreakUpLargeNumbers(old.count)
        end,
    })
end)

ns:On("MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "Toasts.lua:670", function(_, factionID, level)
    if not Enabled() then return end
    local data = C_MajorFactions.GetMajorFactionData(factionID)
    if not data then return end
    Add({ title = L["Renown"], text = data.name, icon = 236681, color = ns.UI.ACCENT, countText = tostring(level) })
end)

-- Events taken over from Blizzard ------------------------------------------------------------

local function ShouldToastAchievement(id, alreadyEarned)
    local _, _, _, _, _, _, _, _, flags, _, _, isGuild = GetAchievementInfo(id)
    if not isGuild and alreadyEarned then
        return bit.band(flags or 0, ACHIEVEMENT_FLAGS_TOAST_ON_REPEAT_COMPLETION or 0) ~= 0
    end
    return true
end

local HANDLERS = {
    ACHIEVEMENT_EARNED = function(id, alreadyEarned)
        if not ShouldToastAchievement(id, alreadyEarned) then return end
        local _, name, points, _, _, _, _, _, _, icon, _, isGuild = GetAchievementInfo(id)
        Add({ title = isGuild and L["Guild achievement"] or L["Achievement"], text = name, icon = icon,
            color = { 1, 0.82, 0 }, countText = points and points > 0 and tostring(points) or nil,
            link = GetAchievementLink(id) })
    end,
    CRITERIA_EARNED = function(id, description, alreadyEarned)
        if not ShouldToastAchievement(id, alreadyEarned) then return end
        local _, name, _, _, _, _, _, _, _, icon = GetAchievementInfo(id)
        Add({ title = L["Achievement progress"] .. ": " .. (name or ""), text = description, icon = icon,
            link = GetAchievementLink(id) })
    end,
    LOOT_ITEM_ROLL_WON = function(link, quantity) AddItem(link, quantity, L["Roll won"], true) end,
    SHOW_LOOT_TOAST = function(typeID, link, quantity, _, _, isPersonal)
        if typeID == "item" then
            -- no force: Forever reports all loot here, including grey and white
            AddItem(link, quantity)
        elseif typeID == "currency" and isPersonal then
            AddItem(link, quantity, nil, true)
        end -- gold comes via PLAYER_MONEY
    end,
    SHOW_LOOT_TOAST_UPGRADE = function(link, quantity) recentLoot[link] = nil; AddItem(link, quantity, L["Upgraded"], true) end,
    SHOW_LOOT_TOAST_LEGENDARY_LOOTED = function(link) recentLoot[link] = nil; AddItem(link, 1, L["Legendary"], true) end,
    QUEST_TURNED_IN = function(questID, xp, money)
        local title = C_QuestLog.GetTitleForQuestID(questID)
        if not title then return end
        Add({ title = L["Quest completed"], text = title, icon = 236669, color = { 1, 0.82, 0 },
            countText = xp and xp > 0 and (BreakUpLargeNumbers(xp) .. " " .. L["XP"]) or nil })
    end,
    QUEST_LOOT_RECEIVED = function() end, -- rewards arrive as loot via chat
    NEW_MOUNT_ADDED = function(mountID)
        local name, spellID, icon = C_MountJournal.GetMountInfoByID(mountID)
        Add({ title = L["New mount"], text = name, icon = icon, color = ns.UI.ACCENT,
            link = spellID and C_Spell.GetSpellLink(spellID) or nil })
    end,
    NEW_PET_ADDED = function(petGUID)
        local info = C_PetJournal.GetPetInfoTableByPetID(petGUID)
        if not info then return end
        Add({ title = L["New pet"], text = info.customName or info.name, icon = info.icon, color = ns.UI.ACCENT })
    end,
    NEW_TOY_ADDED = function(itemID)
        local _, name, icon = C_ToyBox.GetToyInfo(itemID)
        Add({ title = L["New toy"], text = name, icon = icon, color = ns.UI.ACCENT,
            link = C_ToyBox.GetToyLink and C_ToyBox.GetToyLink(itemID) or nil })
    end,
    TRANSMOG_COLLECTION_SOURCE_ADDED = function(sourceID)
        local info = C_TransmogCollection.GetSourceInfo(sourceID)
        if not info or not info.itemID then return end
        -- always transmog pink: appearances are often white/grey and look colorless
        local tm = TRANSMOGRIFY_FONT_COLOR
        Add({ key = "transmog:" .. sourceID, title = L["New appearance"], text = info.name,
            icon = C_Item.GetItemIconByID(info.itemID), color = tm and { tm.r, tm.g, tm.b } or { 1, 0.5, 1 } })
    end,
    NEW_RECIPE_LEARNED = function(recipeID)
        local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
        if not info then return end
        Add({ title = L["New recipe"], text = info.name, icon = info.icon, color = ns.UI.ACCENT })
    end,
}
HANDLERS.TRANSMOG_COSMETIC_COLLECTION_SOURCE_ADDED = HANDLERS.TRANSMOG_COLLECTION_SOURCE_ADDED

-- Flush held-back toasts after the encounter
ns:On("ENCOUNTER_END", "Toasts.lua:751", function() ns.After("Timer Toasts.lua:751", 0.5, Pump) end)
ns:On("PLAYER_REGEN_ENABLED", "Toasts.lua:752", Pump)

ns:On("PLAYER_LOGIN", "Toasts.lua:754", function()
    if not Enabled() then return end
    PlaceHolder()
    if DamageMeterSessionWindow1 then
        -- Meter moved/resized -> toasts follow (position is only recomputed on show)
        ns.HookScript(DamageMeterSessionWindow1, "OnShow", "OnShow Toasts.lua:759", PlaceHolder)
    end
    for _, event in ipairs(TAKEN_OVER) do
        if AlertFrame then AlertFrame:UnregisterEvent(event) end
        ns:On(event, "Toasts.lua:763", function(_, ...) HANDLERS[event](...) end)
    end
end)

-- Demo (Settings > Toasts): looping live sequence through the real Add path - toasts arrive one
-- by one (queued past five), gold and an item count up with a flash, expired ones fade out.

local DEMO_STEP = 0.7
local demoTicker, demoStep

local function DemoMoney(amount)
    return { key = "demo:money", demo = true, title = L["Gold"], icon = 133784, color = { 1, 0.82, 0 },
        amount = amount, text = MoneyText(amount),
        merge = function(old, new) old.amount = old.amount + new.amount; old.text = MoneyText(old.amount) end }
end

local function DemoItem(text, icon, quality, key)
    return { key = key, demo = true, title = L["Loot"], text = text, icon = icon, quality = quality, count = 1,
        merge = MergeCount }
end

-- Demo names from the client so the preview follows the game language
local function SpellName(id, fallback)
    return C_Spell.GetSpellName(id) or fallback
end

local function DemoActions()
    local accent = ns.UI.ACCENT
    local list = {
        DemoItem(L["Blade of the Storm"], 135349, Enum.ItemQuality.Epic, "demo:blade"),
        DemoItem(L["Stormforged Shoulderguards"], 135056, Enum.ItemQuality.Rare, "demo:shoulder"),
        DemoMoney(1234567),
        { demo = true, title = L["Achievement"], text = L["The Storm Breaks Loose"], icon = 236669, color = { 1, 0.82, 0 }, countText = "10" },
        DemoMoney(254321),
        DemoItem(L["Stormforged Shoulderguards"], 135056, Enum.ItemQuality.Rare, "demo:shoulder"),
        DemoItem(L["Stormbreaker"], 135350, Enum.ItemQuality.Legendary, "demo:legendary"),
        -- group roll result (hover: all rolls)
        { key = "demo:roll", demo = true, closable = true, hold = RollHold(), title = L["Won · %s"]:format((NEED or "Need") .. " 87"),
            text = (C_Item.GetItemNameByID(19019) or "Donnerzorn") .. "  " .. ns.UI.ArrowMarkup(11) .. " " .. RAID_CLASS_COLORS.SHAMAN:WrapTextInColorCode("Thrall"),
            icon = C_Item.GetItemIconByID(19019), quality = Enum.ItemQuality.Legendary, link = "item:19019",
            rolls = {
                { playerName = "Thrall", playerClass = "SHAMAN", state = 0, roll = 87, isWinner = true },
                { playerName = "Jaina", playerClass = "MAGE", state = 0, roll = 54 },
                { playerName = "Koratal", playerClass = "HUNTER", state = 3, roll = 92 },
                { playerName = "Uther", playerClass = "PALADIN", state = 5 },
            } },
        DemoMoney(98765),
        -- Battle.net (Toasts/BNetToasts.lua): friend online / broadcast / offline
        { demo = true, titleSize = 12, title = "Jaina#2104", color = { 0.51, 0.773, 1 }, icon = ns.IconPath("Friends"),
            text = "Jaina, " .. L["Level %d %s"]:format(60, LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE.MAGE or "Mage") .. " – |cff33ff33" .. (BN_TOAST_ONLINE or "online") .. "|r" },
        { demo = true, titleSize = 12, title = "Thrall#1337", color = { 0.51, 0.773, 1 }, icon = ns.IconPath("Friends"),
            text = L["Onyxia tonight?"] },
        -- durability (Toasts/Extras.lua) and profession reminder (Toasts/ProfessionReminder.lua)
        { demo = true, title = L["Repair soon"], text = L["Lowest item at %d %%"]:format(18),
            icon = "Interface\\Icons\\Trade_BlackSmithing", color = { 1, 0.6, 0.1 } },
        { demo = true, title = SpellName(2018, "Blacksmithing") .. " 75/75", icon = ns.IconPath("Crafting"), color = accent,
            text = L["%s can be learned at the trainer"]:format(L["Journeyman"]) },
        -- weapon skill reminder (Toasts/WeaponSkillReminder.lua, Forever)
        { demo = true, title = (C_Item.GetItemSubClassInfo(Enum.ItemClass.Weapon, 7) or "Swords") .. " 45/100", icon = 135274, color = accent,
            text = L["Too low for your level, you miss more often."] },
        { demo = true, titleSize = 12, title = "Uther#4711", color = { 0.6, 0.59, 0.56 }, icon = ns.IconPath("Friends"),
            text = BN_TOAST_OFFLINE or "offline" },
        -- buff reminder (Toasts/BuffReminder.lua, Forever)
        { demo = true, title = L["Buff missing"], text = SpellName(1459, "Arcane Intellect") .. ", " .. L["%s (old rank)"]:format(SpellName(168, "Frost Armor")),
            icon = 135932, color = { 1, 0.82, 0 } },
        -- class quest reminder (Quests/ClassQuestReminder.lua, Forever)
        { demo = true, title = L["Class quest: %s"]:format(L["Bear Form"]), text = "Denatharion, Darnassus",
            icon = "Interface\\Icons\\ClassIcon_Druid", color = { 1, 0.49, 0.04 } },
        { demo = true, title = L["New mount"], text = SpellName(8394, "Striped Frostsaber"), icon = C_Spell.GetSpellTexture(8394) or 132265, color = accent },
        { demo = true, title = L["Quest completed"], text = L["A Storm Is Brewing"], icon = 236669, color = { 1, 0.82, 0 }, countText = L["%s XP"]:format(BreakUpLargeNumbers(12500)) },
    }
    -- trainer: recommended spells open (Talents/TrainerInfo.lua, Forever), list on hover
    if ns.TrainerInfo and ns.TrainerInfo.DemoTooltip then
        table.insert(list, #list - 2, { demo = true, closable = true, hold = 5, title = L["Class trainer"],
            text = L["Recommended spells to learn: %d"]:format(3), icon = 136243, color = { 1, 0.82, 0 },
            tooltip = ns.TrainerInfo.DemoTooltip })
    end
    return list
end

local function DemoTick()
    local actions = DemoActions()
    demoStep = demoStep + 1
    if actions[demoStep] then
        Add(actions[demoStep])
    else
        -- all expired -> restart (a roll result that stays doesn't hold the loop up)
        for _, toast in ipairs(shown) do if not toast.data.hold then return end end
        for _, data in ipairs(queue) do if not data.hold then return end end
        demoStep = 0
    end
end

ns.ToastsDemo = {
    Start = function()
        PlaceHolder()
        demoStep = 0
        if demoTicker then demoTicker:Cancel() end
        demoTicker = ns.NewTicker("Timer Toasts.lua:861", DEMO_STEP, DemoTick)
        DemoTick()
    end,
    Stop = function()
        if demoTicker then demoTicker:Cancel() end
        demoTicker = nil
        for i = #queue, 1, -1 do
            if queue[i].demo then table.remove(queue, i) end
        end
        for i = #shown, 1, -1 do
            if shown[i].data and shown[i].data.demo then Release(shown[i]) end
        end
    end,
    IsActive = function() return demoTicker ~= nil end,
}

-- Sticky entries changed their height: move the toast stack (slides like a removed toast)
function ns.ToastRelayout()
    if #shown == 0 then PlaceHolder() end
    Layout()
end

-- Sticky entries at the top of the toast column, in this order: queue (QueueStatus.lua), the buff
-- button (UnitFrames/BuffHelper.lua), then RareScanner's alert (Toasts/RareScanner.lua). Each
-- reports its height; toasts start below all of them.
local reserves = {}
local reserveListeners = {}
function ns.SetToastReserve(key, height)
    if (reserves[key] or 0) == height then return end
    reserves[key] = height
    local total = 0
    for _, h in pairs(reserves) do total = total + h end
    ns.toastReserve = total
    ns.ToastRelayout()
    if ns.OnToastReserveChanged then ns.OnToastReserveChanged() end
    for _, fn in ipairs(reserveListeners) do fn() end
end
-- more than one module can follow the reserves (buff button, RareScanner alert)
function ns.OnToastReserve(fn) reserveListeners[#reserveListeners + 1] = fn end
function ns.ToastReserveOf(key) return reserves[key] or 0 end

-- For other modules: returns true if a toast is shown; false (toasts off) means show a fallback
function ns.AddToast(data)
    if not Enabled() then return false end
    Add(data)
    return true
end

-- Toast with this key on screen or waiting?
function ns.ToastShown(key)
    for _, toast in ipairs(shown) do if toast.data and toast.data.key == key then return true end end
    for _, data in ipairs(queue) do if data.key == key then return true end end
    return false
end

-- Take the toast with this key away (shown or waiting), e.g. once its reason is gone
function ns.RemoveToast(key)
    for i = #queue, 1, -1 do if queue[i].key == key then table.remove(queue, i) end end
    for i = #shown, 1, -1 do
        local toast = shown[i]
        if toast.data and toast.data.key == key then
            if toast:IsMouseOver() then GameTooltip:Hide() end
            Release(toast)
        end
    end
end

-- Blizzard HelpTips anchor to buttons mUI hides or replaces (bags, micro menu) and would float
-- somewhere on screen. If the anchor is invisible, show the tip as a toast and acknowledge it.
local function AnchorHidden(region)
    if type(region) ~= "table" or not region.IsVisible then return false end
    if region.IsForbidden and region:IsForbidden() then return false end
    return not region:IsVisible() or (region.GetEffectiveAlpha and region:GetEffectiveAlpha() < 0.05)
end

-- Blizzard forgets that its "unspent talent points" tip was closed and shows it again on every talent
-- event: one toast per session, and none after the level-up display has announced the point
local talentTipDone

if HelpTip and HelpTip.Show then
    ns.Hook("Hook Toasts.lua:937", HelpTip, "Show", function(_, parent, info, relativeRegion)
        if not (Enabled() and info and info.text) then return end
        if not AnchorHidden(relativeRegion or parent) then return end
        local text = info.text
        ns.After("Timer Toasts.lua:941", 0, function()
            if HelpTip.Acknowledge then pcall(HelpTip.Acknowledge, HelpTip, parent, text) end
            if HelpTip.Hide then pcall(HelpTip.Hide, HelpTip, parent, text) end
        end)
        if text == TALENT_MICRO_BUTTON_UNSPENT_TALENTS then
            if talentTipDone then return end
            talentTipDone = true
        end
        Add({ title = L["Tip"], text = (text:gsub("\n+", " ")), icon = ns.IconPath("Assistant"), color = { 0.56, 0.8, 0.71 } })
    end)
    ns:On("PLAYER_LEVEL_UP", "Toasts.lua:955", function(_, _, _, _, talents)
        if Readable(talents) and talents > 0 and ns.LevelUpDisplayOn and ns.LevelUpDisplayOn() then talentTipDone = true end
    end)
end
