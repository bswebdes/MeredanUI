-- Merchant (WoW Forever): bag-styled window replacing Blizzard's MerchantFrame; item cards in two
-- scrolling columns, footer with repair all / sell junk / gold. Controls match Blizzard: right-click
-- buys, left-click picks up, shift-click picks a quantity, ctrl-click dresses up, dropping an item sells.
-- MerchantFrame is parked invisibly (OnShow/OnHide do not fire), so our window calls CloseMerchant.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("NPC") -- module MeredanUI_NPC
local L = ns.L

local WIDTH = 640
local PAD = 18
local CARD_H, CARD_GAP = 58, 8
local ICON = 40
local REPAIR_ICON = "Interface\\Icons\\Trade_BlackSmithing"
local JUNK_ICON = "Interface\\Icons\\INV_Misc_Bag_10"

local hidden = CreateFrame("Frame")
hidden:Hide()

local window, list, searchBox, gold, repairButton, junkButton, emptyText
local pluginBar -- bars of plugins (MeredanUI_API.AddMerchantFilter) under the search box
local tabs = {}
local cards = {}
local view = "shop" -- "shop" or "buyback"
local queueBox      -- reagents the crafting queue still needs (#53)
local QUEUE_ROW = 30

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.merchantWindow ~= false and ns.ModuleOn("bags")
end

local function QualityColor(quality)
    if quality then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        if r then return r, g, b end
    end
    return 1, 1, 1
end

-- Grey line under the name, e.g. "Cloth - Chest - Level 5" or "Trade Goods - 5 per purchase"
local function SubLine(link, stackCount)
    if not link then return "" end
    local _, itemType, subType, equipLoc, _, classID = C_Item.GetItemInfoInstant(link)
    local parts = {}
    if classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor then
        if subType and subType ~= "" then parts[#parts + 1] = subType end
        local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
        if slot and slot ~= subType then parts[#parts + 1] = slot end
    elseif itemType and itemType ~= "" then
        parts[#parts + 1] = itemType
    end
    local minLevel = select(5, C_Item.GetItemInfo(link))
    if minLevel and minLevel > 1 then parts[#parts + 1] = L["Level %d"]:format(minLevel) end
    if stackCount and stackCount > 1 then parts[#parts + 1] = L["%d per purchase"]:format(stackCount) end
    return table.concat(parts, " · ")
end

-- Price as coin string, plus currency icons for extended-cost items
local function PriceText(index, price, extended)
    local text = ""
    if price and price > 0 then text = GetMoneyString(price, true) end
    if extended then
        for i = 1, (GetMerchantItemCostInfo(index) or 0) do
            local texture, value = GetMerchantItemCostItem(index, i)
            if texture and value then
                text = text .. (text ~= "" and "  " or "") .. value .. " |T" .. texture .. ":0|t"
            end
        end
    end
    return text
end

-- Card -------------------------------------------------------------------------------------------

-- Cursor like Blizzard: buy (red if unaffordable), buyback, dress-up with ctrl
local function UpdateCursor(card)
    if not card.index then return end
    if IsModifiedClick("DRESSUP") then
        ShowInspectCursor()
    elseif view == "shop" then
        SetCursor(CanAffordMerchantItem(card.index) == false and "BUY_ERROR_CURSOR" or "BUY_CURSOR")
    else
        ShowBuybackSellCursor(card.index)
    end
end

local function CardEnter(card)
    card.hover:Show()
    if not card.index then return end
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    if view == "shop" then
        GameTooltip:SetMerchantItem(card.index)
        GameTooltip_ShowCompareItem(GameTooltip)
    else
        GameTooltip:SetBuybackItem(card.index)
    end
    GameTooltip:Show()
    UpdateCursor(card)
    ns.SetOnUpdate(card, "OnUpdate Merchant.lua:99", UpdateCursor) -- modifier/gold can change while hovering
end

local function CardLeave(card)
    card.hover:Hide()
    ns.SetOnUpdate(card, "OnUpdate Merchant.lua:104", nil)
    GameTooltip:Hide()
    ResetCursor()
end

local function Buy(card, quantity)
    if card.extended then
        MerchantFrame_ConfirmExtendedItemCost(card, quantity)
    elseif card.price and card.price >= (MERCHANT_HIGH_PRICE_COST or 1500000) then
        MerchantFrame_ConfirmHighCostItem(card, quantity)
    else
        BuyMerchantItem(card.index, quantity)
    end
end

local function CardClick(card, button)
    if not card.index then return end
    if view == "buyback" then
        BuybackItem(card.index)
        return
    end
    if HandleModifiedItemClick(card.link) then return end
    if IsModifiedClick("SPLITSTACK") then
        local maxStack = GetMerchantItemMaxStack(card.index)
        if maxStack and maxStack > 1 then
            StackSplitFrame:OpenStackSplitFrame(maxStack, card, "BOTTOMLEFT", "TOPLEFT", card.count)
            return
        end
    end
    if button == "RightButton" then
        Buy(card)
    else
        PickupMerchantItem(card.index) -- dropping into a bag buys (like Blizzard)
    end
end

-- Dropping an item on the window or a card sells it
local function SellCursorItem()
    if CursorHasItem() then PickupMerchantItem(0) end
end

local function Card(i)
    if cards[i] then return cards[i] end
    local UI = ns.UI
    local card = CreateFrame("Button", nil, list.child)
    card:SetHeight(CARD_H)
    card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    card:RegisterForDrag("LeftButton")
    UI.Card(card)
    card.hover = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    card.hover:SetAllPoints()
    card.hover:SetColorTexture(1, 1, 1, 0.04)
    card.hover:Hide()

    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(ICON, ICON)
    holder:SetPoint("LEFT", 9, 0)
    ns.AddSlotBackground(holder)
    card.border = ns.AddItemFrame(holder, nil, 2)
    card.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, card.icon, nil, 2)
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.count = 1
    card.countText = ns.CreateText(holder, 11, "RIGHT", "OUTLINE")
    card.countText:SetPoint("BOTTOMRIGHT", -2, 2)

    card.price = nil
    card.priceText = UI.Text(card, 12, "RIGHT")
    card.priceText:SetPoint("RIGHT", -10, 0)
    card.name = UI.Text(card, 13, "LEFT")
    card.name:SetPoint("TOPLEFT", holder, "TOPRIGHT", 10, -3)
    card.name:SetPoint("RIGHT", card.priceText, "LEFT", -8, 0)
    card.sub = UI.Text(card, 11, "LEFT", UI.MUTED)
    card.sub:SetPoint("BOTTOMLEFT", holder, "BOTTOMRIGHT", 10, 3)
    card.sub:SetPoint("RIGHT", card.priceText, "LEFT", -8, 0)

    ns.SetScript(card, "OnEnter", "OnEnter Merchant.lua:180", CardEnter)
    ns.SetScript(card, "OnLeave", "OnLeave Merchant.lua:181", CardLeave)
    ns.SetScript(card, "OnClick", "OnClick Merchant.lua:182", CardClick)
    ns.SetScript(card, "OnDragStart", "OnDragStart Merchant.lua:183", function(self)
        if view == "shop" and self.index then PickupMerchantItem(self.index) end
    end)
    ns.SetScript(card, "OnReceiveDrag", "OnReceiveDrag Merchant.lua:186", SellCursorItem)
    -- Shift-click: Blizzard's StackSplitFrame calls SplitStack
    card.SplitStack = function(self, amount)
        if amount and amount > 0 then Buy(self, amount) end
    end
    card.GetID = function(self) return self.index end -- needed by Blizzard's confirmation dialogs
    card.muiMerchantCard = true
    cards[i] = card
    return card
end

local function Fill(card, entry)
    card.index = entry.index
    card.link = entry.link
    card.price = entry.price
    card.extended = entry.extended
    card.count = entry.count or 1
    card.icon:SetTexture(entry.texture)
    -- Unusable: red icon like Blizzard
    if entry.usable == false then card.icon:SetVertexColor(1, 0.25, 0.25) else card.icon:SetVertexColor(1, 1, 1) end
    card.countText:SetText(card.count > 1 and card.count or "")
    local r, g, b = QualityColor(entry.quality)
    card.name:SetText(entry.name or "")
    card.name:SetTextColor(r, g, b)
    if entry.quality and entry.quality >= Enum.ItemQuality.Uncommon then ns.PaintItemEdges(card.border, r, g, b, 1) else ns.PaintItemEdges(card.border) end
    card.sub:SetText(entry.sub or "")
    card.priceText:SetText(entry.priceText or "")
    if entry.tooExpensive then card.priceText:SetTextColor(1, 0.3, 0.3) else card.priceText:SetTextColor(unpack(ns.UI.TEXT)) end
end

-- Build -------------------------------------------------------------------------------------------

local function ShopEntries(query)
    local entries = {}
    local money = GetMoney()
    for index = 1, GetMerchantNumItems() do
        local info = C_MerchantFrame.GetItemInfo(index)
        if info and info.name then
            local link = GetMerchantItemLink(index)
            if query == "" or info.name:lower():find(query, 1, true) then
                local stock = info.numAvailable and info.numAvailable >= 0 and info.numAvailable
                local sub = SubLine(link, info.stackCount)
                if stock then sub = sub .. (sub ~= "" and " · " or "") .. L["%d left"]:format(stock) end
                entries[#entries + 1] = {
                    index = index, link = link, name = info.name, texture = info.texture, price = info.price,
                    count = info.stackCount, usable = info.isUsable, extended = info.hasExtendedCost,
                    quality = link and C_Item.GetItemQualityByID(link), sub = sub,
                    priceText = PriceText(index, info.price, info.hasExtendedCost),
                    tooExpensive = info.price and info.price > money,
                }
            end
        end
    end
    return entries
end

local function BuybackEntries(query)
    local entries = {}
    for index = 1, GetNumBuybackItems() do
        local name, texture, price, quantity, _, isUsable = GetBuybackItemInfo(index)
        if name and (query == "" or name:lower():find(query, 1, true)) then
            local link = GetBuybackItemLink(index)
            entries[#entries + 1] = {
                index = index, link = link, name = name, texture = texture, price = price, count = quantity,
                usable = isUsable, quality = link and C_Item.GetItemQualityByID(link), sub = SubLine(link),
                priceText = price and price > 0 and GetMoneyString(price, true) or "",
                tooExpensive = price and price > GetMoney(),
            }
        end
    end
    return entries
end

local function UpdateFooter()
    local UI = ns.UI
    local cost, canRepair = GetRepairAllCost()
    local repairable = CanMerchantRepair() and canRepair and cost and cost > 0
    repairButton:SetShown(CanMerchantRepair())
    -- Without repair, "Sell junk" moves left
    junkButton:ClearAllPoints()
    if repairButton:IsShown() then
        junkButton:SetPoint("LEFT", repairButton, "RIGHT", 8, 0)
    else
        junkButton:SetPoint("BOTTOMLEFT", PAD, 14)
    end
    repairButton.extra:SetText(repairable and GetMoneyString(cost, true) or "")
    repairButton:SetEnabled(repairable and true or false)
    repairButton.label:SetTextColor(unpack(repairable and UI.TEXT or UI.MUTED))
    local junk = C_MerchantFrame.GetNumJunkItems and C_MerchantFrame.GetNumJunkItems() or 0
    junkButton.extra:SetText(junk > 0 and junk or "")
    junkButton:SetEnabled(junk > 0)
    junkButton.label:SetTextColor(unpack(junk > 0 and UI.TEXT or UI.MUTED))
    gold:SetText(GetMoneyString(GetMoney(), true))
end

local function UpdateTabs()
    for key, tab in pairs(tabs) do
        tab:SetActive(key == view)
    end
end

-- Box above the list: what this vendor sells that the crafting queue still lacks, "Buy all" by click
local function QueueItem(i)
    local UI = ns.UI
    queueBox.items = queueBox.items or {}
    if queueBox.items[i] then return queueBox.items[i] end
    local item = CreateFrame("Button", nil, queueBox)
    item:SetHeight(QUEUE_ROW)
    UI.Card(item)
    local holder = CreateFrame("Frame", nil, item)
    holder:SetSize(22, 22)
    holder:SetPoint("LEFT", 4, 0)
    ns.AddItemFrame(holder, nil, 2)
    item.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, item.icon, nil, 2)
    item.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    item.price = UI.Text(item, 12, "RIGHT", UI.MUTED)
    item.price:SetPoint("RIGHT", -8, 0)
    item.name = UI.Text(item, 12, "LEFT")
    item.name:SetPoint("LEFT", holder, "RIGHT", 8, 0)
    item.name:SetPoint("RIGHT", item.price, "LEFT", -6, 0)
    item.name:SetWordWrap(false)
    ns.SetScript(item, "OnEnter", "OnEnter Merchant.lua:308", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    ns.SetScript(item, "OnLeave", "OnLeave Merchant.lua:314", function() GameTooltip:Hide() end)
    queueBox.items[i] = item
    return item
end

-- Plugins (MeredanUI_API.AddMerchantFilter): their bars under the search box (shop page), their filters,
-- their text on the grey line of a card and the first sort on the shop entries. Returns the frame the next
-- block hangs from.
local function UpdatePluginBar()
    local plugins = ns.merchantPlugins
    if not (pluginBar and plugins and #plugins > 0) then return searchBox end
    local y = 0
    for _, entry in ipairs(plugins) do
        if entry.bar then
            if not entry.frame then
                entry.frame = CreateFrame("Frame", nil, pluginBar)
                entry.frame:SetPoint("LEFT")
                entry.frame:SetPoint("RIGHT")
                entry.height = tonumber(entry.bar(entry.frame)) or 24
                entry.frame:SetHeight(entry.height)
            end
            local show = view == "shop" and (not entry.showBar or entry.showBar() ~= false)
            entry.frame:SetShown(show)
            if show then
                entry.frame:SetPoint("TOP", pluginBar, "TOP", 0, -y)
                y = y + entry.height + 6
            end
        end
    end
    pluginBar:SetHeight(math.max(y - 6, 1))
    pluginBar:SetShown(y > 0)
    return y > 0 and pluginBar or searchBox
end

local function PluginEntries(entries)
    local plugins = ns.merchantPlugins
    if not (plugins and #plugins > 0) then return entries end
    local kept = {}
    for _, entry in ipairs(entries) do
        local keep = true
        for _, plugin in ipairs(plugins) do
            if plugin.filter and plugin.filter(entry) == false then keep = false break end
        end
        if keep then kept[#kept + 1] = entry end
    end
    for _, entry in ipairs(kept) do
        for _, plugin in ipairs(plugins) do
            local text = plugin.line and plugin.line(entry)
            if not issecretvalue(text) and type(text) == "string" and text ~= "" then
                entry.sub = (entry.sub and entry.sub ~= "") and (entry.sub .. " · " .. text) or text
            end
        end
    end
    for _, plugin in ipairs(plugins) do
        if plugin.sort then
            table.sort(kept, function(a, b) return plugin.sort(a, b) == true end)
            break
        end
    end
    return kept
end

local function UpdateQueueBox()
    local entries = view == "shop" and ns.CraftQueue and ns.CraftQueue.ForMerchant() or {}
    local top = UpdatePluginBar()
    queueBox.entries = entries
    queueBox:SetShown(#entries > 0)
    queueBox:ClearAllPoints()
    queueBox:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -14)
    queueBox:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT", 0, -14)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", #entries > 0 and queueBox or top, "BOTTOMLEFT", 0, -14)
    list:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -PAD, 64)
    if #entries == 0 then return end
    local width = (WIDTH - 2 * PAD - 2 * 10 - CARD_GAP) / 2
    local total = 0
    for i, entry in ipairs(entries) do
        local item = QueueItem(i)
        local quantity, unit = ns.MerchantQuantity(entry.index, entry.count)
        local cost = (quantity or 0) * (unit or entry.unitPrice)
        total = total + cost
        item.itemID = entry.itemID
        item.icon:SetTexture(C_Item.GetItemIconByID(entry.itemID))
        item.name:SetText(entry.count .. "× " .. (C_Item.GetItemNameByID(entry.itemID) or ""))
        item.price:SetText(GetMoneyString(math.ceil(cost), true))
        item:SetWidth(width)
        item:ClearAllPoints()
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        item:SetPoint("TOPLEFT", 10 + col * (width + CARD_GAP), -40 - row * (QUEUE_ROW + 4))
        item:Show()
    end
    for i = #entries + 1, #(queueBox.items or {}) do queueBox.items[i]:Hide() end
    queueBox.total:SetText(GetMoneyString(math.ceil(total), true))
    local rows = math.ceil(#entries / 2)
    queueBox:SetHeight(40 + rows * (QUEUE_ROW + 4) + 6)
end

local function BuyQueue()
    for _, entry in ipairs(queueBox.entries or {}) do
        local quantity = ns.MerchantQuantity(entry.index, entry.count)
        if quantity and quantity > 0 then ns.MerchantBuy(entry.index, quantity) end
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
end

local function Layout()
    if not (window and window:IsShown()) then return end
    UpdateTabs()
    UpdateQueueBox()
    local query = searchBox:GetText():lower()
    local entries = view == "shop" and PluginEntries(ShopEntries(query)) or BuybackEntries(query)
    local width = (WIDTH - 2 * PAD - CARD_GAP) / 2
    for i, entry in ipairs(entries) do
        local card = Card(i)
        Fill(card, entry)
        card:SetWidth(width)
        card:ClearAllPoints()
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        card:SetPoint("TOPLEFT", list.child, "TOPLEFT", col * (width + CARD_GAP), -row * (CARD_H + CARD_GAP))
        card:Show()
    end
    for i = #entries + 1, #cards do
        cards[i]:Hide()
        cards[i].index = nil
    end
    local rows = math.ceil(#entries / 2)
    list:SetContentHeight(rows * CARD_H + math.max(rows - 1, 0) * CARD_GAP)
    emptyText:SetShown(#entries == 0)
    emptyText:SetText(view == "buyback" and L["Nothing sold yet."] or L["Nothing found."])
    UpdateFooter()
end

local pending
local function Refresh()
    if not (window and window:IsShown()) or pending then return end
    pending = true
    ns.After("Timer Merchant.lua:450", 0.05, function()
        pending = false
        Layout()
    end)
end
ns.RefreshMerchant = Refresh -- plugins (MeredanUI_API.RefreshMerchant)

-- Footer button with icon, label and extra text (cost/count)
local function FooterButton(icon, label, onClick)
    local UI = ns.UI
    local button = CreateFrame("Button", nil, window)
    button:SetHeight(30)
    UI.Bevel(button)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(18, 18)
    button.icon:SetPoint("LEFT", 6, 0)
    button.icon:SetTexture(icon)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.label = UI.Text(button, 12, "LEFT")
    button.label:SetPoint("LEFT", button.icon, "RIGHT", 8, 0)
    button.label:SetText(label)
    button.extra = UI.Text(button, 12, "LEFT", UI.MUTED)
    button.extra:SetPoint("LEFT", button.label, "RIGHT", 8, 0)
    ns.SetScript(button, "OnEnter", "OnEnter Merchant.lua:473", function(self) self.muiBevel("hover") end)
    ns.SetScript(button, "OnLeave", "OnLeave Merchant.lua:474", function(self) self.muiBevel("normal") end)
    ns.SetScript(button, "OnClick", "OnClick Merchant.lua:475", onClick)
    function button:Fit()
        self:SetWidth(6 + 18 + 8 + self.label:GetUnboundedStringWidth() + 8 + self.extra:GetUnboundedStringWidth() + 12)
    end
    ns.Hook("Hook Merchant.lua:479", button.extra, "SetText", function() button:Fit() end)
    button:Fit()
    return button
end

local function CreateWindow()
    local UI = ns.UI
    -- Shared NPC header (NPC/NpcWindow.lua): portrait, name, title, close, draggable
    window = ns.CreateNpcWindow("MeredanUIMerchant", WIDTH, ns.NPC_HEIGHT, "merchant")
    ns.WatchBlizzardFrame(window, function() return MerchantFrame end)
    -- Dropping an item on the window sells it (like Blizzard)
    ns.SetScript(window, "OnReceiveDrag", "OnReceiveDrag Merchant.lua:490", SellCursorItem)
    ns.SetScript(window, "OnMouseUp", "OnMouseUp Merchant.lua:491", SellCursorItem)

    -- Tabs below the header
    local previous
    for _, entry in ipairs({ { "shop", MERCHANT or L["Merchant"] }, { "buyback", BUYBACK or L["Buyback"] } }) do
        local key, label = entry[1], entry[2]
        local tab = UI.Tab(window, label, function()
            if view == key then return end
            view = key
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
            list:ScrollToTop()
            Layout()
        end)
        if previous then
            tab:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", 4, 0)
        else
            tab:SetPoint("TOPLEFT", PAD, -ns.NPC_HEADER_BOTTOM - 14)
            UI.TabBaseline(window, tab, PAD)
        end
        previous = tab
        tabs[key] = tab
    end

    searchBox = UI.EditBox(window, 30)
    UI.AddClearButton(searchBox)
    searchBox:SetPoint("TOPLEFT", PAD, -ns.NPC_HEADER_BOTTOM - 50)
    searchBox:SetPoint("TOPRIGHT", -PAD, -ns.NPC_HEADER_BOTTOM - 50)
    local hint = UI.Text(searchBox, 13, "LEFT", UI.MUTED)
    hint:SetPoint("LEFT", 10, 0)
    hint:SetText(L["Search"])
    ns.HookScript(searchBox, "OnTextChanged", "OnTextChanged Merchant.lua:521", function(self)
        hint:SetShown(self:GetText() == "")
        Layout()
    end)

    pluginBar = CreateFrame("Frame", nil, window)
    pluginBar:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", 0, -10)
    pluginBar:SetPoint("TOPRIGHT", searchBox, "BOTTOMRIGHT", 0, -10)
    pluginBar:SetHeight(1)
    pluginBar:Hide()
    queueBox = CreateFrame("Frame", nil, window)
    queueBox:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", 0, -14)
    queueBox:SetPoint("TOPRIGHT", searchBox, "BOTTOMRIGHT", 0, -14)
    queueBox:SetHeight(80)
    queueBox:Hide()
    UI.Box(queueBox)
    local queueEdges = ns.AddBorder(queueBox, true)
    for _, e in ipairs(queueEdges) do e:SetVertexColor(unpack(UI.ACCENT)) end
    local queueIcon = UI.Icon(queueBox, "Hourglass", 14, UI.ACCENT)
    queueIcon:SetPoint("TOPLEFT", 12, -12)
    local queueTitle = UI.Text(queueBox, 13, "LEFT", UI.ACCENT)
    queueTitle:SetPoint("LEFT", queueIcon, "RIGHT", 8, 0)
    queueTitle:SetText(L["For your crafting queue"])
    local buyAll = UI.Button(queueBox, L["Buy all"], BuyQueue, 100)
    buyAll:SetPoint("TOPRIGHT", -10, -7)
    queueBox.total = UI.Text(queueBox, 12, "RIGHT")
    queueBox.total:SetPoint("RIGHT", buyAll, "LEFT", -10, 0)

    -- Scrolling list (scrollbar outside the cards)
    list = UI.ScrollArea(window)
    list:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", 0, -14)
    list:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -PAD, 64)
    emptyText = UI.Text(window, 13, "CENTER", UI.MUTED)
    emptyText:SetPoint("TOP", list, "TOP", 0, -40)

    -- Footer: divider, repair, junk, gold
    local line = window:CreateTexture(nil, "BORDER")
    line:SetColorTexture(1, 1, 1, 0.07)
    line:SetHeight(ns.PixelSize())
    line:SetPoint("BOTTOMLEFT", PAD, 52)
    line:SetPoint("BOTTOMRIGHT", -PAD, 52)
    repairButton = FooterButton(REPAIR_ICON, L["Repair all"], function()
        -- guild bank only with the setting on (same rule as the bags' auto repair)
        local useGuild = ns.UseGuildRepair and ns.UseGuildRepair(GetRepairAllCost()) or false
        RepairAllItems(useGuild)
        PlaySound(SOUNDKIT.ITEM_REPAIR)
    end)
    repairButton:SetPoint("BOTTOMLEFT", PAD, 14)
    junkButton = FooterButton(JUNK_ICON, L["Sell junk"], function()
        C_MerchantFrame.SellAllJunkItems()
    end)
    junkButton:SetPoint("LEFT", repairButton, "RIGHT", 8, 0)
    gold = UI.Text(window, 13, "RIGHT")
    gold:SetPoint("BOTTOMRIGHT", -PAD, 22)

    ns.HookScript(window, "OnShow", "OnShow Merchant.lua:576", function()
        view = "shop"
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        list:ScrollToTop()
        Layout()
        if ns.OpenBagWindow then ns.OpenBagWindow(window) end -- bags open along, like Blizzard
    end)
    ns.HookScript(window, "OnHide", "OnHide Merchant.lua:583", function()
        searchBox:SetText("")
        searchBox:ClearFocus()
        -- Only close a split frame we opened: its OnHide would otherwise run in our (tainted) code and
        -- write into the bag button that owns it (hasStackSplit) and replay held key bindings.
        local splitOwner = StackSplitFrame:IsShown() and StackSplitFrame.owner
        if splitOwner and splitOwner.muiMerchantCard then StackSplitFrame:Hide() end
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
        if ns.CloseBagWindow then ns.CloseBagWindow(window) end
        -- Only close if our merchant interaction is still running; after switching to the next NPC,
        -- CloseMerchant would end the NEW interaction
        if ns.StillInteracting("Merchant", MerchantFrame) then CloseMerchant() end
    end)
end

ns:On("PLAYER_LOGIN", "Merchant.lua:598", function()
    if not Enabled() or not MerchantFrame then return end
    CreateWindow()
    -- Park Blizzard's frame invisibly (IsShown must stay true or Blizzard closes the merchant)
    MerchantFrame:SetParent(hidden)

    ns:On("MERCHANT_SHOW", "Merchant.lua:604", function()
        window:SetNpc("npc")
        window:Show()
    end)
    ns:On("MERCHANT_CLOSED", "Merchant.lua:608", function() window:Hide() end)
    for _, event in ipairs({ "MERCHANT_UPDATE", "MERCHANT_FILTER_ITEM_UPDATE", "GET_ITEM_INFO_RECEIVED", "PLAYER_MONEY",
        "UPDATE_INVENTORY_DURABILITY", "BAG_UPDATE_DELAYED", "CURRENCY_DISPLAY_UPDATE" }) do
        ns:On(event, "Merchant.lua:611", Refresh)
    end
end)
