-- Auction house (WoW Forever) replacing Blizzard's AuctionHouseFrame. One window in the NPC
-- window family, tabs on the right: Buy, Sell, My Auctions, History. This file: window,
-- open/close, shared building blocks and Buy (search, single items, commodities). The other
-- tabs live in their own files.
--
-- Blizzard's frame is parked invisibly at load (before it is ever shown, so its OnShow/OnHide
-- never run - OnHide would close the AH). Buy, bid and cancel go through Blizzard's own
-- confirmation dialogs (BUYOUT_AUCTION, BID_AUCTION, CANCEL_AUCTION).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("AuctionHouse") -- module MeredanUI_AuctionHouse
local L = ns.L

local AH = {}
ns.AH = AH

local WIDTH = 960
local PAD = ns.NPC_PAD
local TOP = ns.NPC_HEADER_BOTTOM + 14
local BOTTOM = 54
local TAB_SIZE, TAB_STEP = 40, 46
local ROW_H = 30
local CAT_W = 180

local hidden = CreateFrame("Frame")
hidden:Hide()

local window, footerText, goldText
local tabs, views = {}, {}
AH.current = "buy"

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.auctionWindow ~= false and C_AuctionHouse ~= nil
        and not ns.OtherAddon(ns.AUCTION_ADDONS) -- another auction addon: ours stays off
end
AH.Enabled = Enabled

-- Symbols in text: the mUI font lacks the triangle/check/star glyphs, so small textures instead
function AH.IconMarkup(name, size, color)
    local c = color or ns.UI.TEXT
    return ("|T%s:%d:%d:0:0:16:16:0:16:0:16:%d:%d:%d|t"):format(ns.IconPath(name), size, size,
        c[1] * 255, c[2] * 255, c[3] * 255)
end
local function Tick() return AH.IconMarkup("Check", 12, ns.UI.ACCENT) end

-- Building blocks --------------------------------------------------------------------------------

function AH.Money(copper)
    if not copper or copper <= 0 then return "–" end
    return GetMoneyString(copper, true)
end

function AH.QualityColor(quality)
    local r, g, b = C_Item.GetItemQualityColor(quality or 1)
    return r or 1, g or 1, b or 1
end

-- Money input: gold, silver, copper (copper only if the AH supports copper)
function AH.MoneyInput(parent, onChange)
    local UI = ns.UI
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(200, 30)
    local boxes = {}
    local specs = { { "g", { 0.9, 0.76, 0.35 }, 70, 7 }, { "s", { 0.78, 0.8, 0.84 }, 46, 2 }, { "k", { 0.82, 0.54, 0.33 }, 46, 2 } }
    local x = 0
    for i, spec in ipairs(specs) do
        local box = UI.EditBox(frame, 30)
        box:SetWidth(spec[3])
        box:SetPoint("LEFT", x, 0)
        box:SetNumeric(true)
        box:SetMaxLetters(spec[4])
        box:SetTextInsets(8, 18, 0, 0)
        local unit = UI.Text(box, 12, "RIGHT", spec[2])
        unit:SetPoint("RIGHT", -6, 0)
        unit:SetText(spec[1])
        ns.SetScript(box, "OnTextChanged", "OnTextChanged AuctionHouse.lua:76", function(_, user) if user and onChange then onChange(frame:GetValue()) end end)
        ns.SetScript(box, "OnEnterPressed", "OnEnterPressed AuctionHouse.lua:77", function(self) self:ClearFocus() end)
        ns.SetScript(box, "OnTabPressed", "OnTabPressed AuctionHouse.lua:78", function() local nextBox = boxes[i % 3 + 1] if nextBox:IsShown() then nextBox:SetFocus() end end)
        boxes[i] = box
        x = x + spec[3] + 4
    end
    frame.boxes = boxes
    function frame:GetValue()
        local g = tonumber(boxes[1]:GetText()) or 0
        local s = tonumber(boxes[2]:GetText()) or 0
        local k = boxes[3]:IsShown() and (tonumber(boxes[3]:GetText()) or 0) or 0
        return g * 10000 + s * 100 + k
    end
    function frame:SetValue(copper)
        copper = math.max(math.floor(copper or 0), 0)
        boxes[1]:SetText(tostring(math.floor(copper / 10000)))
        boxes[2]:SetText(tostring(math.floor(copper / 100) % 100))
        boxes[3]:SetText(tostring(copper % 100))
    end
    function frame:SetCopperShown(on)
        boxes[3]:SetShown(on)
        self:SetWidth(on and 170 or 120)
    end
    frame:SetCopperShown(true)
    return frame
end

