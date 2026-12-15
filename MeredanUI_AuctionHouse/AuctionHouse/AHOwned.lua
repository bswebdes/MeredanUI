-- Auction house - My Auctions tab: toggle between auctions and bids; bottom has "Repost" and
-- "Cancel auction", or for bids a bid field, Bid and Buyout.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L
local AH = ns.AH

local owned = { mode = "auctions" }
AH.owned = owned

local SORTS = { { sortOrder = Enum.AuctionHouseSortOrder.Name, reverseSort = false }, { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }

local function Columns()
    return {
        { title = L["Item"] },
        { title = L["Qty"], width = 50, align = "RIGHT" },
        { title = BID or L["Bid"], width = 130, align = "RIGHT" },
        { title = BUYOUT or L["Buyout"], width = 130, align = "RIGHT" },
        { title = L["Status"], width = 180, align = "RIGHT" },
        { title = L["Time left"], width = 90, align = "RIGHT" },
    }
end

-- Price check ("Check prices"): one search per item of the active auctions, one after the other
-- (Blizzard throttles searches), cheapest foreign offer vs. our unit price.
-- owned.status[StatusKey] = { state = "undercut" | "cheapest" | "only", price = cheapest foreign }
owned.status = {}
local check = { queue = {}, index = 0 }
local CHECK_TIMEOUT = 6 -- seconds per item before it is skipped

local function StatusKey(itemKey)
    return itemKey and ("%d:%d:%d"):format(itemKey.itemID or 0, itemKey.itemLevel or 0, itemKey.itemSuffix or 0)
end

local function IsCommodityKey(itemKey)
    local info = AH.KeyInfo(itemKey)
    return info and info.isCommodity
end

-- our price per unit (commodities report it per unit already)
local function OwnUnitPrice(a)
    if not a.buyoutAmount then return end
    if IsCommodityKey(a.itemKey) then return a.buyoutAmount end
    return a.buyoutAmount / math.max(a.quantity or 1, 1)
end

local function StatusText(a)
    if owned.mode ~= "auctions" or a.status == Enum.AuctionStatus.Sold then return "" end
    local st = owned.status[StatusKey(a.itemKey)]
    if not st then return "|cff99978f–|r" end
    if st.state == "only" then return "|cff99978f" .. L["Only offer"] .. "|r" end
    local own = OwnUnitPrice(a)
    if st.price and own and st.price < own then
        return "|cffe65050" .. L["Undercut"] .. " · " .. AH.Money(st.price) .. "|r"
    end
    return "|cff8ecbb4" .. L["Cheapest"] .. "|r"
end

local function IsUndercut(a)
    local st = owned.status[StatusKey(a.itemKey)]
    local own = OwnUnitPrice(a)
    return st and st.price and own and st.price < own and a.status ~= Enum.AuctionStatus.Sold
end

-- "24 h" like Blizzard, otherwise a rough tier
local function TimeText(seconds, band)
    if seconds and seconds > 0 then
        if seconds >= 3600 then return ("%d h"):format(math.floor(seconds / 3600)) end
        return ("%d min"):format(math.max(math.floor(seconds / 60), 1))
    end
    return AH.TimeLeftText(band)
end

local function ItemName(itemKey, link)
    local info = AH.KeyInfo(itemKey)
    if info then return info.itemName, info.iconFileID, info.quality end
    if link then
        local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(link)
        return name, icon, quality
    end
end

-- Bidder names of own auctions: the list only says "" until the name is requested
local bidderNames = {}
local function BidderName(a)
    if not a.bidder then return nil end
    if a.bidder ~= "" then return a.bidder end
    if not bidderNames[a.auctionID] and C_AuctionHouse.RequestOwnedAuctionBidderInfo then
        bidderNames[a.auctionID] = C_AuctionHouse.RequestOwnedAuctionBidderInfo(a.auctionID)
    end
    return bidderNames[a.auctionID]
end

local function Rows()
    local rows = {}
    if owned.mode == "auctions" then
        for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
            local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
            if a then rows[#rows + 1] = a end
        end
    else
        for i = 1, C_AuctionHouse.GetNumBids() do
            local b = C_AuctionHouse.GetBidInfo(i)
            if b then rows[#rows + 1] = b end
        end
    end
    return rows
end

function AH.RefreshOwned()
    if not owned.list then return end
    local UI = ns.UI
    local rows = Rows()
    local selected
    if owned.jumpNext and not owned.selected and owned.mode == "auctions" then
        owned.jumpNext = nil
        for _, a in ipairs(rows) do
            if IsUndercut(a) then owned.selected = a.auctionID break end
        end
    end
    owned.list:Fill(rows, function(row, a)
        local name, icon, quality = ItemName(a.itemKey, a.itemLink)
        row.icon:SetTexture(icon or 134400)
        local sold = owned.mode == "auctions" and a.status == Enum.AuctionStatus.Sold
        row.cells[1]:SetText((name or "…") .. (sold and ("  |cff8ecbb4" .. L["Sold"] .. "|r") or ""))
        row.cells[1]:SetTextColor(AH.QualityColor(quality))
        row.cells[2]:SetText(a.quantity or 1)
        local bid = a.bidAmount
        if owned.mode == "bids" and a.bidder and a.bidder ~= UnitGUID("player") then
            bid = bid and ("|cffe65050" .. AH.Money(bid) .. "|r") -- outbid
        else
            bid = bid and AH.Money(bid) or "|cff99978f–|r"
        end
        row.cells[3]:SetText(bid)
        local buyout = a.buyoutAmount
        if buyout and owned.mode == "auctions" and (a.quantity or 1) > 1 and a.itemKey and
            C_AuctionHouse.GetItemCommodityStatus and AH.KeyInfo(a.itemKey) and AH.KeyInfo(a.itemKey).isCommodity then
            row.cells[4]:SetText(AH.Money(buyout) .. " |cff99978f" .. L["/ unit"] .. "|r")
        else
            row.cells[4]:SetText(buyout and AH.Money(buyout) or "|cff99978f–|r")
        end
        row.cells[5]:SetText(StatusText(a))
        row.cells[6]:SetText(sold and "" or TimeText(a.timeLeftSeconds, a.timeLeft))
        local isSelected = owned.selected == a.auctionID
        row:SetSelected(isSelected)
        if isSelected then selected = a end
        row.OnHover = function(self)
            if not a.itemLink then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(a.itemLink)
            -- own auction: highest bidder or buyer (Blizzard's tooltip line; the name comes on request)
            local bidder = owned.mode == "auctions" and BidderName(a)
            if bidder then
                local format = a.status == Enum.AuctionStatus.Sold and AUCTION_HOUSE_BUYER_FORMAT or AUCTION_HOUSE_HIGH_BIDDER_FORMAT
                if format then GameTooltip_AddNormalLine(GameTooltip, format:format(bidder), true) end
            end
            GameTooltip:Show()
        end
        row.auctionID = a.auctionID
        ns.SetScript(row, "OnClick", "OnClick AHOwned.lua:160", function()
            owned.selected = a.auctionID
            owned.bidTouched = false
            AH.RefreshOwned()
        end)
    end)
    owned.selectedInfo = selected
    owned.empty:SetText(owned.mode == "auctions" and L["You have no auctions."] or L["You have no bids."])
    owned.empty:SetShown(#rows == 0)
    -- toggle with counts
    owned.tabAuctions.Text:SetText(L["Auctions (%d)"]:format(C_AuctionHouse.GetNumOwnedAuctions()))
    owned.tabBids.Text:SetText(L["Bids (%d)"]:format(C_AuctionHouse.GetNumBids()))
    for _, t in ipairs({ owned.tabAuctions, owned.tabBids }) do
        local on = t.mode == owned.mode
        for _, edge in ipairs(t.active) do edge:SetShown(on) end
        t.Text:SetTextColor(unpack(on and UI.ACCENT or UI.TEXT))
    end
    AH.window.npcTitle:SetText(L["Auction house"] .. "  ·  " .. L["%d auctions · %d bids"]:format(C_AuctionHouse.GetNumOwnedAuctions(), C_AuctionHouse.GetNumBids()))
    -- bottom buttons
    local isAuctions = owned.mode == "auctions"
    owned.auctionButtons:SetShown(isAuctions)
    owned.bidButtons:SetShown(not isAuctions)
    if isAuctions then
        local canCancel = selected and selected.status ~= Enum.AuctionStatus.Sold and C_AuctionHouse.CanCancelAuction(selected.auctionID)
        owned.cancel:SetEnabled(canCancel and true or false)
        owned.cancel:SetAlpha(canCancel and 1 or 0.45)
        local canRelist = selected and AH.FindInBags(selected.itemKey and selected.itemKey.itemID) ~= nil
        owned.relist:SetEnabled(canRelist and true or false)
        owned.relist:SetAlpha(canRelist and 1 or 0.45)
    else
        local minBid = selected and selected.minBid
        if selected and not owned.bidTouched then owned.bid:SetValue(minBid or 0) end
        local canBid = selected and minBid ~= nil
        owned.bidButton:SetEnabled(canBid and true or false)
        owned.bidButton:SetAlpha(canBid and 1 or 0.45)
        local canBuy = selected and selected.buyoutAmount ~= nil
        owned.buyButton:SetEnabled(canBuy and true or false)
        owned.buyButton:SetAlpha(canBuy and 1 or 0.45)
        owned.buyButton.Text:SetText((BUYOUT or L["Buyout"]) .. (canBuy and ("  ·  " .. AH.Money(selected.buyoutAmount)) or ""))
    end
end

-- first bag slot with this item (for "Repost")
function AH.FindInBags(itemID)
    if not itemID then return end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked then
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                if C_AuctionHouse.IsSellItemValid(loc, false) then return loc end
            end
        end
    end
end

local function Query()
    if owned.mode == "auctions" then
        C_AuctionHouse.QueryOwnedAuctions(SORTS)
    else
        C_AuctionHouse.QueryBids(SORTS, g_activeBidAuctionIDs or {})
    end
end

local function FooterText()
    local text = L["Cancelling loses the deposit."]
    if owned.mode ~= "auctions" or not check.doneAt then return text end
    local total, undercut = 0, 0
    for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
        local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
        if a and a.status ~= Enum.AuctionStatus.Sold and owned.status[StatusKey(a.itemKey)] then
            total = total + 1
            if IsUndercut(a) then undercut = undercut + 1 end
        end
    end
    local minutes = math.floor((time() - check.doneAt) / 60)
    local when = minutes < 1 and L["checked just now"] or L["checked %d min ago"]:format(minutes)
    local count = L["%d of %d undercut"]:format(undercut, total)
    if undercut > 0 then count = "|cffe65050" .. count .. "|r" end
    return count .. "  ·  " .. when .. "  ·  " .. text
end
owned.FooterText = FooterText

function AH.ShowOwned()
    Query()
    AH.RefreshOwned()
    if not check.running then AH.SetFooter(FooterText()) end
end

-- Progress bar in the footer (like the full scan's), made on first use: the footer exists by then
local function ShowCheckProgress(done, total)
    local UI = ns.UI
    if not check.bar then
        local bar = CreateFrame("StatusBar", nil, AH.views.owned)
        bar:SetHeight(18)
        bar:SetPoint("LEFT", AH.footerText, "LEFT", 0, 0)
        bar:SetWidth(420)
        bar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
        bar:SetStatusBarColor(unpack(UI.ACCENT))
        bar:SetMinMaxValues(0, 1)
        UI.Groove(bar)
        bar.text = UI.Text(bar, 11, "CENTER")
        bar.text:SetPoint("CENTER")
        ns.SetScript(bar, "OnShow", "OnShow AHOwned.lua:263", function() if AH.footerText then AH.footerText:Hide() end end)
        ns.SetScript(bar, "OnHide", "OnHide AHOwned.lua:264", function() if AH.footerText then AH.footerText:Show() end end)
        bar:Hide()
        check.bar = bar
    end
    if not done then
        check.bar:Hide()
        return
    end
    check.bar:SetValue(total > 0 and done / total or 0)
    check.bar.text:SetText(L["Checking … %d / %d"]:format(done, total))
    check.bar:Show()
end

local function UpdateCheckButton()
    local button = owned.checkButton
    if not button then return end
    local ready = not check.running and owned.mode == "auctions" and C_AuctionHouse.GetNumOwnedAuctions() > 0
    button:SetEnabled(ready)
    button.Text:SetAlpha(ready and 1 or 0.45)
    button.Text:SetText(check.running and L["Checking …"] or L["Check prices"])
end

local function FinishCheck()
    check.running = false
    check.current = nil
    check.doneAt = time()
    ShowCheckProgress(nil)
    UpdateCheckButton()
    AH.RefreshOwned()
    AH.SetFooter(FooterText())
end

local SendNext

-- results for the item in flight: cheapest offer from someone else (lists are sorted by price)
local function ReadResults()
    local cur = check.current
    if not cur then return end
    local cheapest
    if cur.commodity then
        local itemID = cur.itemKey.itemID
        for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
            local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
            if r and (r.quantity or 0) > (r.numOwnerItems or 0) then
                cheapest = r.unitPrice
                break
            end
        end
    else
        for i = 1, C_AuctionHouse.GetNumItemSearchResults(cur.itemKey) do
            local r = C_AuctionHouse.GetItemSearchResultInfo(cur.itemKey, i)
            if r and r.buyoutAmount and not AH.IsOwn(r.owners) then
                local unit = r.buyoutAmount / math.max(r.quantity or 1, 1)
                if not cheapest or unit < cheapest then cheapest = unit end
            end
        end
    end
    owned.status[cur.key] = { state = cheapest and "priced" or "only", price = cheapest }
    if AH.RecordPrice and cheapest then AH.RecordPrice(cur.itemKey.itemID, cheapest) end
    check.current = nil
    SendNext()
end

SendNext = function()
    if not check.running then return end
    if not (AH.window and AH.window:IsShown()) then return FinishCheck() end
    check.index = check.index + 1
    local entry = check.queue[check.index]
    ShowCheckProgress(check.index - 1, #check.queue)
    if not entry then return FinishCheck() end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        check.index = check.index - 1
        check.waiting = true -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY continues
        return
    end
    check.waiting = false
    check.current = entry
    local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    if not entry.commodity then
        sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
    end
    C_AuctionHouse.SendSearchQuery(entry.itemKey, sorts, false)
    local token = entry
    ns.After("Timer AHOwned.lua:347", CHECK_TIMEOUT, function()
        if check.current == token then -- no answer: skip this item
            check.current = nil
            SendNext()
        end
    end)
end

local function StartCheck()
    if check.running then return end
    wipe(check.queue)
    local seen = {}
    for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
        local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
        local key = a and StatusKey(a.itemKey)
        if key and a.buyoutAmount and a.status ~= Enum.AuctionStatus.Sold and not seen[key] then
            seen[key] = true
            check.queue[#check.queue + 1] = { itemKey = a.itemKey, key = key, commodity = IsCommodityKey(a.itemKey) }
        end
    end
    if #check.queue == 0 then return end
    check.index = 0
    check.running = true
    UpdateCheckButton()
    SendNext()
end

local function SetMode(mode)
    owned.mode = mode
    owned.selected = nil
    UpdateCheckButton()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    Query()
    AH.RefreshOwned()
end

function AH.CreateOwnedView(view)
    local UI = ns.UI
    local function Toggle(mode, x)
        local t = UI.Button(view, "", function() SetMode(mode) end, 140)
        t:SetHeight(28)
        t:SetPoint("TOPLEFT", x, 0)
        t.mode = mode
        t.active = {} -- bevel button: accent text only
        return t
    end
    owned.tabAuctions = Toggle("auctions", 0)
    owned.tabBids = Toggle("bids", 146)
    local refresh = AH.RefreshButton(view, Query)
    refresh:SetPoint("TOPRIGHT", -16, 0)
    owned.checkButton = UI.Button(view, L["Check prices"], StartCheck, 150)
    owned.checkButton:SetHeight(28)
    owned.checkButton:SetPoint("RIGHT", refresh, "LEFT", -10, 0)
    owned.checkButton:SetMotionScriptsWhileDisabled(true)
    ns.HookScript(owned.checkButton, "OnEnter", "OnEnter AHOwned.lua:401", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Check prices"], 1, 1, 1)
        GameTooltip:AddLine(L["Compares each of your auctions with the cheapest offer from other players."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.HookScript(owned.checkButton, "OnLeave", "OnLeave AHOwned.lua:407", function() GameTooltip:Hide() end)

    owned.list = AH.List(view, Columns(), true)
    owned.list.header:SetPoint("TOPLEFT", 0, -38)
    owned.list.header:SetPoint("TOPRIGHT", -16, -38)
    owned.list.area:SetPoint("BOTTOMRIGHT", -16, 44)
    owned.empty = UI.Text(view, 13, "CENTER", UI.MUTED)
    owned.empty:SetPoint("TOP", owned.list.header, "BOTTOM", 0, -60)

    -- auctions: Repost, Cancel
    owned.auctionButtons = CreateFrame("Frame", nil, view)
    owned.auctionButtons:SetPoint("BOTTOMLEFT")
    owned.auctionButtons:SetPoint("BOTTOMRIGHT", -16, 0)
    owned.auctionButtons:SetHeight(30)
    owned.cancel = UI.Button(owned.auctionButtons, L["Cancel auction"], function()
        local a = owned.selectedInfo
        if a then
            if AH.MarkPendingCancel then AH.MarkPendingCancel(a.auctionID, (ItemName(a.itemKey, a.itemLink)), a.quantity) end
            owned.cancelWasUndercut = IsUndercut(a)
            StaticPopup_Show("CANCEL_AUCTION", nil, nil, { auctionID = a.auctionID })
        end
    end, 170)
    owned.cancel:SetHeight(30)
    owned.cancel:SetPoint("RIGHT")
    owned.cancel:SetMotionScriptsWhileDisabled(true)
    owned.relist = UI.Button(owned.auctionButtons, L["List again"], function()
        local a = owned.selectedInfo
        local loc = a and AH.FindInBags(a.itemKey and a.itemKey.itemID)
        if loc then
            AH.SelectTab("sell")
            AH.SetSellItem(loc)
        end
    end, 150)
    owned.relist:SetHeight(30)
    owned.relist:SetPoint("RIGHT", owned.cancel, "LEFT", -6, 0)
    owned.relist:SetMotionScriptsWhileDisabled(true)
    ns.HookScript(owned.relist, "OnEnter", "OnEnter AHOwned.lua:443", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["List again"], 1, 1, 1)
        GameTooltip:AddLine(L["Opens Sell with this item, if you still have it in your bags."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.HookScript(owned.relist, "OnLeave", "OnLeave AHOwned.lua:449", function() GameTooltip:Hide() end)

    -- bids: bid field, Bid, Buyout
    owned.bidButtons = CreateFrame("Frame", nil, view)
    owned.bidButtons:SetPoint("BOTTOMLEFT")
    owned.bidButtons:SetPoint("BOTTOMRIGHT", -16, 0)
    owned.bidButtons:SetHeight(30)
    local bidLabel = UI.Text(owned.bidButtons, 12, "LEFT", UI.MUTED)
    bidLabel:SetPoint("LEFT", 0, 0)
    bidLabel:SetText(L["Your bid"])
    owned.bid = AH.MoneyInput(owned.bidButtons, function() owned.bidTouched = true end)
    owned.bid:SetPoint("LEFT", bidLabel, "RIGHT", 10, 0)
    owned.bidButton = UI.Button(owned.bidButtons, BID or L["Bid"], function()
        local b = owned.selectedInfo
        if not b then return end
        local amount = owned.bid:GetValue()
        if b.buyoutAmount and amount >= b.buyoutAmount then
            StaticPopup_Show("BUYOUT_AUCTION", nil, nil, { auctionID = b.auctionID, buyout = b.buyoutAmount })
        elseif b.minBid and amount < b.minBid then
            UIErrorsFrame:AddExternalErrorMessage(AUCTION_HOUSE_BID_AMOUNT_IS_TOO_LOW or L["Bid is too low."])
        else
            StaticPopup_Show("BID_AUCTION", nil, nil, { auctionID = b.auctionID, bid = amount })
        end
    end, 90)
    owned.bidButton:SetHeight(30)
    owned.bidButton:SetPoint("LEFT", owned.bid, "RIGHT", 6, 0)
    owned.bidButton:SetMotionScriptsWhileDisabled(true)
    owned.buyButton = UI.Button(owned.bidButtons, BUYOUT or L["Buyout"], function()
        local b = owned.selectedInfo
        if b and b.buyoutAmount then
            StaticPopup_Show("BUYOUT_AUCTION", nil, nil, { auctionID = b.auctionID, buyout = b.buyoutAmount })
            if AH.MarkPendingBuyout then AH.MarkPendingBuyout(b, b.itemKey) end
        end
    end, 200)
    owned.buyButton:SetHeight(30)
    owned.buyButton:SetPoint("RIGHT")
    owned.buyButton:SetMotionScriptsWhileDisabled(true)
end

local function Visible()
    return AH.window and AH.window:IsShown() and AH.current == "owned"
end
ns:On("OWNED_AUCTIONS_UPDATED", "AHOwned.lua:491", function()
    if Visible() then
        AH.RefreshOwned()
        UpdateCheckButton()
        if not check.running then AH.SetFooter(FooterText()) end
    end
end)
-- price check: answers for the item in flight (also while another tab is open)
ns:On("COMMODITY_SEARCH_RESULTS_UPDATED", "AHOwned.lua:499", function(_, itemID)
    local cur = check.current
    if cur and cur.itemKey.itemID == itemID then
        cur.commodity = true -- item info may have been missing when the queue was built
        ReadResults()
    end
end)
ns:On("ITEM_SEARCH_RESULTS_UPDATED", "AHOwned.lua:506", function(_, itemKey)
    local cur = check.current
    if cur and itemKey and itemKey.itemID == cur.itemKey.itemID then
        cur.commodity = false
        ReadResults()
    end
end)
ns:On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AHOwned.lua:513", function()
    if check.running and check.waiting then SendNext() end
end)
ns:On("AUCTION_HOUSE_CLOSED", "AHOwned.lua:516", function()
    if check.running then check.running = false check.current = nil end
    owned.status = {}
    check.doneAt = nil
end)
ns:On("OWNED_AUCTION_BIDDER_INFO_RECEIVED", "AHOwned.lua:bidder", function(_, auctionID, name)
    bidderNames[auctionID] = name
    local owner = GameTooltip:GetOwner()
    if owner and owner.auctionID == auctionID and owner.OnHover and owner:IsMouseOver() then owner:OnHover() end
end)
ns:On("BIDS_UPDATED", "AHOwned.lua:526", function() if Visible() then AH.RefreshOwned() end end)
ns:On("BID_ADDED", "AHOwned.lua:527", function() if Visible() then Query() end end)
ns:On("AUCTION_CANCELED", "AHOwned.lua:528", function()
    if Visible() then
        owned.selected = nil
        owned.jumpNext = owned.cancelWasUndercut
        owned.cancelWasUndercut = nil
        Query()
    end
end)
ns:On("ITEM_KEY_ITEM_INFO_RECEIVED", "AHOwned.lua:536", function()
    AH.Coalesce("ownedInfo", function() if Visible() then AH.RefreshOwned() end end)
end)
