-- Items marked "Protect" (Junk.lua) can't be deleted or sold to a merchant until the mark is removed.
-- Protects profession tools the same way (setting "Bags > Protect profession tools"):
--   on (default): deletion is cancelled, the tool stays in the bag and an alert is shown.
--   off:          Blizzard's delete dialog gets a big red "PROFESSION TOOL!" banner.
-- Detection: fixed list of tools (Classic/Forever) plus all fishing poles.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local TOOLS = {
    [7005] = true,  -- Skinning Knife
    [2901] = true,  -- Mining Pick
    [5956] = true,  -- Blacksmith Hammer
    [6219] = true,  -- Arclight Spanner
    [10498] = true, -- Gyromatic Micro-Adjustor
    [6218] = true, [6339] = true, [11130] = true, [11145] = true, [16207] = true, -- Runed rods (Enchanting)
    [5060] = true,  -- Thieves' Tools (Lockpicking)
    [4471] = true,  -- Flint and Tinder (own cooking fire)
    [9149] = true,  -- Philosopher's Stone (alchemy transmutes)
    [6256] = true, [6365] = true, [6366] = true, [6367] = true, [12225] = true, [19022] = true, [19970] = true, -- fishing poles
}
local FISHING_POLE_CLASS, FISHING_POLE_SUBCLASS = 2, 20

local DIALOGS = { "DELETE_ITEM", "DELETE_GOOD_ITEM", "DELETE_QUEST_ITEM", "DELETE_GOOD_QUEST_ITEM", "DELETE_GOOD_ITEM_GAMEPAD" }

local function IsTool(itemID)
    if not itemID then return false end
    if TOOLS[itemID] then return true end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
    return classID == FISHING_POLE_CLASS and subclassID == FISHING_POLE_SUBCLASS
end
ns.IsProfessionTool = IsTool

local function Marked(itemID) return ns.BagItemMarked ~= nil and ns.BagItemMarked(itemID) end
local function Guarded(itemID)
    return Marked(itemID) or (ns.db.protectTools ~= false and IsTool(itemID))
end
local function GuardText(itemID, name)
    return (Marked(itemID) and L["%s is protected."] or L["%s is a profession tool and protected."]):format(name or "")
end

local function CursorItem()
    local kind, itemID = GetCursorInfo()
    if kind == "item" then return itemID end
end

-- Own alert: slightly smaller than raid warnings, slightly below Blizzard's error line,
-- with a soft fade in/out (no pulse).
local alert
local function Alert(text)
    if not alert then
        alert = CreateFrame("Frame", nil, UIParent)
        alert:SetFrameStrata("HIGH")
        alert:SetSize(900, 60)
        alert:SetPoint("TOP", 0, -230)
        alert.text = alert:CreateFontString(nil, "OVERLAY")
        ns.SetFont(alert.text, 20, "OUTLINE", "bold")
        alert.text:SetPoint("TOP")
        alert.text:SetWidth(900)
        alert.text:SetSpacing(3)
        alert.text:SetTextColor(1, 0.35, 0.3)
        alert.anim = alert:CreateAnimationGroup()
        local fadeIn = alert.anim:CreateAnimation("Alpha")
        fadeIn:SetFromAlpha(0) fadeIn:SetToAlpha(1) fadeIn:SetDuration(0.25) fadeIn:SetOrder(1)
        local fadeOut = alert.anim:CreateAnimation("Alpha")
        fadeOut:SetFromAlpha(1) fadeOut:SetToAlpha(0) fadeOut:SetDuration(0.8) fadeOut:SetStartDelay(3) fadeOut:SetOrder(2)
        ns.SetScript(alert.anim, "OnFinished", "OnFinished ToolGuard.lua:67", function() alert:Hide() end)
    end
    alert.text:SetText(text)
    alert.anim:Stop()
    alert:Show()
    alert.anim:Play()
    PlaySound(SOUNDKIT.IG_PLAYER_INVITE_DECLINE or 857)
end

-- warning banner above the delete dialog
local banner
local function ShowBanner(dialog, itemName)
    if not banner then
        local UI = ns.UI
        banner = CreateFrame("Frame", nil, UIParent)
        banner:SetFrameStrata("FULLSCREEN_DIALOG")
        banner:SetHeight(58)
        local bg = banner:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.55, 0.05, 0.05, 0.95)
        ns.AddBorder(banner)
        for _, edge in ipairs(ns.AddBorder(banner, true, 2)) do edge:SetVertexColor(1, 0.35, 0.3) end
        local icon = banner:CreateTexture(nil, "ARTWORK")
        icon:SetSize(30, 30)
        icon:SetPoint("LEFT", 12, 0)
        icon:SetAtlas("services-icon-warning")
        banner.title = UI.Text(banner, 16, "LEFT", { 1, 0.95, 0.9 })
        banner.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 2)
        banner.title:SetPoint("RIGHT", -12, 0)
        banner.text = UI.Text(banner, 12, "LEFT", { 1, 0.8, 0.75 })
        banner.text:SetPoint("TOPLEFT", banner.title, "BOTTOMLEFT", 0, -4)
        banner.text:SetPoint("RIGHT", -12, 0)
        ns.SetOnUpdate(banner, "OnUpdate ToolGuard.lua:99", function(self)
            if not (self.dialog and self.dialog:IsShown()) then self:Hide() end
        end)
    end
    banner.dialog = dialog
    banner.title:SetText(L["PROFESSION TOOL!"])
    banner.text:SetText(L["%s is needed for your profession. Really delete it?"]:format(itemName or ""))
    banner:ClearAllPoints()
    banner:SetPoint("BOTTOMLEFT", dialog, "TOPLEFT", 0, 6)
    banner:SetPoint("BOTTOMRIGHT", dialog, "TOPRIGHT", 0, 6)
    banner:Show()
    PlaySound(SOUNDKIT.RAID_WARNING or 8959)