-- Tab moves on to the next visible field, Shift-Tab back (WoW has no automatic tab order; Blizzard
-- wires each form). Money inputs count as their gold, silver and copper boxes.
function AH.TabChain(...)
    local list = {}
    for _, field in ipairs({ ... }) do
        if field.boxes then
            for _, box in ipairs(field.boxes) do list[#list + 1] = box end
        else
            list[#list + 1] = field
        end
    end
    for i, box in ipairs(list) do
        ns.SetScript(box, "OnTabPressed", "OnTabPressed AuctionHouse.lua:chain", function()
            local step, j = IsShiftKeyDown() and -1 or 1, i
            for _ = 1, #list - 1 do
                j = (j - 1 + step) % #list + 1
                if list[j]:IsVisible() then list[j]:SetFocus() return end
            end
        end)
    end
end

-- Which auction house the data belongs to. Forever has no classic realms: one AH per ruleset
-- (the technical realm name, e.g. "CAMWOW EU5 Realm 10 RP") and faction.
function AH.Scope()
    return (GetNormalizedRealmName() or GetRealmName() or "") .. "|" .. (UnitFactionGroup("player") or "")
end

-- Per-scope table under ns.root[key] (last prices, scanned prices)
function AH.ScopeTable(key)
    ns.root[key] = ns.root[key] or {}
    local scope = AH.Scope()
    ns.root[key][scope] = ns.root[key][scope] or {}
    return ns.root[key][scope]
end

-- Copper allowed? Otherwise round to silver (like Blizzard's SanitizeAuctionHousePrice)
function AH.Sanitize(copper)
    if C_AuctionHouse.SupportsCopperValues and C_AuctionHouse.SupportsCopperValues() then return copper end
    return math.ceil((copper or 0) / 100) * 100
end

function AH.Step()
    return (C_AuctionHouse.SupportsCopperValues and C_AuctionHouse.SupportsCopperValues()) and 1 or 100
end

-- Name, icon and quality of an ItemKey (may only be available after ITEM_KEY_ITEM_INFO_RECEIVED)
function AH.KeyInfo(itemKey)
    return itemKey and C_AuctionHouse.GetItemKeyInfo(itemKey)
end

-- A real item link for a browse row (#200). Items with random stats ("of the Monkey") are one
-- group per suffix; GameTooltip:SetItemKey shows only the base item there (no Agility etc.), and
-- the upgrade rating then scores the missing stats. Sources, best first: links seen in the full
-- scan or in an item's auction list (keyed by itemID + displayed name), then a link built from
-- the key's suffix, kept only when the game names it like the group.
local function LinkName(link) return link and link:match("|h%[(.-)%]|h") end

local function SuffixOf(link)
    -- item:id:enchant:gem1:gem2:gem3:gem4:suffix
    local suffix = link and link:match("item:%-?%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")
    return suffix and tonumber(suffix) or 0
end

local function SeenLinks() return AH.ScopeTable("ahLinks") end

-- Bonus IDs in a link (item:id:enchant:gem1-4:suffix:unique:level:spec:modifiers:context:numBonus).
-- Forever keeps the random stats there ("of the Whale" = item:9747::::::::31:1491:::1:12719),
-- not in the suffix field.
local function BonusCount(link)
    local fields = { strsplit(":", link:match("item:[^|]+") or "") }
    return tonumber(fields[14]) or 0
end

-- Remember links of random-stat gear only: plain items get their link from the item ID
function AH.RememberLink(link)
    if type(link) ~= "string" or (SuffixOf(link) == 0 and BonusCount(link) == 0) then return end
    local itemID = C_Item.GetItemInfoInstant(link)
    local name = LinkName(link)
    if not (itemID and name) then return end
    local seen = SeenLinks()
    seen[itemID] = seen[itemID] or {}
    seen[itemID][name] = link
end

-- link, randomStats; nil while the item data is still loading
function AH.ResultLink(itemKey, info)
    if not (itemKey and itemKey.itemID) then return end
    info = info or AH.KeyInfo(itemKey)
    local baseName, baseLink = C_Item.GetItemInfo(itemKey.itemID)
    if not (info and info.itemName and baseName) then return nil, (itemKey.itemSuffix or 0) ~= 0 end
    if info.itemName == baseName and (itemKey.itemSuffix or 0) == 0 then return baseLink, false end
    -- Blizzard's own result tooltip: a real link of one auction of this key (random stats included)
    local sample = C_AuctionHouse.GetItemKeySampleLink and C_AuctionHouse.GetItemKeySampleLink(itemKey)
    if sample then return sample, true end
    local seen = SeenLinks()[itemKey.itemID]
    if seen and seen[info.itemName] then return seen[info.itemName], true end
    if (itemKey.itemSuffix or 0) ~= 0 then
        local built = ("item:%d:0:0:0:0:0:%d"):format(itemKey.itemID, itemKey.itemSuffix)
        local name, link = C_Item.GetItemInfo(built)
        if name == info.itemName and link then return link, true end
    end
    return nil, true
end

function AH.TimeLeftText(band)
    local E = Enum.AuctionHouseTimeLeftBand
    if band == E.Short then return "|cffe65050" .. (TIME_LEFT_SHORT or "Kurz") .. "|r" end
    if band == E.Medium then return TIME_LEFT_MEDIUM or "Mittel" end
    if band == E.Long then return TIME_LEFT_LONG or "Lang" end
    if band == E.VeryLong then return TIME_LEFT_VERY_LONG or "Sehr lang" end
    return ""
end

function AH.IsOwn(owners)
    for _, owner in ipairs(owners or {}) do
        if owner == "player" then return true end
    end
    return false
end

-- Lay out columns: fixed columns left of the flexible one from the left, right of it from the
-- right; the one column without width takes the rest (may sit in the middle).
local function PlaceColumns(frame, columns, place)
    local flex
    for i, column in ipairs(columns) do if not column.width then flex = i break end end
    flex = flex or #columns + 1
    local x = 10
    for i = 1, math.min(flex - 1, #columns) do
        place(i, "LEFT", x, columns[i].width)
        x = x + columns[i].width
    end
    local right = 10
    for i = #columns, flex + 1, -1 do
        place(i, "RIGHT", -right, columns[i].width)
        right = right + columns[i].width
    end
    if columns[flex] then place(flex, "FLEX", x, nil, right) end
end
AH.PlaceColumns = PlaceColumns

-- Table header with columns { title, width (nil = rest), align, sort }. Columns with a sort key
-- are clickable: header.onSort(key) runs, header:ShowSort(key, reverse) draws the arrow (#202).
function AH.Header(parent, columns)
    local UI = ns.UI
    local header = CreateFrame("Frame", nil, parent)
    header:SetHeight(26)
    UI.Card(header)
    header.arrows = {}
    PlaceColumns(header, columns, function(i, side, x, width, right)
        local column = columns[i]
        local text = UI.Text(header, 12, column.align or "LEFT", UI.MUTED)
        if side == "FLEX" then
            text:SetPoint("LEFT", x, 0)
            text:SetPoint("RIGHT", -right - 8, 0)
        elseif side == "LEFT" then
            text:SetPoint("LEFT", x, 0)
            text:SetWidth(width - 8)
        else
            text:SetPoint("RIGHT", x, 0)
            text:SetWidth(width - 8)
        end
        text:SetText(column.title)
        if not column.sort then return end
        local button = CreateFrame("Button", nil, header)
        button:SetPoint("TOPLEFT", text, "TOPLEFT", -4, 4)
        button:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", 4, -4)
        local arrow = UI.Icon(button, "ChevronDown", 10, UI.ACCENT)
        -- next to the title, on the side the title is aligned to
        local w = text:GetUnboundedStringWidth() or 0
        if column.align == "RIGHT" then
            arrow:SetPoint("RIGHT", text, "RIGHT", -w - 4, 0)
        else
            arrow:SetPoint("LEFT", text, "LEFT", w + 4, 0)
        end
        arrow:Hide()
        header.arrows[column.sort] = arrow
        ns.SetScript(button, "OnEnter", "OnEnter AuctionHouse.lua:Header", function() text:SetTextColor(unpack(UI.TEXT)) end)
        ns.SetScript(button, "OnLeave", "OnLeave AuctionHouse.lua:Header", function() text:SetTextColor(unpack(UI.MUTED)) end)
        ns.SetScript(button, "OnClick", "OnClick AuctionHouse.lua:Header", function()
            if header.onSort then header.onSort(column.sort) end
        end)
    end)
    function header:ShowSort(key, reverse)
        for k, arrow in pairs(self.arrows) do
            arrow:SetShown(k == key)
            arrow:SetRotation(reverse and 0 or math.pi) -- up = normal order, down = reversed
        end
    end
    return header
end

-- Row with cells matching AH.Header; row.cells[i] (text), optional icon in cell 1
function AH.Row(parent, columns, withIcon)
    local UI = ns.UI
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0, 0, 0, 0)
    row.strip = row:CreateTexture(nil, "ARTWORK")
    row.strip:SetPoint("TOPLEFT")
    row.strip:SetPoint("BOTTOMLEFT")
    row.strip:SetWidth(2)
    row.strip:SetColorTexture(unpack(UI.ACCENT))
    row.strip:Hide()
    row.cells = {}
    PlaceColumns(row, columns, function(i, side, x, width, right)
        local column = columns[i]
        local offset = 0
        if i == 1 and withIcon then
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(22, 22)
            row.icon:SetPoint("LEFT", x, 0)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            offset = 28
        end
        local text = UI.Text(row, 13, column.align or "LEFT")
        text:SetWordWrap(false)
        if side == "FLEX" then
            text:SetPoint("LEFT", x + offset, 0)
            text:SetPoint("RIGHT", -right - 8, 0)
        elseif side == "LEFT" then
            text:SetPoint("LEFT", x + offset, 0)
            text:SetWidth(width - 8 - offset)
        else
            text:SetPoint("RIGHT", x, 0)
            text:SetWidth(width - 8)
        end
        row.cells[i] = text
    end)
    ns.SetScript(row, "OnEnter", "OnEnter AuctionHouse.lua:335", function(self)
        if not self.selected then self.bg:SetColorTexture(1, 1, 1, 0.04) end
        if self.OnHover then self:OnHover() end
    end)
    ns.SetScript(row, "OnLeave", "OnLeave AuctionHouse.lua:339", function(self)
        if not self.selected then self.bg:SetColorTexture(0, 0, 0, 0) end
        if ns.noUpgradeTooltipOwner == self then ns.noUpgradeTooltipOwner = nil end
        GameTooltip:Hide()
    end)
    function row:SetSelected(on)
        self.selected = on
        self.strip:SetShown(on)
        self.bg:SetColorTexture(unpack(on and { 0.122, 0.141, 0.133, 1 } or { 0, 0, 0, 0 }))
    end
    return row
end

-- List of rows in a ScrollArea; fill(row, data, i) fills a row.
-- virtual = only the visible rows exist and are filled (re-filled on scroll): for lists that can
-- hold hundreds of entries (browse results). Callers whose fill collects state across all rows
-- (selection, "first cheapest") use the plain mode.
local LOAD_MORE_ROWS = 30 -- like Blizzard: ask for the next part this many rows before the end

function AH.List(parent, columns, withIcon, virtual)
    local UI = ns.UI
    local list = { rows = {} }
    list.header = AH.Header(parent, columns)
    list.area = UI.ScrollArea(parent)
    list.area:SetPoint("TOPLEFT", list.header, "BOTTOMLEFT", 0, -2)
    -- list.onNearEnd: called when the view gets close to the last row (server results come in parts)
    function list:CheckNearEnd()
        local count = self.count or 0
        if not self.onNearEnd or count == 0 then return end
        local last = math.floor((self.area:GetVerticalScroll() + self.area:GetHeight()) / ROW_H)
        if count - last < LOAD_MORE_ROWS then self.onNearEnd() end
    end
    ns.HookScript(list.area, "OnVerticalScroll", "OnVerticalScroll AuctionHouse.lua:near-end", function() list:CheckNearEnd() end)
    if virtual then
        function list:Render()
            local items, fill = self.items or {}, self.fill
            local width = self.area:GetWidth()
            local first = math.floor(self.area:GetVerticalScroll() / ROW_H) + 1
            local slots = math.ceil(self.area:GetHeight() / ROW_H) + 1
            for slot = 1, slots do
                local i = first + slot - 1
                local row = self.rows[slot]
                if not row then
                    row = AH.Row(self.area.child, columns, withIcon)
                    self.rows[slot] = row
                end
                local item = items[i]
                if item and fill then
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
                    row:SetWidth(width)
                    row.data = item
                    fill(row, item, i)
                    row:Show()
                else
                    row:Hide()
                end
            end
            for slot = slots + 1, #self.rows do self.rows[slot]:Hide() end
        end
        function list:Fill(items, fill)
            self.items, self.fill = items, fill
            self.area.child:SetWidth(self.area:GetWidth())
            self.area:SetContentHeight(#items * ROW_H)
            self:Render()
            self.count = #items
            self:CheckNearEnd()
        end
        ns.HookScript(list.area, "OnVerticalScroll", "OnVerticalScroll AuctionHouse.lua:407", function() list:Render() end)
        ns.HookScript(list.area, "OnSizeChanged", "OnSizeChanged AuctionHouse.lua:408", function() list:Render() end)
        return list
    end
    function list:Fill(items, fill)
        local width = self.area:GetWidth()
        for i, item in ipairs(items) do
            local row = self.rows[i]
            if not row then
                row = AH.Row(self.area.child, columns, withIcon)
                self.rows[i] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
            row:SetWidth(width)
            row.data = item
            fill(row, item, i)
            row:Show()
        end
        for i = #items + 1, #self.rows do self.rows[i]:Hide() end
        self.area.child:SetWidth(width)
        self.area:SetContentHeight(#items * ROW_H)
        self.count = #items
        self:CheckNearEnd()
    end
    return list
end

function AH.Panel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    ns.UI.Inset(panel)
    return panel
end

-- "Refresh" icon button
function AH.RefreshButton(parent, onClick)
    local UI = ns.UI
    local button = UI.IconButton(parent, "Reset", onClick, 28)
    ns.HookScript(button, "OnEnter", "OnEnter AuctionHouse.lua:445", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(REFRESH or L["Refresh"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(button, "OnLeave", "OnLeave AuctionHouse.lua:450", function() GameTooltip:Hide() end)
    return button
end

-- Run fn once after a burst of calls (item info arrives as one event per item: hundreds after a
-- category search; refreshing the whole list on each one froze the game)
local pending = {}
function AH.Coalesce(key, fn)
    if pending[key] then return end
    pending[key] = true
    ns.After("Timer AuctionHouse.lua:460", 0.15, function()
        pending[key] = nil
        fn()
    end)
end

function AH.SetFooter(text) if footerText then footerText:SetText(text or "") end end

-- Buy: categories ------------------------------------------------------------------------------------

local buy = { catRows = {}, results = {}, mode = "browse" }
AH.buy = buy

local function CategoryPath()
    local a, b, c = buy.cat1, buy.cat2, buy.cat3
    local categories = AuctionCategories or {}
    local node = a and categories[a]
    if node and b then node = node.subCategories and node.subCategories[b] end
    if node and c then node = node.subCategories and node.subCategories[c] end
    return node
end

-- Shopping lists: account-wide in ns.root.ahLists = { { name, items = { itemKey, ... } }, ... }.
-- A list is searched like the favorites (C_AuctionHouse.SearchForItemKeys); items without offers
-- are added to the results as "not listed", so nothing in a list disappears.
local function Lists()
    ns.root.ahLists = ns.root.ahLists or {}
    return ns.root.ahLists
end
AH.Lists = Lists

local function CopyKey(key)
    return { itemID = key.itemID, itemLevel = key.itemLevel or 0, itemSuffix = key.itemSuffix or 0,
        battlePetSpeciesID = key.battlePetSpeciesID or 0 }
end

local function SameKey(a, b)
    return a.itemID == b.itemID and (a.itemLevel or 0) == (b.itemLevel or 0)
        and (a.itemSuffix or 0) == (b.itemSuffix or 0) and (a.battlePetSpeciesID or 0) == (b.battlePetSpeciesID or 0)
end

local function ListHas(list, key)
    for i, k in ipairs(list.items) do
        if SameKey(k, key) then return i end
    end
end

function AH.ToggleListItem(index, key)
    local list = Lists()[index]
    if not list then return end
    local at = ListHas(list, key)
    if at then table.remove(list.items, at) else list.items[#list.items + 1] = CopyKey(key) end
    if buy.listIndex == index then AH.Search() elseif AH.RefreshCategories then AH.RefreshCategories() end
end

local function VisibleCategories()
    local list = {}
    list[#list + 1] = { label = CreateAtlasMarkup("auctionhouse-icon-favorite", 14, 13) .. " " .. (FAVORITES or L["Favorites"]), favorites = true, depth = 0 }
    list[#list + 1] = { label = L["LISTS"], header = true, depth = 0 }
    for i, l in ipairs(Lists()) do
        list[#list + 1] = { label = l.name, listIndex = i, count = #l.items, depth = 0 }
    end
    local first = true
    for i, cat in ipairs(AuctionCategories or {}) do
        if not (cat.flags and cat.flags.WOW_TOKEN_FLAG) then
            list[#list + 1] = { label = cat.name, depth = 0, path = { i }, open = buy.cat1 == i, separator = first }
            first = false
            if buy.cat1 == i then
                for j, sub in ipairs(cat.subCategories or {}) do
                    list[#list + 1] = { label = sub.name, depth = 1, path = { i, j }, open = buy.cat2 == j }
                    if buy.cat2 == j then
                        for k, sub2 in ipairs(sub.subCategories or {}) do
                            list[#list + 1] = { label = sub2.name, depth = 2, path = { i, j, k }, open = buy.cat3 == k }
                        end
                    end
                end
            end
        end
    end
    return list
end

local function CatRow(i)
    if buy.catRows[i] then return buy.catRows[i] end
    local UI = ns.UI
    local row = CreateFrame("Button", nil, buy.catArea.child)
    row:SetHeight(26)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.strip = row:CreateTexture(nil, "ARTWORK")
    row.strip:SetPoint("TOPLEFT")
    row.strip:SetPoint("BOTTOMLEFT")
    row.strip:SetWidth(2)
    row.strip:SetColorTexture(unpack(UI.ACCENT))
    row.text = UI.Text(row, 13, "LEFT")
    row.text:SetPoint("RIGHT", -6, 0)
    row.text:SetWordWrap(false)
    row.count = UI.Text(row, 12, "RIGHT", UI.MUTED)
    row.count:SetPoint("RIGHT", -8, 0)
    row.sep = row:CreateTexture(nil, "ARTWORK")
    row.sep:SetPoint("TOPLEFT", 10, 0)
    row.sep:SetPoint("TOPRIGHT", -10, 0)
    row.sep:SetHeight(ns.PixelSize())
    row.sep:SetColorTexture(1, 1, 1, 0.08)
    row.plus = UI.IconButton(row, "Plus", function() StaticPopup_Show("MEREDANUI_AH_NEW_LIST") end, 16)
    row.plus:SetPoint("RIGHT", -6, 0)
    ns.HookScript(row.plus, "OnEnter", "OnEnter AuctionHouse.lua:566", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["New list"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(row.plus, "OnLeave", "OnLeave AuctionHouse.lua:571", function() GameTooltip:Hide() end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ns.SetScript(row, "OnEnter", "OnEnter AuctionHouse.lua:573", function(self) if not self.active and not self.entry.header then self.bg:SetColorTexture(1, 1, 1, 0.04) end end)
    ns.SetScript(row, "OnLeave", "OnLeave AuctionHouse.lua:574", function(self) if not self.active then self.bg:SetColorTexture(0, 0, 0, 0) end end)
    ns.SetScript(row, "OnClick", "OnClick AuctionHouse.lua:575", function(self, button)
        local entry = self.entry
        if entry.header then return end
        if entry.listIndex and button == "RightButton" then
            local index = entry.listIndex
            UI.OpenList(self, {
                { value = "rename", label = L["Rename"], icon = "Edit" },
                { value = "delete", label = DELETE or L["Delete"], icon = "Close", color = { 0.9, 0.31, 0.31 } },
            }, nil, function(value)
                if value == "rename" then
                    StaticPopup_Show("MEREDANUI_AH_RENAME_LIST", nil, nil, index)
                elseif value == "delete" then
                    table.remove(Lists(), index)
                    if buy.listIndex == index then buy.listIndex = nil
                    elseif buy.listIndex and buy.listIndex > index then buy.listIndex = buy.listIndex - 1 end
                    AH.Search()
                end
            end, { menu = true, title = entry.label })
            return
        end
        if button == "RightButton" then return end
        buy.listIndex = nil
        if entry.listIndex then
            buy.cat1, buy.cat2, buy.cat3, buy.favorites = nil, nil, nil, false
            buy.listIndex = entry.listIndex
        elseif entry.favorites then
            buy.cat1, buy.cat2, buy.cat3, buy.favorites = nil, nil, nil, true
        else
            local p = entry.path
            local same = buy.cat1 == p[1] and buy.cat2 == p[2] and buy.cat3 == p[3]
            buy.favorites = false
            if same and #p == 1 then
                buy.cat1, buy.cat2, buy.cat3 = nil, nil, nil -- collapse
            else
                buy.cat1, buy.cat2, buy.cat3 = p[1], p[2], p[3]
            end
        end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        AH.Search()
    end)
    buy.catRows[i] = row
    return row
end

local function LayoutCategories()
    local UI = ns.UI
    local list = VisibleCategories()
    local width = buy.catArea:GetWidth()
    for i, entry in ipairs(list) do
        local row = CatRow(i)
        row.entry = entry
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
        row:SetWidth(width)
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", 10 + entry.depth * 12, 0)
        row.text:SetPoint("RIGHT", -6, 0)
        local p = entry.path
        local active = entry.favorites and buy.favorites
            or (entry.listIndex and buy.listIndex == entry.listIndex)
            or (p and not buy.favorites and not buy.listIndex and buy.cat1 == p[1] and buy.cat2 == p[2] and buy.cat3 == p[3])
        row.active = active and true or false
        row.text:SetText((entry.depth == 2 and "› " or "") .. (entry.label or ""))
        row.text:SetTextColor(unpack(active and UI.ACCENT or (entry.open and UI.TEXT or (entry.depth > 0 and UI.MUTED or UI.TEXT))))
        row.text:SetPoint("RIGHT", entry.count and -30 or -6, 0)
        row.count:SetText(entry.count or "")
        row.sep:SetShown(entry.separator and true or false)
        row.plus:SetShown(entry.header and true or false)
        if entry.header then
            ns.SetFont(row.text, 11, "", "bold")
            row.text:SetTextColor(unpack(UI.MUTED))
        else
            row.text:SetFont(ns.STYLE.font, ns.FontPx(13), "")
        end
        row.bg:SetColorTexture(unpack(active and { 0.122, 0.141, 0.133, 1 } or { 0, 0, 0, 0 }))
        row.strip:SetShown(active and true or false)
        row:Show()
    end
    for i = #list + 1, #buy.catRows do buy.catRows[i]:Hide() end
    buy.catArea.child:SetWidth(width)
    buy.catArea:SetContentHeight(#list * 26)
end
AH.RefreshCategories = LayoutCategories

-- Buy: search and results ----------------------------------------------------------------------------

-- Result order (#202): name, level and price are sorted by the server (new query), upgrade here
-- over the loaded results (the server sends price order). Kept per account in ns.root.ahSort.
local SERVER_SORT = { price = 0, name = 1, level = 2 }
local function SortState()
    local state = ns.root.ahSort
    if type(state) ~= "table" or not (SERVER_SORT[state.key] or state.key == "upgrade") then
        state = { key = "price", reverse = false }
        ns.root.ahSort = state
    end
    return state
end
local function Sorts()
    local state = SortState()
    local primary = SERVER_SORT[state.key]
    if not primary then return { { sortOrder = 0, reverseSort = false }, { sortOrder = 1, reverseSort = false } } end
    local second = primary == 0 and 1 or 0
    return { { sortOrder = primary, reverseSort = state.reverse and true or false }, { sortOrder = second, reverseSort = false } }
end

local function DefaultFilters()
    local list = {}
    local E = Enum.AuctionHouseFilter
    for _, key in ipairs({ "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality" }) do
        if E[key] and not (buy.hideQuality and buy.hideQuality[key]) then list[#list + 1] = E[key] end
    end
    if buy.usableOnly and E.UsableOnly then list[#list + 1] = E.UsableOnly end
    if buy.uncollectedOnly and E.UncollectedOnly then list[#list + 1] = E.UncollectedOnly end
    return list
end

-- search a name from outside (crafting queue shopping list); true if the window was open
function AH.SearchFor(text)
    if not (window and window:IsShown() and buy.search) then return false end
    buy.search:SetText(text or "")
    buy.cat1, buy.cat2, buy.cat3, buy.favorites, buy.listIndex = nil, nil, nil, false, nil
    AH.Search()
    return true
end

-- Shift-click an item (bags, chat link, professions) while the mUI auction house is open: its name goes
-- into the search, like Blizzard does for its own window in ChatFrameUtil.InsertLink (#180). Only
-- when no chat or macro edit box has taken the link, the same order Blizzard uses.
local function OnInsertLink(text)
    if type(text) ~= "string" or not (window and window:IsShown()) then return end
    if ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow() then return end
    if MacroFrameText and MacroFrameText:HasFocus() then return end
    if ns.WhisperTyping and ns.WhisperTyping() then return end -- mUI whisper window takes the link
    local name
    if text:find("battlepet:", 1, true) then
        name = text:match("%[(.+)%]")
    elseif text:find("item:", 1, true) then
        name = C_Item.GetItemInfo(text) or text:match("%[(.+)%]")
    end
    if name then AH.SearchFor(name) end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then ns.Hook("Hook AuctionHouse.lua:716", ChatFrameUtil, "InsertLink", OnInsertLink) end

function AH.Search()
    if not window or not window:IsShown() then return end
    buy.mode = "browse"
    buy.results = {}
    AH.ShowBuyMode()
    LayoutCategories()
    if buy.favorites then
        C_AuctionHouse.SearchForFavorites(Sorts())
        AH.SetFooter(L["Loading …"])
        return
    end
    local shopping = buy.listIndex and Lists()[buy.listIndex]
    if shopping then
        if #shopping.items == 0 then
            AH.RefreshResults()
            return
        end
        C_AuctionHouse.SearchForItemKeys(shopping.items, Sorts())
        AH.SetFooter(L["Loading …"])
        return
    end
    local text = strtrim(buy.search:GetText() or "")
    local node = CategoryPath()
    -- nothing to look for (Blizzard still searches when only a level range is set)
    local levels = (buy.minLevel or 0) > 0 or (buy.maxLevel or 0) > 0
    if text == "" and not node and not levels then
        AH.RefreshResults()
        return
    end
    local filters = DefaultFilters()
    if node and node.implicitFilter then filters[#filters + 1] = node.implicitFilter end
    C_AuctionHouse.SendBrowseQuery({
        searchString = text,
        sorts = Sorts(),
        filters = filters,
        itemClassFilters = node and node.filters or nil,
        minLevel = buy.minLevel or 0,
        maxLevel = buy.maxLevel or 0,
    })
    AH.SetFooter(L["Searching …"])
end

-- Recent searches: only what the player sent (Enter, the search button, a pick from the list).
-- Every search used to count, so half-typed words landed there when a category was clicked.
local function RememberSearch()
    local text = strtrim(buy.search:GetText() or "")
    if text == "" then return end
    local recent = ns.root.ahRecent or {}
    for i = #recent, 1, -1 do if recent[i] == text then table.remove(recent, i) end end
    table.insert(recent, 1, text)
    while #recent > 6 do table.remove(recent) end
    ns.root.ahRecent = recent
end
local function SubmitSearch()
    ns.UI.CloseList()
    buy.search:ClearFocus()
    buy.favorites, buy.listIndex = false, nil
    RememberSearch()
    AH.Search()
end

local RESULT_COLUMNS
local function ResultColumns()
    RESULT_COLUMNS = RESULT_COLUMNS or {
        { title = L["Item"], sort = "name" },
        { title = L["Upgrade"], width = 90, sort = "upgrade" },
        { title = L["Level"], width = 60, sort = "level" },
        { title = L["Available"], width = 90 },
        { title = L["From price"], width = 150, align = "RIGHT", sort = "price" },
    }
    return RESULT_COLUMNS
end

-- One menu for an item (right-click on a result, + in the item view): favorite, then every list
-- as a toggle (tick = the item is in it), then "New list". No submenu.
local function ItemMenu(owner, key, name, withFavorite)
    local UI = ns.UI
    local items = {}
    local favorite = C_AuctionHouse.IsFavoriteItem(key)
    if withFavorite and C_AuctionHouse.FavoritesAreAvailable() and (favorite or not C_AuctionHouse.HasMaxFavorites()) then
        items[#items + 1] = { value = "fav", label = favorite and L["Remove from favorites"] or L["Add to favorites"],
            icon = "Star", iconColor = { 0.9, 0.71, 0.23 } }
    end
    items[#items + 1] = { value = "__lists", label = L["Lists"], inert = true, color = UI.MUTED, separator = #items > 0 }
    for i, l in ipairs(Lists()) do
        items[#items + 1] = { value = i, label = l.name, icon = ListHas(l, key) and "Check" or nil, iconColor = UI.ACCENT }
    end
    items[#items + 1] = { value = "new", label = L["New list …"], icon = "Plus", color = UI.ACCENT, iconColor = UI.ACCENT }
    UI.OpenList(owner, items, nil, function(value)
        if value == "fav" then C_AuctionHouse.SetFavoriteItem(key, not favorite)
        elseif value == "new" then StaticPopup_Show("MEREDANUI_AH_NEW_LIST", nil, nil, CopyKey(key))
        elseif type(value) == "number" then AH.ToggleListItem(value, key) end
    end, { menu = true, title = name, indent = true })
end
AH.ItemMenu = ItemMenu

-- Upgrade column (#201): the same rating as bags and tooltips (MeredanUI_Upgrades), for the row's
-- real link (AH.ResultLink). { kind = "up" | "fill" | "later", pct }, nil = no upgrade or unknown.
local LATER_COLOR = { 0.35, 0.65, 1 } -- like the tooltip's "usable at level" gain
local upgradeCache = {}
function AH.ClearUpgradeCache() wipe(upgradeCache) end
local function UpgradeOf(itemKey, info)
    if not ns.UpgradePercent then return end
    local link = AH.ResultLink(itemKey, info)
    if not link then return end
    local cached = upgradeCache[link]
    if cached ~= nil then return cached or nil end
    if not C_Item.GetItemInfo(link) then return end -- still loading: rate it later
    local result
    if ns.FillsEmptySlot and ns.FillsEmptySlot(link) then
        result = { kind = "fill" }
    else
        local pct = ns.UpgradePercent(link)
        if pct and pct > 0 then
            result = { kind = "up", pct = pct }
        else
            pct = ns.UpgradePercentLater and ns.UpgradePercentLater(link)
            if pct and pct > 0 then result = { kind = "later", pct = pct } end
        end
    end
    upgradeCache[link] = result or false
    return result
end
local RANK = { up = 3, fill = 2, later = 1 }

local function SortByUpgrade(results, reverse)
    local keyed = {}
    for i, r in ipairs(results) do
        local up = not r.missing and UpgradeOf(r.itemKey) or nil
        keyed[i] = { r = r, i = i, rank = up and RANK[up.kind] or 0, pct = up and up.pct or 0 }
    end
    table.sort(keyed, function(a, b)
        if a.rank ~= b.rank then
            if reverse then return a.rank < b.rank end
            return a.rank > b.rank
        end
        if a.pct ~= b.pct then
            if reverse then return a.pct < b.pct end
            return a.pct > b.pct
        end
        return a.i < b.i -- server order (price) for equal ratings
    end)
    local sorted = {}
    for i, k in ipairs(keyed) do sorted[i] = k.r end
    return sorted
end

local function FillUpgrade(row, itemKey, info, missing)
    local cell = row.cells[2]
    if not row.upIcon then
        row.upIcon = ns.UI.Icon(row, "Upgrade", 14, ns.UPGRADE_COLOR)
        row.upIcon:SetPoint("LEFT", cell, "LEFT", 0, 0)
        row.upText = ns.UI.Text(row, 12, "LEFT")
        row.upText:SetPoint("LEFT", row.upIcon, "RIGHT", 3, 0)
        row.upText:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
        row.upText:SetWordWrap(false)
    end
    cell:SetText("")
    local up = not missing and UpgradeOf(itemKey, info) or nil
    if not up then
        row.upIcon:Hide()
        row.upText:SetText("")
        return
    end
    if up.kind == "fill" then
        row.upIcon:Hide()
        row.upText:ClearAllPoints()
        row.upText:SetPoint("LEFT", cell, "LEFT", 0, 0)
        row.upText:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
        row.upText:SetText(L["Empty slot"])
        row.upText:SetTextColor(unpack(ns.UI.ACCENT))
        return
    end
    local color = up.kind == "later" and LATER_COLOR or ns.UPGRADE_COLOR
    row.upIcon:SetVertexColor(unpack(color))
    row.upIcon:Show()
    row.upText:ClearAllPoints()
    row.upText:SetPoint("LEFT", row.upIcon, "RIGHT", 3, 0)
    row.upText:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
    -- tiny gains (a bit more armor) show the arrow only
    row.upText:SetText(up.pct >= 0.05 and ns.FormatUpgradePercent and ns.FormatUpgradePercent(up.pct) or "")
    row.upText:SetTextColor(unpack(color))
end

function AH.RefreshResults()
    if buy.mode ~= "browse" or not buy.list then return end
    local UI = ns.UI
    local results = buy.results
    local shopping = buy.listIndex and Lists()[buy.listIndex]
    if shopping then
        results = {}
        for _, r in ipairs(buy.results) do results[#results + 1] = r end
        for _, key in ipairs(shopping.items) do
            local found = false
            for _, r in ipairs(buy.results) do
                if r.itemKey and SameKey(r.itemKey, key) then found = true break end
            end
            if not found then results[#results + 1] = { itemKey = key, missing = true } end
        end
    end
    if AH.RecordPrice then
        for _, result in ipairs(results) do
            if result.itemKey and result.minPrice and (result.totalQuantity or 0) > 0 then
                AH.RecordPrice(result.itemKey.itemID, result.minPrice)
            end
        end
    end
    local state = SortState()
    if state.key == "upgrade" then results = SortByUpgrade(results, state.reverse) end
    buy.list.header:ShowSort(state.key, state.reverse)
    buy.list:Fill(results, function(row, result)
        local info = AH.KeyInfo(result.itemKey)
        if info then
            row.icon:SetTexture(info.iconFileID)
            row.cells[1]:SetText(info.itemName or "")
            row.cells[1]:SetTextColor(AH.QualityColor(info.quality))
        else
            row.icon:SetTexture(134400)
            row.cells[1]:SetText("…")
            row.cells[1]:SetTextColor(unpack(UI.MUTED))
        end
        local level = C_AuctionHouse.GetItemKeyRequiredLevel and C_AuctionHouse.GetItemKeyRequiredLevel(result.itemKey)
        FillUpgrade(row, result.itemKey, info, result.missing)
        row.cells[3]:SetText(level and level > 1 and level or "")
        if result.missing or (result.totalQuantity or 0) == 0 then
            row.cells[4]:SetText("|cff99978f–|r")
            row.cells[5]:SetText("|cff99978f" .. L["not listed"] .. "|r")
        else
            row.cells[4]:SetText(result.totalQuantity or "")
            row.cells[5]:SetText(AH.Money(result.minPrice))
        end
        row:SetSelected(false)
        row.OnHover = function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local link, randomStats = AH.ResultLink(result.itemKey, info)
            if link and randomStats then
                GameTooltip:SetHyperlink(link)
            else
                -- group tooltip without the right stats: no upgrade rating (it would score the base item)
                ns.noUpgradeTooltipOwner = randomStats and self or nil
                GameTooltip:SetItemKey(result.itemKey.itemID, result.itemKey.itemLevel, result.itemKey.itemSuffix)
                if randomStats then GameTooltip:AddLine(L["Click to see each auction's stats"], 0.6, 0.59, 0.56, true) end
            end
            GameTooltip:Show()
        end
        ns.SetScript(row, "OnClick", "OnClick AuctionHouse.lua:963", function(_, button)
            if button == "RightButton" then
                ItemMenu(row, result.itemKey, info and info.itemName or "", true)
                return
            end
            if result.missing then return end
            if IsModifiedClick("CHATLINK") then
                local _, link = C_Item.GetItemInfo(result.itemKey.itemID)
                if link and ChatFrameUtil and ChatFrameUtil.InsertLink then ChatFrameUtil.InsertLink(link) end
                return
            end
            AH.OpenItem(result.itemKey, info and info.isCommodity, result.minPrice)
        end)
    end)
    local count = #results
    buy.empty:SetShown(count == 0)
    if shopping and count == 0 then
        buy.empty:SetText(L["This list is empty. Right-click an item in the results: Add to list."])
    else
        buy.empty:SetText(L["Search for something or pick a category. Right-click adds favorites – they show up right away when you open the auction house."])
    end
    AH.SetFooter(count > 0 and (L["%d items found"]:format(count) .. "  ·  " .. L["Right-click an item: lists, favorite"])
        or L["Right-click an item: lists, favorite"])
end

-- Buy: single item -----------------------------------------------------------------------------------

local item = {}
buy.item = item

local function ItemColumns()
    return {
        { title = AUCTION_HOUSE_BROWSE_HEADER_BID or L["Current bid"], width = 170 },
        { title = AUCTION_HOUSE_BROWSE_HEADER_BUYOUT or L["Buyout"], width = 170 },
        { title = L["Time left"], width = 120 },
        { title = "" },
    }
end

function AH.RefreshItem()
    if buy.mode ~= "item" or not buy.itemKey then return end
    local key = buy.itemKey
    local rows = {}
    for i = 1, C_AuctionHouse.GetNumItemSearchResults(key) do
        local result = C_AuctionHouse.GetItemSearchResultInfo(key, i)
        if result then
            rows[#rows + 1] = result
            AH.RememberLink(result.itemLink)
        end
    end
    if not buy.selectedAuction and rows[1] then buy.selectedAuction = rows[1].auctionID end
    local selected
    item.list:Fill(rows, function(row, result)
        local own = AH.IsOwn(result.owners)
        row.cells[1]:SetText(result.bidAmount and AH.Money(result.bidAmount) or (result.minBid and ("|cff99978f" .. AH.Money(result.minBid) .. "|r") or "|cff99978f–|r"))
        row.cells[2]:SetText(result.buyoutAmount and AH.Money(result.buyoutAmount) or "|cff99978f–|r")
        row.cells[3]:SetText(AH.TimeLeftText(result.timeLeft))
        row.cells[4]:SetText(own and ("|cff8ecbb4" .. L["You"] .. "|r") or "")
        local isSelected = result.auctionID == buy.selectedAuction
        row:SetSelected(isSelected)
        if isSelected then selected = result end
        row.OnHover = function(self)
            if not result.itemLink then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(result.itemLink)
            GameTooltip:Show()
        end
        ns.SetScript(row, "OnClick", "OnClick AuctionHouse.lua:1030", function()
            buy.selectedAuction = result.auctionID
            buy.bidTouched = false
            AH.RefreshItem()
        end)
    end)
    item.count:SetText(L["%d available"]:format(#rows))
    item.empty:SetShown(#rows == 0)
    -- bottom: bid and buyout
    item.selected = selected
    local canBid = selected and not AH.IsOwn(selected.owners) and selected.minBid ~= nil
    local canBuy = selected and not AH.IsOwn(selected.owners) and selected.buyoutAmount ~= nil
    if selected and not buy.bidTouched then item.bid:SetValue(selected.minBid or 0) end
    item.bidButton:SetEnabled(canBid and true or false)
    item.bidButton:SetAlpha(canBid and 1 or 0.45)
    item.buyButton:SetEnabled(canBuy and true or false)
    item.buyButton:SetAlpha(canBuy and 1 or 0.45)
    item.buyButton.Text:SetText((BUYOUT or L["Buyout"]) .. (canBuy and ("  ·  " .. AH.Money(selected.buyoutAmount)) or ""))
end

function AH.OpenItem(itemKey, isCommodity, minPrice)
    buy.itemKey = itemKey
    buy.selectedAuction = nil
    buy.bidTouched = false
    buy.mode = isCommodity and "commodity" or "item"
    local info = AH.KeyInfo(itemKey)
    local target = isCommodity and buy.commodity or item
    target.icon:SetTexture(info and info.iconFileID or 134400)
    target.name:SetText(info and info.itemName or "")
    target.name:SetTextColor(AH.QualityColor(info and info.quality))
    local level = C_AuctionHouse.GetItemKeyRequiredLevel and C_AuctionHouse.GetItemKeyRequiredLevel(itemKey)
    target.sub:SetText(level and level > 1 and L["Level %d"]:format(level) or "")
    target.star:SetFavorite(C_AuctionHouse.IsFavoriteItem(itemKey))
    if isCommodity then
        buy.commodity.quantity:SetText("1")
    end
    AH.ShowBuyMode()
    C_AuctionHouse.SendSearchQuery(itemKey, { { sortOrder = 4, reverseSort = false }, { sortOrder = 3, reverseSort = false } }, false)
    AH.SetFooter(L["Loading …"])
end

-- Buy: commodities -----------------------------------------------------------------------------------

local commodity = { ladderRows = {} }
buy.commodity = commodity

local function CommodityQuantity()
    return math.max(tonumber(commodity.quantity:GetText()) or 0, 0)
end

function AH.RefreshCommodity()
    if buy.mode ~= "commodity" or not buy.itemKey then return end
    local itemID = buy.itemKey.itemID
    local count = C_AuctionHouse.GetNumCommoditySearchResults(itemID)
    local quantity = CommodityQuantity()
    -- price for the requested quantity (Blizzard's calculation: cheapest first, own listings excluded)
    local total, totalPrice, used = 0, 0, 0
    local rows = {}
    for i = 1, count do
        local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
        if result then
            rows[#rows + 1] = result
            local available = result.quantity - (result.numOwnerItems or 0)
            if total < quantity and available > 0 then
                local take = math.min(available, quantity - total)
                total = total + take
                totalPrice = totalPrice + take * result.unitPrice
                used = #rows
            end
        end
    end
    commodity.ladder:Fill(rows, function(row, result, i)
        row.cells[1]:SetText(AH.Money(result.unitPrice))
        row.cells[2]:SetText(result.quantity)
        row.cells[3]:SetText((result.numOwnerItems or 0) > 0 and ("|cff8ecbb4" .. L["You"] .. "|r") or "")
        row:SetSelected(i <= used and quantity > 0)
        ns.SetScript(row, "OnClick", "OnClick AuctionHouse.lua:1106", function()
            -- buy everything up to this price tier
            local sum = 0
            for j = 1, i do sum = sum + rows[j].quantity - (rows[j].numOwnerItems or 0) end
            commodity.quantity:SetText(tostring(math.max(sum, 1)))
            AH.RefreshCommodity()
        end)
    end)
    local available = C_AuctionHouse.GetCommoditySearchResultsQuantity and C_AuctionHouse.GetCommoditySearchResultsQuantity(itemID) or 0
    commodity.count:SetText(L["%d available"]:format(available))
    local unit = total > 0 and AH.Sanitize(math.floor(totalPrice / total)) or 0
    commodity.unit:SetText(total > 0 and AH.Money(unit) or "–")
    commodity.total:SetText(total > 0 and AH.Money(totalPrice) or "–")
    commodity.short:SetShown(quantity > total and count > 0)
    commodity.totalPrice, commodity.totalQuantity = totalPrice, total
    local canBuy = total > 0 and total == quantity and GetMoney() >= totalPrice
    commodity.buyButton:SetEnabled(canBuy)
    commodity.buyButton:SetAlpha(canBuy and 1 or 0.45)
    commodity.buyButton.Text:SetText((PURCHASE or L["Buy"]) .. (total > 0 and ("  ·  " .. AH.Money(totalPrice)) or ""))
    commodity.empty:SetShown(count == 0)
end

-- Purchase confirmation for commodities (Blizzard: request price first, then confirm)
local dialog
local function CloseDialog()
    if dialog and dialog:IsShown() then dialog:Hide() end
end

local function OpenCommodityDialog()
    local UI = ns.UI
    local itemID = buy.itemKey and buy.itemKey.itemID
    local quantity = commodity.totalQuantity or 0
    if not itemID or quantity <= 0 then return end
    if not dialog then
        dialog = CreateFrame("Frame", "MeredanUIAuctionBuyDialog", UIParent)
        dialog:SetSize(380, 150)
        dialog:SetFrameStrata("DIALOG")
        dialog:SetToplevel(true)
        dialog:EnableMouse(true)
        UI.Box(dialog, ns.STYLE.panelColor, true)
        ns.RuneFrame(dialog, { small = true })
        tinsert(UISpecialFrames, "MeredanUIAuctionBuyDialog")
        dialog.title = UI.Text(dialog, 15, "CENTER")
        dialog.title:SetPoint("TOP", 0, -18)
        ns.SetFont(dialog.title, 15, "", "bold")
        dialog.price = UI.Text(dialog, 15, "CENTER")
        dialog.price:SetPoint("TOP", dialog.title, "BOTTOM", 0, -10)
        dialog.state = UI.Text(dialog, 12, "CENTER", UI.MUTED)
        dialog.state:SetPoint("TOP", dialog.price, "BOTTOM", 0, -6)
        dialog.state:SetWidth(340)
        dialog.confirm = UI.Button(dialog, L["Buy now"], function()
            if dialog.ready then
                dialog.ready = false
                dialog.confirm:SetEnabled(false)
                dialog.state:SetText(L["Buying …"])
                C_AuctionHouse.ConfirmCommoditiesPurchase(dialog.itemID, dialog.quantity)
            end
        end, 160)
        dialog.confirm:SetHeight(30)
        dialog.confirm:SetPoint("BOTTOMRIGHT", dialog, "BOTTOM", -4, 16)
        dialog.confirm:SetMotionScriptsWhileDisabled(true)
        local cancel = UI.Button(dialog, CANCEL or L["Cancel"], function() dialog:Hide() end, 160)
        cancel:SetHeight(30)
        cancel:SetPoint("BOTTOMLEFT", dialog, "BOTTOM", 4, 16)
        ns.SetScript(dialog, "OnHide", "OnHide AuctionHouse.lua:1170", function()
            C_AuctionHouse.CancelCommoditiesPurchase()
            dialog.ready = false
            if buy.mode == "commodity" and buy.itemKey then C_AuctionHouse.RefreshCommoditySearchResults(buy.itemKey.itemID) end
        end)
        ns.SetOnUpdate(dialog, "OnUpdate AuctionHouse.lua:1175", function(self)
            if not self.ready then return end
            local remaining = C_AuctionHouse.GetQuoteDurationRemaining and C_AuctionHouse.GetQuoteDurationRemaining() or 30
            if remaining <= 0 then self:Hide() return end
            if remaining <= 10 then self.state:SetText(L["Price held for %d sec."]:format(math.ceil(remaining))) end
        end)
    end
    local info = AH.KeyInfo(buy.itemKey)
    dialog.itemID, dialog.quantity, dialog.preview = itemID, quantity, commodity.totalPrice
    dialog.title:SetText((info and info.itemName or "") .. "  × " .. quantity)
    dialog.price:SetText(AH.Money(commodity.totalPrice))
    dialog.state:SetText(L["Checking price …"])
    dialog.ready = false
    dialog.confirm:SetEnabled(false)
    dialog:ClearAllPoints()
    dialog:SetPoint("CENTER", window, "CENTER", 0, 40)
    dialog:Show()
    C_AuctionHouse.StartCommoditiesPurchase(itemID, quantity)
end

ns:On("COMMODITY_PRICE_UPDATED", "AuctionHouse.lua:1195", function(_, unitPrice, totalPrice)
    if not (dialog and dialog:IsShown()) then return end
    if dialog.preview and totalPrice > dialog.preview * 1.05 then
        dialog.state:SetText("|cffe65050" .. L["Price is no longer available."] .. "|r")
        return
    end
    dialog.totalPrice = totalPrice
    dialog.price:SetText(AH.Money(totalPrice))
    dialog.state:SetText(totalPrice > (dialog.preview or 0) and ("|cffe6a050" .. L["Price went up a little."] .. "|r") or "")
    dialog.ready = true
    dialog.confirm:SetEnabled(true)
end)
ns:On("COMMODITY_PRICE_UNAVAILABLE", "AuctionHouse.lua:1207", function()
    if dialog and dialog:IsShown() then dialog.state:SetText("|cffe65050" .. L["Price is no longer available."] .. "|r") end
end)
ns:On("COMMODITY_PURCHASE_SUCCEEDED", "AuctionHouse.lua:1210", function()
    if not (dialog and dialog:IsShown()) then return end
    PlaySound(SOUNDKIT.LOOT_WINDOW_COIN_SOUND)
    if AH.RecordPurchase then
        local info = AH.KeyInfo(buy.itemKey)
        AH.RecordPurchase(info and info.itemName or "?", buy.itemKey and buy.itemKey.itemID, dialog.quantity, dialog.totalPrice or dialog.preview or 0)
    end
    dialog:Hide()
end)
ns:On("COMMODITY_PURCHASE_FAILED", "AuctionHouse.lua:1219", function()
    if dialog and dialog:IsShown() then dialog.state:SetText("|cffe65050" .. L["Price is no longer available."] .. "|r") end
end)

-- Buy: setup -----------------------------------------------------------------------------------------

local function Star(parent)
    local star = CreateFrame("Button", nil, parent)
    star:SetSize(26, 26)
    star.icon = star:CreateTexture(nil, "ARTWORK")
    star.icon:SetAllPoints()
    function star:SetFavorite(on)
        self.on = on
        self.icon:SetAtlas(on and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off")
        self.icon:SetDesaturated(not on)
    end
    ns.SetScript(star, "OnClick", "OnClick AuctionHouse.lua:1235", function(self)
        local key = buy.itemKey
        if not key then return end
        if C_AuctionHouse.FavoritesAreAvailable() and (self.on or not C_AuctionHouse.HasMaxFavorites()) then
            C_AuctionHouse.SetFavoriteItem(key, not self.on)
            self:SetFavorite(not self.on)
        end
    end)
    ns.SetScript(star, "OnEnter", "OnEnter AuctionHouse.lua:1243", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.on and L["Remove from favorites"] or L["Add to favorites"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(star, "OnLeave", "OnLeave AuctionHouse.lua:1248", function() GameTooltip:Hide() end)
    star:SetFavorite(false)
    return star
end

local function ItemHeader(parent, target)
    local UI = ns.UI
    local top = CreateFrame("Frame", nil, parent)
    top:SetHeight(30)
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    local back = UI.Button(top, "‹  " .. (BACK or L["Back"]), function()
        buy.mode = "browse"
        AH.ShowBuyMode()
        AH.RefreshResults()
    end, 100)
    back:SetHeight(28)
    back:SetPoint("LEFT")
    local refresh = AH.RefreshButton(top, function()
        if not buy.itemKey then return end
        if buy.mode == "commodity" then C_AuctionHouse.RefreshCommoditySearchResults(buy.itemKey.itemID)
        else C_AuctionHouse.RefreshItemSearchResults(buy.itemKey) end
    end)
    refresh:SetPoint("RIGHT")
    target.count = UI.Text(top, 12, "RIGHT", UI.MUTED)
    target.count:SetPoint("RIGHT", refresh, "LEFT", -10, 0)
    local card = AH.Panel(parent)
    card:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -8)
    card:SetPoint("RIGHT")
    card:SetHeight(64)
    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(44, 44)
    holder:SetPoint("LEFT", 12, 0)
    ns.AddItemFrame(holder, nil, 2)
    target.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, target.icon, nil, 2)
    target.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder:EnableMouse(true)
    ns.SetScript(holder, "OnEnter", "OnEnter AuctionHouse.lua:1286", function(self)
        if not buy.itemKey then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemKey(buy.itemKey.itemID, buy.itemKey.itemLevel, buy.itemKey.itemSuffix)
        GameTooltip:Show()
    end)
    ns.SetScript(holder, "OnLeave", "OnLeave AuctionHouse.lua:1292", function() GameTooltip:Hide() end)
    target.name = UI.Text(card, 16, "LEFT")
    ns.SetFont(target.name, 16, "", "bold")
    target.name:SetPoint("TOPLEFT", holder, "TOPRIGHT", 12, -4)
    target.sub = UI.Text(card, 12, "LEFT", UI.MUTED)
    target.sub:SetPoint("TOPLEFT", target.name, "BOTTOMLEFT", 0, -5)
    target.star = Star(card)
    target.star:SetPoint("RIGHT", -12, 0)
    target.lists = UI.IconButton(card, "Plus", function(self)
        if buy.itemKey then
            local info = AH.KeyInfo(buy.itemKey)
            ItemMenu(self, buy.itemKey, info and info.itemName or "", false)
        end
    end, 20)
    target.lists:SetPoint("RIGHT", target.star, "LEFT", -10, 0)
    ns.HookScript(target.lists, "OnEnter", "OnEnter AuctionHouse.lua:1307", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Add to list"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(target.lists, "OnLeave", "OnLeave AuctionHouse.lua:1312", function() GameTooltip:Hide() end)
    return card
end

local function CreateBuyView(view)
    local UI = ns.UI
    -- search
    local favButton = UI.IconButton(view, "Close", function()
        buy.cat1, buy.cat2, buy.cat3, buy.favorites, buy.listIndex = nil, nil, nil, true, nil
        AH.Search()
    end, 30)
    favButton.icon:SetAtlas("auctionhouse-icon-favorite")
    favButton:SetPoint("TOPLEFT")
    ns.HookScript(favButton, "OnEnter", "OnEnter AuctionHouse.lua:1325", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(FAVORITES or L["Favorites"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(favButton, "OnLeave", "OnLeave AuctionHouse.lua:1330", function() GameTooltip:Hide() end)
    local searchButton = UI.Button(view, SEARCH or L["Search"], function() SubmitSearch() end, 110)
    searchButton:SetHeight(30)
    searchButton:SetPoint("TOPRIGHT")
    -- icon only like the map and friends filters
    local filter = UI.IconButton(view, "Filter", function(self)
        GameTooltip:Hide()
        AH.OpenFilter(self)
    end, 30)
    filter.icon:SetSize(16, 16)
    filter:SetPoint("RIGHT", searchButton, "LEFT", -6, 0)
    ns.HookScript(filter, "OnEnter", "OnEnter AuctionHouse.lua:1341", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(FILTER or L["Filter"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(filter, "OnLeave", "OnLeave AuctionHouse.lua:1346", function() GameTooltip:Hide() end)
    -- level range (Blizzard keeps it in the filter menu; Classic's auction house had it next to the search)
    local function LevelBox(key)
        local box = UI.EditBox(view, 30)
        box:SetFont(ns.STYLE.font, ns.FontPx(13), "")
        box:SetNumeric(true)
        box:SetMaxLetters(2)
        box:SetWidth(40)
        box:SetJustifyH("CENTER")
        ns.HookScript(box, "OnTextChanged", "OnTextChanged AuctionHouse.lua:level", function(self)
            buy[key] = tonumber(self:GetText()) or 0
            AH.UpdateFilterClear()
        end)
        ns.SetScript(box, "OnEnterPressed", "OnEnterPressed AuctionHouse.lua:level", function() SubmitSearch() end)
        return box
    end
    local maxLevel = LevelBox("maxLevel")
    maxLevel:SetPoint("RIGHT", filter, "LEFT", -6, 0)
    local dash = UI.Text(view, 13, "CENTER", UI.MUTED)
    dash:SetText("–")
    dash:SetPoint("RIGHT", maxLevel, "LEFT", -4, 0)
    local minLevel = LevelBox("minLevel")
    minLevel:SetPoint("RIGHT", dash, "LEFT", -4, 0)
    buy.levelBoxes = { minLevel, maxLevel }
    buy.filterClear = UI.IconButton(view, "Close", function() AH.ClearFilters() end, 14)
    buy.filterClear:SetPoint("CENTER", filter, "TOPRIGHT", -2, -2)
    buy.filterClear:SetFrameLevel(filter:GetFrameLevel() + 5)
    buy.filterClear:Hide()
    ns.HookScript(buy.filterClear, "OnEnter", "OnEnter AuctionHouse.lua:filter-clear", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Reset filters"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(buy.filterClear, "OnLeave", "OnLeave AuctionHouse.lua:filter-clear", function() GameTooltip:Hide() end)
    local levelLabel = UI.Text(view, 13, "RIGHT", UI.MUTED)
    levelLabel:SetText(L["Level"])
    levelLabel:SetPoint("RIGHT", minLevel, "LEFT", -8, 0)
    buy.search = UI.EditBox(view, 30)
    buy.search:SetFont(ns.STYLE.font, ns.FontPx(13), "")
    buy.search:SetPoint("LEFT", favButton, "RIGHT", 6, 0)
    buy.search:SetPoint("RIGHT", levelLabel, "LEFT", -10, 0)
    AH.TabChain(buy.search, minLevel, maxLevel)
    ns.SetScript(buy.search, "OnEnterPressed", "OnEnterPressed AuctionHouse.lua:1388", function() SubmitSearch() end)
    local hint = UI.Text(buy.search, 13, "LEFT", { 0.47, 0.46, 0.43 })
    hint:SetPoint("LEFT", 10, 0)
    hint:SetPoint("RIGHT", -26, 0) -- long translations end with "…" inside the box, before the X
    hint:SetWordWrap(false)
    hint:SetText(L["Search … (e.g. leather, copper ore)"])
    ns.HookScript(buy.search, "OnTextChanged", "OnTextChanged AuctionHouse.lua:1394", function(self, userInput)
        hint:SetShown(self:GetText() == "")
        if userInput and self:GetText() ~= "" then ns.UI.CloseList() end -- typing: the recent list makes room
    end)
    UI.AddClearButton(buy.search)
    ns.HookScript(buy.search, "OnEditFocusGained", "OnEditFocusGained AuctionHouse.lua:1399", function(self)
        local recent = ns.root.ahRecent or {}
        if self:GetText() ~= "" or #recent == 0 then return end
        local items = {}
        for _, text in ipairs(recent) do items[#items + 1] = { value = text, label = text } end
        UI.OpenList(self, items, nil, function(value) self:SetText(value) SubmitSearch() end)
    end)

    -- categories
    local catPanel = AH.Panel(view)
    catPanel:SetPoint("TOPLEFT", 0, -38)
    catPanel:SetPoint("BOTTOMLEFT")
    catPanel:SetWidth(CAT_W)
    buy.catArea = UI.ScrollArea(catPanel)
    buy.catArea:SetPoint("TOPLEFT", 2, -4)
    buy.catArea:SetPoint("BOTTOMRIGHT", -14, 4)

    -- results
    local area = CreateFrame("Frame", nil, view)
    area:SetPoint("TOPLEFT", catPanel, "TOPRIGHT", 10, 0)
    area:SetPoint("BOTTOMRIGHT")
    buy.browseFrame = area
    buy.list = AH.List(area, ResultColumns(), true, true)
    buy.list.header:SetPoint("TOPLEFT")
    buy.list.header:SetPoint("TOPRIGHT", -16, 0)
    buy.list.area:SetPoint("BOTTOMRIGHT", -16, 0)
    buy.list.header.onSort = function(key)
        local state = SortState()
        if state.key == key then state.reverse = not state.reverse else state.key, state.reverse = key, false end
        buy.list.header:ShowSort(state.key, state.reverse)
        -- upgrade order is ours: re-sort what is loaded; the others need a new query
        if key == "upgrade" or not (buy.mode == "browse" and #(buy.results or {}) > 0) then
            AH.RefreshResults()
        else
            AH.Search()
        end
    end
    buy.list.onNearEnd = function() -- like Blizzard: the next part of the results loads while scrolling
        if buy.mode == "browse" and not C_AuctionHouse.HasFullBrowseResults() then C_AuctionHouse.RequestMoreBrowseResults() end
    end
    buy.empty = UI.Text(area, 13, "CENTER", UI.MUTED)
    buy.empty:SetPoint("TOP", 0, -80)
    buy.empty:SetWidth(460)
    buy.empty:SetWordWrap(true)
    buy.empty:SetText(L["Search for something or pick a category. Right-click adds favorites – they show up right away when you open the auction house."])

    -- single item
    local itemFrame = CreateFrame("Frame", nil, view)
    itemFrame:SetPoint("TOPLEFT", catPanel, "TOPRIGHT", 10, 0)
    itemFrame:SetPoint("BOTTOMRIGHT")
    buy.itemFrame = itemFrame
    local card = ItemHeader(itemFrame, item)
    item.list = AH.List(itemFrame, ItemColumns())
    item.list.onNearEnd = function()
        local key = buy.itemKey
        if buy.mode == "item" and key and not C_AuctionHouse.HasFullItemSearchResults(key) then
            C_AuctionHouse.RequestMoreItemSearchResults(key)
        end
    end
    item.list.header:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -8)
    item.list.header:SetPoint("RIGHT", -16, 0)
    item.list.area:SetPoint("BOTTOMRIGHT", -16, 44)
    item.empty = UI.Text(itemFrame, 13, "CENTER", UI.MUTED)
    item.empty:SetPoint("TOP", item.list.header, "BOTTOM", 0, -40)
    item.empty:SetText(L["No offers right now."])
    local bidLabel = UI.Text(itemFrame, 12, "LEFT", UI.MUTED)
    bidLabel:SetPoint("BOTTOMLEFT", 0, 8)
    bidLabel:SetText(L["Your bid"])
    item.bid = AH.MoneyInput(itemFrame, function() buy.bidTouched = true end)
    item.bid:SetPoint("LEFT", bidLabel, "RIGHT", 10, 0)
    item.bidButton = UI.Button(itemFrame, BID or L["Bid"], function()
        local selected = item.selected
        if not selected then return end
        local amount = item.bid:GetValue()
        if selected.buyoutAmount and amount >= selected.buyoutAmount then
            StaticPopup_Show("BUYOUT_AUCTION", nil, nil, { auctionID = selected.auctionID, buyout = selected.buyoutAmount })
            if AH.MarkPendingBuyout then AH.MarkPendingBuyout(selected, buy.itemKey) end
        elseif selected.minBid and amount < selected.minBid then
            UIErrorsFrame:AddExternalErrorMessage(AUCTION_HOUSE_BID_AMOUNT_IS_TOO_LOW or L["Bid is too low."])
        else
            StaticPopup_Show("BID_AUCTION", nil, nil, { auctionID = selected.auctionID, bid = amount })
        end
    end, 90)
    item.bidButton:SetHeight(30)
    item.bidButton:SetPoint("LEFT", item.bid, "RIGHT", 6, 0)
    item.bidButton:SetMotionScriptsWhileDisabled(true)
    item.buyButton = UI.Button(itemFrame, BUYOUT or L["Buyout"], function()
        local selected = item.selected
        if not (selected and selected.buyoutAmount) then return end
        StaticPopup_Show("BUYOUT_AUCTION", nil, nil, { auctionID = selected.auctionID, buyout = selected.buyoutAmount })
        if AH.MarkPendingBuyout then AH.MarkPendingBuyout(selected, buy.itemKey) end
    end, 200)
    item.buyButton:SetHeight(30)
    item.buyButton:SetPoint("BOTTOMRIGHT", -16, 0)
    item.buyButton:SetMotionScriptsWhileDisabled(true)

    -- commodities
    local comFrame = CreateFrame("Frame", nil, view)
    comFrame:SetPoint("TOPLEFT", catPanel, "TOPRIGHT", 10, 0)
    comFrame:SetPoint("BOTTOMRIGHT")
    buy.commodityFrame = comFrame
    local comTop = ItemHeader(comFrame, commodity)
    local ladderW = 250
    comTop:SetPoint("RIGHT", -(ladderW + 10), 0)
    commodity.ladder = AH.List(comFrame, {
        { title = L["Price / unit"], width = 130 }, { title = L["Qty"], width = 70, align = "RIGHT" }, { title = "" },
    })
    commodity.ladder.header:SetPoint("TOPRIGHT", -16, -38)
    commodity.ladder.header:SetWidth(ladderW - 16)
    commodity.ladder.area:SetPoint("BOTTOMRIGHT", -16, 0)
    commodity.ladder.onNearEnd = function()
        local itemID = buy.itemKey and buy.itemKey.itemID
        if buy.mode == "commodity" and itemID and not C_AuctionHouse.HasFullCommoditySearchResults(itemID) then
            C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
        end
    end
    commodity.empty = UI.Text(comFrame, 13, "CENTER", UI.MUTED)
    commodity.empty:SetPoint("TOP", commodity.ladder.header, "BOTTOM", 0, -40)
    commodity.empty:SetText(L["No offers right now."])
    local form = AH.Panel(comFrame)
    form:SetPoint("TOPLEFT", comTop, "BOTTOMLEFT", 0, -10)
    form:SetPoint("BOTTOMRIGHT", -(ladderW + 10), 0)
    local function Label(text, y)
        local label = UI.Text(form, 13, "LEFT", UI.MUTED)
        label:SetPoint("TOPLEFT", 16, y)
        label:SetText(text)
        return label
    end
    Label(L["Quantity"], -24)
    commodity.quantity = UI.EditBox(form, 30)
    commodity.quantity:SetNumeric(true)
    commodity.quantity:SetMaxLetters(6)
    commodity.quantity:SetWidth(90)
    commodity.quantity:SetPoint("TOPLEFT", 140, -16)
    ns.SetScript(commodity.quantity, "OnTextChanged", "OnTextChanged AuctionHouse.lua:1533", function() AH.RefreshCommodity() end)
    ns.SetScript(commodity.quantity, "OnEnterPressed", "OnEnterPressed AuctionHouse.lua:1534", function(self) self:ClearFocus() end)
    -- Step to the next full multiple (1 -> 20 -> 40), not +20 on top of the starting 1
    local function StepQuantity(step)
        commodity.quantity:SetText(tostring((math.floor(CommodityQuantity() / step) + 1) * step))
    end
    local add20 = UI.Button(form, "+20", function() StepQuantity(20) end, 54)
    add20:SetHeight(30)
    add20:SetPoint("LEFT", commodity.quantity, "RIGHT", 6, 0)
    local add100 = UI.Button(form, "+100", function() StepQuantity(100) end, 60)
    add100:SetHeight(30)
    add100:SetPoint("LEFT", add20, "RIGHT", 4, 0)
    Label(L["Price / unit"], -66)
    commodity.unit = UI.Text(form, 13, "LEFT")
    commodity.unit:SetPoint("TOPLEFT", 140, -66)
    Label(L["Total price"], -98)
    commodity.total = UI.Text(form, 14, "LEFT")
    ns.SetFont(commodity.total, 14, "", "bold")
    commodity.total:SetPoint("TOPLEFT", 140, -98)
    commodity.short = UI.Text(form, 12, "LEFT", { 0.9, 0.4, 0.3 })
    commodity.short:SetPoint("TOPLEFT", 16, -126)
    commodity.short:SetText(L["Not that many on offer."])
    local hintText = UI.Text(form, 12, "LEFT", UI.MUTED)
    hintText:SetPoint("TOPLEFT", 16, -150)
    hintText:SetPoint("RIGHT", -16, 0)
    hintText:SetWordWrap(true)
    hintText:SetText(L["The marked price steps on the right are what you buy. Click a step to buy everything up to that price."])
    commodity.buyButton = UI.Button(form, PURCHASE or L["Buy"], OpenCommodityDialog, 220)
    commodity.buyButton:SetHeight(32)
    commodity.buyButton:SetPoint("BOTTOM", 0, 16)
    commodity.buyButton:SetMotionScriptsWhileDisabled(true)
end

function AH.ShowBuyMode()
    if not buy.browseFrame then return end
    buy.browseFrame:SetShown(buy.mode == "browse")
    buy.itemFrame:SetShown(buy.mode == "item")
    buy.commodityFrame:SetShown(buy.mode == "commodity")
    if buy.mode ~= "commodity" then CloseDialog() end
end

-- Like Blizzard's filter button: a small X shows while a filter differs from the default and resets it
local function FiltersActive()
    return buy.usableOnly or buy.uncollectedOnly or (buy.hideQuality and next(buy.hideQuality) ~= nil)
        or (buy.minLevel or 0) > 0 or (buy.maxLevel or 0) > 0
end
function AH.UpdateFilterClear()
    if buy.filterClear then buy.filterClear:SetShown(FiltersActive() and true or false) end
end
function AH.ClearFilters()
    buy.usableOnly, buy.uncollectedOnly, buy.hideQuality = nil, nil, nil
    for _, box in ipairs(buy.levelBoxes or {}) do box:SetText("") end -- our own boxes (sets min/maxLevel to 0)
    buy.minLevel, buy.maxLevel = 0, 0
    ns.UI.CloseList()
    AH.UpdateFilterClear()
end

-- Filter menu: usable, uncollected, rarity (like Blizzard's filter; levels sit next to the search)
function AH.OpenFilter(owner)
    local items = {
        { value = "usable", label = (buy.usableOnly and (Tick() .. "  ") or "      ") .. (AUCTION_HOUSE_FILTER_USABLE_ONLY or L["Usable only"]) },
        { value = "uncollected", label = (buy.uncollectedOnly and (Tick() .. "  ") or "      ") .. (AUCTION_HOUSE_FILTER_UNCOLLECTED_ONLY or L["Uncollected only"]) },
    }
    local qualities = { { "PoorQuality", 0 }, { "CommonQuality", 1 }, { "UncommonQuality", 2 }, { "RareQuality", 3 }, { "EpicQuality", 4 }, { "LegendaryQuality", 5 } }
    for _, q in ipairs(qualities) do
        local hiddenQ = buy.hideQuality and buy.hideQuality[q[1]]
        local r, g, b = AH.QualityColor(q[2])
        items[#items + 1] = { value = q[1], label = (hiddenQ and "      " or (Tick() .. "  "))
            .. ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255) .. (_G["ITEM_QUALITY" .. q[2] .. "_DESC"] or q[1]) .. "|r" }
    end
    ns.UI.OpenList(owner, items, nil, function(value)
        if value == "usable" then buy.usableOnly = not buy.usableOnly
        elseif value == "uncollected" then buy.uncollectedOnly = not buy.uncollectedOnly
        else
            buy.hideQuality = buy.hideQuality or {}
            buy.hideQuality[value] = not buy.hideQuality[value] or nil
            if not next(buy.hideQuality) then buy.hideQuality = nil end
        end
        AH.UpdateFilterClear()
        ns.After("Timer AuctionHouse.lua:1612", 0, function() AH.OpenFilter(owner) end)
    end)
end

-- Window, tabs, opening ---------------------------------------------------------------------------

local TABS = {
    { key = "buy", icon = "Interface\\Icons\\INV_Misc_Coin_02", name = L["Buy"] },
    { key = "sell", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", name = L["Sell"] },
    { key = "owned", icon = "Interface\\Icons\\INV_Letter_15", name = L["My auctions"] },
    { key = "ledger", icon = "Interface\\Icons\\INV_Misc_Book_04", name = L["History"] },
}

function AH.SelectTab(key)
    AH.current = key
    for i, def in ipairs(TABS) do
        local on = def.key == key
        for _, edge in ipairs(tabs[i].active) do edge:SetShown(on) end
        tabs[i].icon:SetDesaturated(not on)
        tabs[i].icon:SetAlpha(on and 1 or 0.75)
    end
    for k, view in pairs(views) do view:SetShown(k == key) end
    window.npcTitle:SetText(L["Auction house"] .. "  ·  " .. (TABS[key == "buy" and 1 or key == "sell" and 2 or key == "owned" and 3 or 4].name))
    AH.SetFooter("")
    if key == "buy" then
        if buy.mode == "browse" then AH.RefreshResults() end
    elseif key == "sell" and AH.ShowSell then AH.ShowSell()
    elseif key == "owned" and AH.ShowOwned then AH.ShowOwned()
    elseif key == "ledger" and AH.ShowLedger then AH.ShowLedger()
    end
    ns.UI.CloseList()
end

local function CreateWindow()
    local UI = ns.UI
    window = ns.CreateNpcWindow("MeredanUIAuctionHouse", WIDTH, ns.NPC_HEIGHT, "auction")
    window.extraRight = TAB_STEP
    AH.window = window
    ns.WatchBlizzardFrame(window, function() return AuctionHouseFrame end)

    for i, def in ipairs(TABS) do
        local button = CreateFrame("Button", nil, window)
        button:SetSize(TAB_SIZE, TAB_SIZE)
        button:SetPoint("TOPLEFT", window, "TOPRIGHT", ns.SideTabX(), -(60 + (i - 1) * TAB_STEP))
        ns.AddSlotBackground(button)
        ns.AddItemFrame(button, nil, 2)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        ns.InsetItemIcon(button, button.icon, nil, 2)
        button.icon:SetTexture(def.icon)
        button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        button.active = ns.AddBorder(button, true, 2)
        for _, edge in ipairs(button.active) do edge:SetVertexColor(unpack(UI.ACCENT)) end
        ns.SetScript(button, "OnEnter", "OnEnter AuctionHouse.lua:1664", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(def.name, 1, 1, 1)
            GameTooltip:Show()
        end)
        ns.SetScript(button, "OnLeave", "OnLeave AuctionHouse.lua:1669", function() GameTooltip:Hide() end)
        ns.SetScript(button, "OnClick", "OnClick AuctionHouse.lua:1670", function()
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
            AH.SelectTab(def.key)
        end)
        tabs[i] = button
    end
    for _, def in ipairs(TABS) do
        local view = CreateFrame("Frame", nil, window)
        view:SetPoint("TOPLEFT", PAD, -TOP)
        view:SetPoint("BOTTOMRIGHT", -PAD, BOTTOM)
        view:Hide()
        views[def.key] = view
    end
    AH.views = views
    CreateBuyView(views.buy)
    if AH.CreateSellView then AH.CreateSellView(views.sell) end
    if AH.CreateOwnedView then AH.CreateOwnedView(views.owned) end
    if AH.CreateLedgerView then AH.CreateLedgerView(views.ledger) end

    footerText = UI.Text(window, 12, "LEFT", UI.MUTED)
    footerText:SetPoint("BOTTOMLEFT", PAD, 20)
    footerText:SetPoint("RIGHT", window, "RIGHT", -240, 0)
    AH.footerText = footerText
    goldText = UI.Text(window, 13, "RIGHT")
    goldText:SetPoint("BOTTOMRIGHT", -PAD, 20)
    AH.footerRight = CreateFrame("Frame", nil, window) -- space for view buttons (left of the gold)
    AH.footerRight:SetSize(1, 28)
    AH.footerRight:SetPoint("RIGHT", goldText, "LEFT", -12, 0)
    if AH.CreateScanButton then AH.CreateScanButton(views.buy) end

    ns.HookScript(window, "OnShow", "OnShow AuctionHouse.lua:1700", function()
        PlaySound(SOUNDKIT.AUCTION_WINDOW_OPEN or SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        goldText:SetText(GetMoneyString(GetMoney(), true))
        buy.mode = "browse"
        AH.ShowBuyMode()
        AH.SelectTab("buy")
        LayoutCategories()
        if C_AuctionHouse.HasFavorites() then
            buy.favorites = true
            AH.Search()
        else
            buy.results = {}
            AH.RefreshResults()
        end
        if ns.OpenBagWindow then ns.OpenBagWindow(window) end
    end)
    ns.HookScript(window, "OnHide", "OnHide AuctionHouse.lua:1716", function()
        PlaySound(SOUNDKIT.AUCTION_WINDOW_CLOSE or SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
        CloseDialog()
        ns.UI.CloseList()
        for _, popup in ipairs({ "BUYOUT_AUCTION", "BID_AUCTION", "CANCEL_AUCTION", "MEREDANUI_AH_POST_WARNING" }) do
            if StaticPopup_Visible(popup) then StaticPopup_Hide(popup) end
        end
        if ns.CloseBagWindow then ns.CloseBagWindow(window) end
        AH.ReleaseBlizzardItem()
        if ns.StillInteracting("Auctioneer", AuctionHouseFrame) then C_AuctionHouse.CloseAuctionHouse() end
    end)
end

function AH.UpdateGold()
    if goldText and window and window:IsShown() then goldText:SetText(GetMoneyString(GetMoney(), true)) end
end

-- Release the lock from Blizzard's parked sell frame (its OnHide, which normally does this, never runs).
-- Only if it really holds an item: ClearPostItem from our code resets Blizzard's edit boxes (SetText)
-- and item display in tainted execution. Since SetPostItem is routed to us, it normally holds none.
local function BlizzardHoldsItem(f)
    for _, key in ipairs({ "ItemSellFrame", "CommoditiesSellFrame", "WoWTokenSellFrame" }) do
        local sell = f[key]
        if sell and sell.GetItem and sell:GetItem() then return true end
    end
    return false
end
function AH.ReleaseBlizzardItem()
    local f = AuctionHouseFrame
    if f and f.ClearPostItem and BlizzardHoldsItem(f) then f:ClearPostItem() end
end

local function Park()
    -- park before the first show: then Blizzard's OnShow/OnHide never run (OnHide would close the AH)
    if AuctionHouseFrame and AuctionHouseFrame:GetParent() ~= hidden then
        AuctionHouseFrame:SetParent(hidden)
        -- Blizzard's post confirmation is tied to its own sell frame - we ask ourselves
        AuctionHouseFrame:UnregisterEvent("AUCTION_HOUSE_POST_WARNING")
        AuctionHouseFrame:UnregisterEvent("AUCTION_HOUSE_POST_ERROR")
        -- its browse list was never shown, so its scroll box has no view: a failed search (server
        -- busy) made it error in SetCustomError (#117). Our footer shows that failure instead.
        local results = AuctionHouseFrame.BrowseResultsFrame
        if results then results:UnregisterEvent("AUCTION_HOUSE_BROWSE_FAILURE") end
        -- Right-clicking bag items calls AuctionHouseFrame:SetPostItem. Blizzard's version locks the
        -- item in its (parked, never initialized) sell frame and errors on commodities (QueryItem:
        -- searchContext nil) - the item stays grayed out, can't be switched and the server rejects
        -- the post. So route it to us directly.
        AuctionHouseFrame.SetPostItem = function(_, itemLocation)
            if not (window and window:IsShown() and AH.SetSellItem) then return end
            if not (itemLocation and itemLocation:IsValid()) then return end
            AH.SelectTab("sell")
            AH.SetSellItem(itemLocation)
        end
    end
end

ns:On("PLAYER_LOGIN", "AuctionHouse.lua:1772", function()
    if not Enabled() then return end
    EventUtil.ContinueOnAddOnLoaded("Blizzard_AuctionHouseUI", Park)

    ns:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "AuctionHouse.lua:1776", function(_, kind)
        if kind ~= Enum.PlayerInteractionType.Auctioneer then return end
        if not window then CreateWindow() end
        AH.ClearUpgradeCache() -- weights or upgrade settings may have changed since
        Park()
        window:SetNpc("npc")
        window:Show()
    end)
    ns:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "AuctionHouse.lua:1784", function(_, kind)
        if kind == Enum.PlayerInteractionType.Auctioneer and window then window:Hide() end
    end)
    ns:On("AUCTION_HOUSE_CLOSED", "AuctionHouse.lua:1787", function() if window then window:Hide() end end)

    ns:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AuctionHouse.lua:1789", function()
        buy.results = C_AuctionHouse.GetBrowseResults() or {}
        AH.RefreshResults()
    end)
    ns:On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AuctionHouse.lua:1793", function(_, added)
        for _, result in ipairs(added or {}) do buy.results[#buy.results + 1] = result end
        AH.Coalesce("buyAdded", AH.RefreshResults)
    end)
    ns:On("AUCTION_HOUSE_BROWSE_FAILURE", "AuctionHouse.lua:1797", function()
        AH.SetFooter("|cffe65050" .. (ERR_AUCTION_DATABASE_ERROR or L["Search failed."]) .. "|r")
    end)
    -- item links for the upgrade column arrive later (AH.ResultLink)
    ns:On("GET_ITEM_INFO_RECEIVED", "AuctionHouse.lua:ItemInfo", function()
        if not (window and window:IsShown() and AH.current == "buy" and buy.mode == "browse") then return end
        AH.Coalesce("buyInfo", AH.RefreshResults)
    end)
    for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP" }) do
        ns:On(event, "AuctionHouse.lua:UpgradeCache", function() AH.ClearUpgradeCache() end)
    end
    ns:On("ITEM_KEY_ITEM_INFO_RECEIVED", "AuctionHouse.lua:1808", function()
        AH.Coalesce("buyInfo", function()
            if window and window:IsShown() and AH.current == "buy" then AH.RefreshResults() end
        end)
    end)
    ns:On("ITEM_SEARCH_RESULTS_UPDATED", "AuctionHouse.lua:1813", function(_, itemKey)
        if buy.mode == "item" then AH.RefreshItem() AH.SetFooter("") end
        if AH.OnSellResults then AH.OnSellResults(itemKey) end
    end)
    ns:On("ITEM_SEARCH_RESULTS_ADDED", "AuctionHouse.lua:1817", function(_, itemKey)
        if buy.mode == "item" then AH.RefreshItem() end
        if AH.OnSellResults then AH.OnSellResults(itemKey) end
    end)
    ns:On("COMMODITY_SEARCH_RESULTS_UPDATED", "AuctionHouse.lua:1821", function(_, itemID)
        if buy.mode == "commodity" then AH.RefreshCommodity() AH.SetFooter("") end
        if AH.OnSellResults then AH.OnSellResults(nil, itemID) end
    end)
    ns:On("COMMODITY_SEARCH_RESULTS_ADDED", "AuctionHouse.lua:1825", function(_, itemID)
        if buy.mode == "commodity" then AH.RefreshCommodity() end
        if AH.OnSellResults then AH.OnSellResults(nil, itemID) end
    end)
    ns:On("AUCTION_HOUSE_PURCHASE_COMPLETED", "AuctionHouse.lua:1829", function(_, auctionID)
        if AH.OnPurchaseCompleted then AH.OnPurchaseCompleted(auctionID) end
        if buy.mode == "item" and buy.itemKey then C_AuctionHouse.RefreshItemSearchResults(buy.itemKey) end
    end)
    -- developer log only (DevLog is never in a release): the last calls to the auction house go
    -- with each error, so a server error ("DatabaseError" came 4 times in a row) names its trigger
    local recentCalls = {}
    if DevLog then
        for _, name in ipairs({ "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "PostItem", "PostCommodity",
            "ConfirmPostItem", "ConfirmPostCommodity", "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase",
            "PlaceBid", "CancelAuction", "QueryOwnedAuctions", "QueryBids", "ReplicateItems",
            "RefreshItemSearchResults", "RefreshCommoditySearchResults" }) do
            if type(C_AuctionHouse[name]) == "function" then
                hooksecurefunc(C_AuctionHouse, name, function()
                    table.insert(recentCalls, 1, ("%s %s"):format(date("%H:%M:%S"), name))
                    recentCalls[6] = nil
                end)
            end
        end
    end
    ns:On("AUCTION_HOUSE_SHOW_ERROR", "AuctionHouse.lua:1849", function(_, err)
        if DevLog then DevLog("MeredanUI", "AH error " .. tostring(err) .. " after: " .. table.concat(recentCalls, ", ")) end
        local text = AuctionHouseUtil and AuctionHouseUtil.GetErrorText and AuctionHouseUtil.GetErrorText(err)
        if text then UIErrorsFrame:AddExternalErrorMessage(text) end
    end)
    ns:On("AUCTION_HOUSE_FAVORITES_UPDATED", "AuctionHouse.lua:1854", function()
        if buy.favorites and window and window:IsShown() and buy.mode == "browse" then AH.Search() end
    end)
    ns:On("PLAYER_MONEY", "AuctionHouse.lua:1857", function()
        AH.UpdateGold()
        if buy.mode == "commodity" then AH.RefreshCommodity() end
    end)
end)

-- Shopping list name dialogs (new list: data = item key to put in, or nil; rename: data = index)
local function PopupBox(popup) return popup.GetEditBox and popup:GetEditBox() or popup.editBox or popup.EditBox end
local function NameDialog(key, text, onName, onShow)
    StaticPopupDialogs[key] = {
        text = text, button1 = OKAY, button2 = CANCEL, hasEditBox = true, maxLetters = 32,
        OnShow = onShow,
        OnAccept = function(self, data)
            local box = PopupBox(self)
            local name = box and strtrim(box:GetText() or "")
            if name and name ~= "" then onName(name, data) end
        end,
        EditBoxOnEnterPressed = function(box)
            local popup = box:GetParent()
            StaticPopupDialogs[key].OnAccept(popup, popup.data)
            popup:Hide()
        end,
        EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
        timeout = 0, whileDead = true, hideOnEscape = true,
    }
end
NameDialog("MEREDANUI_AH_NEW_LIST", L["Name of the new list:"], function(name, itemKey)
    local lists = AH.Lists()
    lists[#lists + 1] = { name = name, items = itemKey and { itemKey } or {} }
    if AH.RefreshCategories then AH.RefreshCategories() end
end)
NameDialog("MEREDANUI_AH_RENAME_LIST", L["New name of the list:"], function(name, index)
    local list = AH.Lists()[index]
    if list then
        list.name = name
        if AH.RefreshCategories then AH.RefreshCategories() end
    end
end, function(self, index)
    local list = AH.Lists()[index]
    local box = PopupBox(self)
    if list and box then
        box:SetText(list.name)
        box:HighlightText()
    end
end)