end

local function VisibleDeleteDialog()
    for _, which in ipairs(DIALOGS) do
        local dialog = StaticPopup_FindVisible and StaticPopup_FindVisible(which)
        if dialog then return dialog, which end
    end
end

ns:On("DELETE_ITEM_CONFIRM", "ToolGuard.lua:120", function(_, itemName)
    local itemID = CursorItem()
    if not (IsTool(itemID) or Marked(itemID)) then return end
    -- Blizzard shows the dialog during this same event; one frame later it is guaranteed to exist
    ns.After("Timer ToolGuard.lua:124", 0, function()
        local dialog, which = VisibleDeleteDialog()
        if Guarded(itemID) then
            if which then StaticPopup_Hide(which) end
            ClearCursor() -- item stays in the bag
            Alert(GuardText(itemID, itemName))
        elseif dialog then
            ShowBanner(dialog, itemName)
        end
    end)
end)

-- At a merchant the bag slot of a guarded item takes no right-click (Bags.lua: SyncSaleLock), and an
-- item picked up there goes straight back, so it can't be dropped on the merchant. Safety net for
-- everything else (e.g. another addon sells it): bought back at once for the sale price.
-- Intentional sale (e.g. a spare fishing pole): Shift+right-click arms it, the next plain
-- right-click sells. UseContainerItem from addon code is forbidden, so Blizzard's click must sell.
local ARM_SECONDS = 15
local buyingBack, allowSale, armTimer = false, nil, nil

local function SetAllowed(itemID)
    allowSale = itemID
    -- one frame later: the slot must not get its right-click back within the click that allows it
    ns.After("Timer ToolGuard.lua:147", 0, function() if ns.SyncSaleLocks then ns.SyncSaleLocks() end end)
end

function ns.SaleLocked(itemID)
    return itemID ~= nil and allowSale ~= itemID and Guarded(itemID)
end

function ns.WarnSaleLocked(itemID, name)
    Alert(GuardText(itemID, name or C_Item.GetItemNameByID(itemID)) .. "\n"
        .. (Marked(itemID) and L["Turn off \"Protect\" (Alt+right-click) to sell it."]
            or L["Shift+right-click, then right-click sells it anyway."]))
end

local function AtMerchant()
    return C_PlayerInteractionManager.IsInteractingWithNpcOfType(Enum.PlayerInteractionType.Merchant)
end

ns:On("CURSOR_CHANGED", "ToolGuard.lua:164", function()
    if not AtMerchant() then return end
    local itemID = CursorItem()
    if not ns.SaleLocked(itemID) then return end
    ClearCursor()
    ns.WarnSaleLocked(itemID)
end)

function ns.AllowToolSale(itemID)
    if not itemID then return end
    SetAllowed(itemID)
    if armTimer then armTimer:Cancel() end
    armTimer = ns.NewTimer("Timer ToolGuard.lua:176", ARM_SECONDS, function() SetAllowed(nil) end)
    local name = C_Item.GetItemNameByID(itemID) or ""
    ns.Print(L["Right-click %s again within %d seconds to sell it."]:format(name, ARM_SECONDS))
end

-- Buyback entries per item link that may stay there. More of a guarded item than that = just sold.
-- Counting instead of looking at the newest entry catches several quick sales in a row.
local allowed = {}
local function BuybackEntries()
    local counts, newest = {}, {}
    for i = 1, GetNumBuybackItems and GetNumBuybackItems() or 0 do
        local link = GetBuybackItemLink(i)
        if link then
            counts[link] = (counts[link] or 0) + 1
            newest[link] = i
        end
    end
    return counts, newest
end
ns:On("MERCHANT_SHOW", "ToolGuard.lua:195", function() allowed = BuybackEntries() end)

local MAX_TRIES = 3 -- e.g. bags full: then it stays in the buyback list
local lastLink, lastCount, tries = nil, 0, 0
local CheckSales
-- One buyback at a time: the list shifts with each one, so the next index is only known afterwards
local function BuyBack(index)
    buyingBack = true
    BuybackItem(index)
    ns.After("Timer ToolGuard.lua:204", 0.5, function()
        buyingBack = false
        if AtMerchant() then CheckSales(true) end
    end)
end

function CheckSales(quiet)
    if buyingBack then return end
    local counts, newest = BuybackEntries()
    for link in pairs(allowed) do
        if not counts[link] then allowed[link] = nil end
    end
    local index, soldID, soldLink
    for link, count in pairs(counts) do
        local itemID = C_Item.GetItemInfoInstant(link)
        local before = allowed[link] or 0
        if count > before and Guarded(itemID) and allowSale ~= itemID then
            index, soldID, soldLink = newest[link], itemID, link
        else
            if count > before and allowSale == itemID then
                SetAllowed(nil)
                if armTimer then armTimer:Cancel() end
            end
            allowed[link] = count
        end
    end
    if not index then return end
    local again = quiet and soldLink == lastLink and counts[soldLink] >= lastCount -- not bought back yet
    tries = again and tries + 1 or 1
    lastLink, lastCount = soldLink, counts[soldLink]
    if tries > MAX_TRIES then
        allowed[soldLink] = counts[soldLink]
        return
    end
    BuyBack(index)
    if again then return end
    ns.WarnSaleLocked(soldID, C_Item.GetItemNameByID(soldID) or soldLink)
end
ns:On("MERCHANT_UPDATE", "ToolGuard.lua:242", function() CheckSales() end)
