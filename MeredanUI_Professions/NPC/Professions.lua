-- Professions window (WoW Forever): replaces Blizzard's ProfessionsFrame. Recipe page (list, details,
-- craft) plus an overview page (key K without an open profession) with profession cards, rank bars,
-- secure spell buttons and unlearn. Side tabs on the right: overview and each profession.
-- ProfessionsFrame is parked invisibly on load. K and the micro button open our window via override
-- binding; Blizzard's frame is never shown/hidden from code (HideUIPanel taints). Recipes come from
-- C_TradeSkillUI (not protected); switching professions uses OpenTradeSkill(skillLine).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Professions") -- module MeredanUI_Professions
local L = ns.L

local WIDTH, PAD = 820, 18
local LIST_W = 340
local ROW_H, ROW_GAP, HEADER_H = 40, 4, 26
local MAT_H, MAT_GAP = 46, 6 -- two text lines with air, like the queue rows
local BANNER_H = 110
local SKILL_BLUE = { 0.15, 0.45, 1 }
local DIFFICULTY = { -- Enum.TradeskillRelativeDifficulty: Optimal, Medium, Easy, Trivial
    [0] = { 1, 0.5, 0.25 }, [1] = { 1, 1, 0 }, [2] = { 0.25, 0.75, 0.25 }, [3] = { 0.5, 0.5, 0.5 },
}
-- "132 / 150", with a skill bonus from gear or buffs like Blizzard: "132 (+2) / 150"
local function RankText(rank, maxRank, bonus)
    if bonus and bonus > 0 then return rank .. " |cff40ff40(+" .. bonus .. ")|r / " .. maxRank end
    return rank .. " / " .. maxRank
end

local DIFFICULTY_HINT = { [0] = "Sure skill point", [1] = "Usually a skill point", [2] = "Rarely a skill point", [3] = "No skill point" }

-- Blizzard's skill-up arrows (as in the original frame): orange 3, yellow 2, green 1
local SKILL_ATLAS = { [0] = "Professions-Icon-Skill-High", [1] = "Professions-Icon-Skill-Medium", [2] = "Professions-Icon-Skill-Low" }

-- Status of the missing reagents (#53), flat icons right in the recipe row
local STATUS_ICONS = {
    { key = "intermediate", icon = "Crafting", color = { 0.62, 0.71, 0.91 } },
    { key = "buy", icon = "Gold", color = { 0.9, 0.76, 0.36 } },
    { key = "alt", icon = "Friends", color = { 0.79, 0.63, 0.91 } },
}
local PROFIT_COLOR, LOSS_COLOR = { 0.56, 0.8, 0.71 }, { 0.83, 0.42, 0.35 }
local StatusTooltip -- below

-- Rank bar: flat 1 px mUI frame and our font around Blizzard's fill from ProfessionsRankBarTemplate
-- (per-profession flipbook, short animation, flare at the tip). Only fill and flare are kept; the
-- template's border, background and text are hidden.
local function CreateRankBar(parent, width, height)
    local UI = ns.UI
    height = height or 16
    if not C_AddOns.IsAddOnLoaded("Blizzard_ProfessionsTemplates") then C_AddOns.LoadAddOn("Blizzard_ProfessionsTemplates") end
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width or 200, height)
    UI.Groove(holder)
    local ok, bar = pcall(CreateFrame, "Frame", nil, holder, "ProfessionsRankBarTemplate")
    if ok and bar then
        bar.ownerManagesEvents = true -- we call Update ourselves
        bar:SetAllPoints(holder)
        bar:SetFrameStrata(holder:GetFrameStrata())
        bar:SetFrameLevel(holder:GetFrameLevel() + 1)
        bar.Border:SetAlpha(0)
        bar.Background:SetAlpha(0)
        bar.Rank:Hide()
        if bar.ExpansionDropdownButton then bar.ExpansionDropdownButton:Hide() end
        -- Blizzard's mask is made for its 18 px bar and only lets a sliver through at our size. Instead,
        -- fill and flare go into a clipping frame whose width follows the mask width (keeping the
        -- smooth progress animation).
        local clip = CreateFrame("Frame", nil, holder)
        clip:SetPoint("TOPLEFT", 1, -1)
        clip:SetPoint("BOTTOMLEFT", 1, 1)
        clip:SetWidth(0.01)
        clip:SetClipsChildren(true)
        clip:SetFrameLevel(holder:GetFrameLevel() + 2)
        local inner = CreateFrame("Frame", nil, clip)
        -- The fill has slightly rounded corners: make it 2 px larger than the clip so the rounding
        -- gets cut off
        inner:SetPoint("TOPLEFT", holder, "TOPLEFT", -1, 1)
        inner:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 1, -1)
        for _, texture in ipairs({ bar.Fill, bar.Flare }) do
            if texture.RemoveMaskTexture then texture:RemoveMaskTexture(bar.Mask) end
            texture:SetParent(inner)
        end
        bar.Fill:ClearAllPoints()
        bar.Fill:SetAllPoints(inner)
        bar.Flare:ClearAllPoints()
        bar.Flare:SetPoint("RIGHT", clip, "RIGHT", 0, 0)
        bar.Flare:SetHeight(height - 2)
        bar.Mask:Hide()
        bar.overrideMaskRightOffset = -2 -- inner edge of our frame
        ns.Hook("Hook Professions.lua:86", bar.Mask, "SetWidth", function(_, w) clip:SetWidth(math.max(w or 0, 0.01)) end)
        holder.bar = bar
    else
        holder.fill = holder:CreateTexture(nil, "ARTWORK")
        holder.fill:SetPoint("TOPLEFT", 1, -1)
        holder.fill:SetPoint("BOTTOMLEFT", 1, 1)
        holder.fill:SetColorTexture(unpack(SKILL_BLUE))
    end
    -- Text above the fill
    local overlay = CreateFrame("Frame", nil, holder)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(holder:GetFrameLevel() + 5)
    holder.text = UI.Text(overlay, height >= 16 and 11 or 10, "CENTER")
    holder.text:SetPoint("CENTER")
    holder.text:SetShadowOffset(1, -1)

    local function Apply(self, force)
        local data = self.data
        if not data then return end
        if self.bar then
            if force then self.bar.ratio = nil end
            if not pcall(self.bar.Update, self.bar, data) then self.bar:Hide() end
        elseif self.fill then
            local ratio = data.maxSkillLevel > 0 and math.min(data.skillLevel / data.maxSkillLevel, 1) or 0
            self.fill:SetShown(ratio > 0)
            self.fill:SetWidth(math.max(self:GetWidth() - 2, 1) * math.max(ratio, 0.001))
        end
    end
    function holder:SetBarWidth(w) self:SetWidth(w) end
    -- info = { name, rank, maxRank, skillLine }
    function holder:SetProfession(info)
        local professionInfo = info.skillLine and C_TradeSkillUI.GetProfessionInfoBySkillLineID
            and C_TradeSkillUI.GetProfessionInfoBySkillLineID(info.skillLine) or nil
        local data = professionInfo and CopyTable(professionInfo) or {}
        data.professionName = info.name or data.professionName or ""
        data.skillLevel = info.rank or data.skillLevel or 0
        data.maxSkillLevel = info.maxRank or data.maxSkillLevel or 0
        data.skillModifier = data.skillModifier or 0
        data.profession = data.profession or info.skillLine
        self.data = data
        self.text:SetText(RankText(data.skillLevel, data.maxSkillLevel, info.modifier))
        Apply(self)
    end
    -- New width: recompute the mask
    ns.SetScript(holder, "OnSizeChanged", "OnSizeChanged Professions.lua:130", function(self) Apply(self, true) end)
    return holder
end

-- Compare with equipped gear like Blizzard (shift or "always compare")
local function ShowCompare(tooltip)
    if IsModifiedClick("COMPAREITEMS") or C_CVar.GetCVarBool("alwaysCompareItems") then
        if GameTooltip_ShowCompareItem then GameTooltip_ShowCompareItem(tooltip) end
    elseif GameTooltip_HideShoppingTooltips then
        GameTooltip_HideShoppingTooltips(tooltip)
    end
end

local hidden = CreateFrame("Frame")
hidden:Hide()

local window, tabs = nil, {}
local mode                 -- "overview" or "recipes" (profit and queue are docks beside it)
local tradeOpen            -- Blizzard has a profession open (TRADE_SKILL_SHOW ... CLOSE)
local keepWindow           -- recipes -> overview switch: closing the trade skill must not close the window
local selectedID, amount = nil, 1
local recipe, overview = {}, {}
local rows, headers, collapsed = {}, {}, {}
-- "Something's missing" starts folded: it is the long tail
local function IsCollapsed(key)
    if collapsed[key] == nil then return key == "__missing" end
    return collapsed[key]
end
local pendingRefresh

local function Enabled()
    return ns.IS_FOREVER and ns.ModuleOn("professionWindow") and C_TradeSkillUI
end

local function Has(name) return C_TradeSkillUI[name] ~= nil end

-- Character professions -------------------------------------------------------------------------

-- Primary and secondary professions in display order; spellID is the spell that opens the recipe
-- window, if any (fishing has none). Forever returns two more indices after cooking (e.g. the
-- rogue's Poisons, as in Blizzard's Camelot ProfessionsFrame); they only get an entry when learned.
local EXTRA_SLOTS = { 6, 7 }
local function Professions()
    local prof1, prof2, faid, fish, cook, extra1, extra2 = GetProfessions()
    local list = {}
    local function Add(index, primary, slot)
        local entry = { primary = primary, slot = slot }
        if index then
            local name, texture, rank, maxRank, numSpells, spellOffset, skillLine, rankModifier = GetProfessionInfo(index)
            entry.name, entry.icon, entry.rank, entry.maxRank = name, texture, rank or 0, maxRank or 0
            entry.numSpells, entry.spellOffset, entry.skillLine, entry.modifier = numSpells or 0, spellOffset or 0, skillLine, rankModifier
            local info = C_TradeSkillUI.GetProfessionInfoBySkillLineID and C_TradeSkillUI.GetProfessionInfoBySkillLineID(skillLine)
            if info and info.maxSkillLevel and info.maxSkillLevel > 0 then
                entry.rank, entry.maxRank = info.skillLevel, info.maxSkillLevel
            end
            -- Has recipes if any of its spells opens the crafting UI (skinning lists "Skinning" and the
            -- recipe spell - not always the first)
            entry.hasRecipes = false
            for i = 1, numSpells or 0 do
                local item = C_SpellBook.GetSpellBookItemInfo(spellOffset + i, Enum.SpellBookSpellBank.Player)
                if item and item.spellID and C_TradeSkillUI.CanTradeSkillShowCraftingUI
                    and C_TradeSkillUI.CanTradeSkillShowCraftingUI(item.spellID) then
                    entry.hasRecipes, entry.spellID = true, item.spellID
                end
            end
        end
        list[#list + 1] = entry
    end
    Add(prof1, true, 1)
    Add(prof2, true, 2)
    Add(cook, false, 3)
    Add(fish, false, 4)
    Add(faid, false, 5)
    if extra1 then Add(extra1, false, 6) end
    if extra2 then Add(extra2, false, 7) end
    return list
end

local function RankName(maxRank)
    local key = ns.PROFESSION_RANK_NAMES and ns.PROFESSION_RANK_NAMES[maxRank]
    return key and L[key] or ""
end

local function OpenProfession(entry)
    if not (entry and entry.skillLine and entry.hasRecipes) then return end
    C_TradeSkillUI.OpenTradeSkill(entry.skillLine)
end

-- Recipe data -----------------------------------------------------------------------------------

local function CurrentProfession()
    local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    if not info or (info.professionID or 0) == 0 then return end
    local rank, maxRank = info.skillLevel or 0, info.maxSkillLevel or 0
    local entryIcon, skillLine, bonus
    for _, entry in ipairs(Professions()) do
        if entry.name == info.professionName or entry.skillLine == info.profession then
            entryIcon, skillLine, bonus = entry.icon, entry.skillLine, entry.modifier
            if maxRank == 0 then rank, maxRank = entry.rank, entry.maxRank end -- Forever sometimes returns 0/0
        end
    end
    return { name = info.professionName or "", rank = rank, maxRank = maxRank, icon = entryIcon, skillLine = skillLine, modifier = bonus }
end

local function CategoryName(id)
    local info = id and C_TradeSkillUI.GetCategoryInfo(id)
    if not info then return "", 0 end
    -- Category directly above the recipe, as Blizzard shows it
    return info.name or "", info.uiOrder or 0
end

-- Sort modes (#53): Blizzard's categories, by skill-up chance, by profit
local SKILL_GROUPS = { [0] = "Sure skill point", [1] = "Usually a skill point", [2] = "Rarely a skill point", [3] = "No skill point" }

-- "available": what you can make right now first (#53 rework)
local AVAILABLE_GROUPS = { [0] = "From your bags", [1] = "With bank or alts", [2] = "Something's missing" }
local AVAILABLE_KEYS = { [0] = "__bags", [1] = "__stock", [2] = "__missing" }

-- At the top of its rank (e.g. 150/150) the game says no recipe can skill up, though the colours still
-- show the chance after training: then the colours decide, and a hint says to visit a trainer
local skillCapped = false

local function GroupOf(entry, mode)
    local info = entry.info
    if mode == "available" then
        local bucket = entry.count > 0 and 0 or ((entry.stock or 0) > 0 and 1 or 2)
        return L[AVAILABLE_GROUPS[bucket]], bucket, AVAILABLE_KEYS[bucket]
    elseif mode == "skill" then
        local bucket = (info.canSkillUp == false and not skillCapped) and 3 or (info.relativeDifficulty or 3)
        return L[SKILL_GROUPS[bucket]], bucket
    elseif mode == "profit" then
        if entry.profit and entry.profit > 0 then return L["With profit"], 0 end
        if entry.profit then return L["No profit"], 1 end
        return L["No auction price"], 2
    end
    return CategoryName(info.categoryID)
end

local function Recipes()
    local groups, order, favorites = {}, {}, {}
    local total, makeable, profitable = 0, 0, 0
    local mode = ns.db.professionSort or "available"
    local craft = ns.db.professionCraftInfo ~= false and ns.Craft or nil
    if mode == "available" and not craft then mode = "category" end -- needs the bank/alt counts
    if craft or (ns.CraftQueue and ns.CraftQueue.Enabled()) then
        -- index over all learned recipes (not only the filtered ones): intermediates count even
        -- when a search hides them
        -- (and they go into the recipe book for the shared queue, #60)
        local all = Has("GetAllRecipeIDs") and C_TradeSkillUI.GetAllRecipeIDs() or C_TradeSkillUI.GetFilteredRecipeIDs()
        local profession = CurrentProfession()
        ns.Craft.BeginPass(all, profession and profession.skillLine)
    end
    local current = CurrentProfession()
    skillCapped = current ~= nil and current.maxRank > 0 and current.rank >= current.maxRank
    for _, id in ipairs(C_TradeSkillUI.GetFilteredRecipeIDs() or {}) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        if info and info.learned and not info.isDummyRecipe then
            local count = Has("GetCraftableCount") and C_TradeSkillUI.GetCraftableCount(id) or 0
            local entry = { id = id, info = info, count = count or 0 }
            if craft and not info.isGatheringRecipe then
                entry.profit = craft.Profit(id)
                if entry.count == 0 then entry.status = craft.Status(id) end
                local _, stock, vendor = craft.Counts(id, entry.count)
                entry.stock, entry.vendor = stock, vendor
                if entry.profit and entry.profit > 0 then profitable = profitable + 1 end
            end
            total = total + 1
            if entry.count > 0 then makeable = makeable + 1 end
            if info.favorite then favorites[#favorites + 1] = entry end
            local name, uiOrder, key = GroupOf(entry, mode)
            if not groups[name] then
                groups[name] = { name = name, order = uiOrder, entries = {}, key = key, bucket = mode == "available" and uiOrder or nil }
                order[#order + 1] = groups[name]
            end
            table.insert(groups[name].entries, entry)
        end
    end
    table.sort(order, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.name < b.name
    end)
    if mode == "profit" then
        for _, group in ipairs(order) do
            table.sort(group.entries, function(a, b) return (a.profit or -1e12) > (b.profit or -1e12) end)
        end
    elseif mode == "available" then -- best skill-up chance first, then by name
        local function Chance(e) return (e.info.canSkillUp == false and not skillCapped) and 3 or (e.info.relativeDifficulty or 3) end
        for _, group in ipairs(order) do
            table.sort(group.entries, function(a, b)
                local ca, cb = Chance(a), Chance(b)
                if ca ~= cb then return ca < cb end
                return (a.info.name or "") < (b.info.name or "")
            end)
        end
    end
    if #favorites > 0 then table.insert(order, 1, { name = L["Favorites"], entries = favorites, favorites = true }) end
    return order, total, makeable, profitable
end

-- Item name, or nil while the client doesn't know the item yet. Like Blizzard's reagent slots
-- (Blizzard_ProfessionsRecipeReagentSlot): Item:ContinueOnItemLoad loads it and calls back, then the
-- window refreshes (BUG-004, a reagent without a name until the recipe was clicked again).
local OnItemLoaded -- debounced window refresh, set when the window is built
local loading = {}  -- itemID -> true while a callback is pending (one per item)
local function KnownName(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if not name and not loading[itemID] and Item and Item.CreateFromItemID then
        loading[itemID] = true
        Item:CreateFromItemID(itemID):ContinueOnItemLoad(function()
            loading[itemID] = nil
            if OnItemLoaded then OnItemLoaded() end
        end)
    end
    return name
end

local function Reagents(id)
    local list = {}
    local schematic = C_TradeSkillUI.GetRecipeSchematic(id, false)
    for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
        local reagent = slot.reagents and slot.reagents[1]
        local basic = not Enum.CraftingReagentType or slot.reagentType == Enum.CraftingReagentType.Basic
        if reagent and reagent.itemID and basic and slot.required ~= false then
            local itemID = reagent.itemID
            list[#list + 1] = { itemID = itemID, need = slot.quantityRequired or 1,
                have = C_Item.GetItemCount(itemID, false) or 0, -- bags only
                name = KnownName(itemID), icon = C_Item.GetItemIconByID(itemID) }
        end
    end
    return list
end

-- Recipe list -----------------------------------------------------------------------------------

-- Hover on a status icon: what it means, then one line per missing reagent. "On an alt or in your
-- bank" lists every character holding it, like the item tooltip (class colour, "68 (Bank 54)").
local STATUS_TITLE = { alt = "On an alt or in your bank", intermediate = "Craftable here", buy = "Sold by vendors" }
StatusTooltip = function(flag)
    local entry = flag:GetParent().entry
    local craft = ns.Craft
    local spec
    for _, s in ipairs(STATUS_ICONS) do if s.key == flag.key then spec = s end end
    if not (entry and craft and spec) then return end
    GameTooltip:SetOwner(flag, "ANCHOR_RIGHT")
    GameTooltip:SetText(L[STATUS_TITLE[flag.key]], spec.color[1], spec.color[2], spec.color[3])
    for _, r in ipairs(craft.Reagents(entry.id)) do
        local missing = r.need - r.have
        if missing > 0 then
            local name = KnownName(r.itemID) or ("#" .. r.itemID)
            local parts = {}
            if flag.key == "alt" then
                local holders = craft.Holders(r.itemID)
                if #holders > 0 then
                    GameTooltip:AddDoubleLine(name, L["%d missing"]:format(missing), 1, 1, 1, 0.6, 0.6, 0.6)
                    for _, h in ipairs(holders) do
                        local color = h.class and RAID_CLASS_COLORS[h.class]
                        GameTooltip:AddDoubleLine("   " .. (color and color:WrapTextInColorCode(h.name) or h.name),
                            h.sum .. h.detail, 1, 1, 1, 1, 1, 1)
                    end
                end
            elseif flag.key == "intermediate" then
                if craft.RecipeFor(r.itemID) then parts[#parts + 1] = L["%d missing"]:format(missing) end
            elseif flag.key == "buy" and craft.IsVendorItem(r.itemID) then
                local price = craft.VendorPrice(r.itemID)
                parts[#parts + 1] = price and L["%d missing · %s each"]:format(missing, craft.Short(price)) or L["%d missing"]:format(missing)
            end
            if #parts > 0 then GameTooltip:AddDoubleLine(name, table.concat(parts, " · "), 1, 1, 1, 0.6, 0.6, 0.6) end
        end
    end
    GameTooltip:Show()
end

local function Row(i)
    if rows[i] then return rows[i] end
    local UI = ns.UI
    local row = CreateFrame("Button", nil, recipe.list.child)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    UI.Card(row)
    row.tint = UI.CardTint(row)
    row.strip = row:CreateTexture(nil, "OVERLAY")
    row.strip:SetPoint("TOPLEFT")
    row.strip:SetPoint("BOTTOMLEFT")
    row.strip:SetWidth(2)
    row.strip:SetColorTexture(unpack(UI.ACCENT))
    local holder = CreateFrame("Frame", nil, row)
    holder:SetSize(28, 28)
    holder:SetPoint("LEFT", 6, 0)
    ns.AddItemFrame(holder, nil, 2)
    row.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, row.icon, nil, 2)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- right edge: profit, then craftable count or the status of the missing reagents (#53)
    row.profit = UI.Text(row, 11, "RIGHT")
    row.profit:SetPoint("RIGHT", -8, 0)
    row.profit:SetWidth(76)
    row.count = UI.Text(row, 12, "RIGHT", UI.MUTED)
    row.count:SetPoint("RIGHT", row.profit, "LEFT", -6, 0)
    -- status icons: small frames so they can explain themselves on hover
    row.flags = {}
    for i, spec in ipairs(STATUS_ICONS) do
        local flag = CreateFrame("Frame", nil, row)
        flag:SetSize(15, 15)
        flag.tex = UI.Icon(flag, spec.icon, 13, spec.color)
        flag.tex:SetPoint("CENTER")
        flag.key = spec.key
        flag:SetMouseMotionEnabled(true)
        flag:SetMouseClickEnabled(false) -- clicks still select the recipe row
        ns.SetScript(flag, "OnEnter", "OnEnter Professions.lua:438", StatusTooltip)
        ns.SetScript(flag, "OnLeave", "OnLeave Professions.lua:439", function() GameTooltip:Hide() end)
        row.flags[i] = flag
    end
    row.star = UI.Icon(row, "Star", 12, { 1, 0.82, 0 })
    row.star:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
    row.skill = row:CreateTexture(nil, "ARTWORK")
    row.skill:SetSize(14, 14)
    row.skill:SetPoint("LEFT", holder, "RIGHT", 8, 0)
    row.holder = holder
    row.name = UI.Text(row, 12, "LEFT")
    row.name:SetPoint("LEFT", holder, "RIGHT", 10, 0)
    row.name:SetPoint("RIGHT", row.star, "LEFT", -6, 0)
    row.name:SetWordWrap(false)
    ns.SetScript(row, "OnEnter", "OnEnter Professions.lua:452", function(self) ns.UI.CardTintState(self.tint, self.selected, true) end)
    ns.SetScript(row, "OnLeave", "OnLeave Professions.lua:453", function(self) ns.UI.CardTintState(self.tint, self.selected, false) end)
    ns.SetScript(row, "OnClick", "OnClick Professions.lua:454", function(self, button)
        local id = self.entry and self.entry.id
        if not id then return end
        if IsModifiedClick("CHATLINK") then
            local link = C_TradeSkillUI.GetRecipeLink(id)
            if link and ChatFrameUtil and ChatFrameUtil.InsertLink then ChatFrameUtil.InsertLink(link) end
            return
        end
        if button == "RightButton" then -- toggle favorite
            C_TradeSkillUI.SetRecipeFavorite(id, not self.entry.info.favorite)
            return
        end
        selectedID, amount = id, 1
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        window.Refresh()
    end)
    rows[i] = row
    return row
end

local function Header(i)
    if headers[i] then return headers[i] end
    local UI = ns.UI
    local header = CreateFrame("Button", nil, recipe.list.child)
    header:SetHeight(HEADER_H)
    header.text = UI.Heading(header, 12, "LEFT")
    header.text:SetPoint("LEFT", 8, 0)
    header.sign = UI.Text(header, 14, "RIGHT", UI.MUTED)
    header.sign:SetPoint("RIGHT", -8, 0)
    ns.SetScript(header, "OnClick", "OnClick Professions.lua:483", function(self)
        collapsed[self.key] = not IsCollapsed(self.key)
        window.Refresh()
    end)
    headers[i] = header
    return header
end

-- Details ---------------------------------------------------------------------------------------

local ART_INSET = 12
-- Blizzard's card art has its own frame edge: cut it off (ART_INSET image pixels), then cover-fit
-- the rest into the parent. Shared with the trainer banner (NPC/Trainer.lua).
local function FillArt(tex, atlas)
    local info = atlas and C_Texture.GetAtlasInfo(atlas)
    local w, h = tex:GetParent():GetSize()
    if not info or not info.file or w <= 0 or h <= 0 then
        if atlas then tex:SetAtlas(atlas) end
        return
    end
    local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local du, dv = (r - l) / info.width, (b - t) / info.height -- tex coords per image pixel
    l, r, t, b = l + ART_INSET * du, r - ART_INSET * du, t + ART_INSET * dv, b - ART_INSET * dv
    local artW, artH = info.width - 2 * ART_INSET, info.height - 2 * ART_INSET
    if artW / artH > w / h then -- image wider than card: crop left/right
        local cut = (artW - artH * w / h) / 2 * du
        l, r = l + cut, r - cut
    else                         -- image taller: crop top/bottom
        local cut = (artH - artW * h / w) / 2 * dv
        t, b = t + cut, b - cut
    end
    tex:SetTexture(info.file)
    tex:SetTexCoord(l, r, t, b)
end

ns.FillProfessionArt = FillArt

local function Banner(name)
    local atlas = ns.ProfessionBannerAtlas and ns.ProfessionBannerAtlas(name)
    local art = recipe.banner.art
    art:SetShown(atlas ~= nil)
    if atlas then FillArt(art, atlas) end -- without the art's own edge: only our line below the banner
end

-- Where a missing reagent can come from, as small icons with numbers (the names are in the item
-- tooltip): bank, alts (all together), craftable here, vendor, auction. Same icons as the recipe list.
local SOURCE_ICONS = {
    bank = { icon = "Bag", color = { 0.79, 0.78, 0.75 } },
    alt = { icon = "Friends", color = { 0.79, 0.63, 0.91 } },
    craft = { icon = "Crafting", color = { 0.62, 0.71, 0.91 } },
    vendor = { icon = "Gold", color = { 0.9, 0.76, 0.36 } },
}

local function SourceParts(itemID, withCraft)
    local parts = {}
    local craft = ns.Craft
    if not craft then return parts end
    local bags = C_Item.GetItemCount(itemID, false) or 0
    local bank = (C_Item.GetItemCount(itemID, true) or bags) - bags
    if bank > 0 then parts[#parts + 1] = { icon = "bank", text = bank } end
    local alts = 0
    for _, alt in ipairs(craft.AltList(itemID)) do alts = alts + alt.count end
    if alts > 0 then parts[#parts + 1] = { icon = "alt", text = alts } end
    if withCraft and craft.RecipeFor(itemID) then parts[#parts + 1] = { icon = "craft" } end
    local vendor = craft.VendorPrice(itemID)
    if vendor then parts[#parts + 1] = { icon = "vendor", text = craft.Short(vendor) }
    elseif craft.IsVendorItem(itemID) then parts[#parts + 1] = { icon = "vendor" } end
    local ah = craft.AHPrice(itemID)
    if ah then parts[#parts + 1] = { text = L["AH %s"]:format(craft.Short(ah)) } end
    return parts
end

-- one line of icon + number pairs; real textures anchored LEFT/RIGHT, so they sit centred on the text
local function SourceRow(parent)
    local UI = ns.UI
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(12)
    row.segs = {}
    function row:SetParts(parts)
        local prev
        for i, part in ipairs(parts) do
            local seg = self.segs[i]
            if not seg then
                seg = { icon = UI.Icon(self, "Bag", 11), text = UI.Text(self, 10, "LEFT", UI.MUTED) }
                seg.text:SetWordWrap(false)
                self.segs[i] = seg
            end
            local spec = part.icon and SOURCE_ICONS[part.icon]
            seg.icon:SetShown(spec ~= nil)
            seg.icon:ClearAllPoints()
            seg.text:ClearAllPoints()
            local first = spec and seg.icon or seg.text
            if prev then first:SetPoint("LEFT", prev, "RIGHT", 10, 0) else first:SetPoint("LEFT", self, "LEFT", 0, 0) end
            if spec then
                ns.SetIcon(seg.icon, spec.icon)
                seg.icon:SetVertexColor(unpack(spec.color))
                seg.text:SetPoint("LEFT", seg.icon, "RIGHT", 3, 0)
            end
            seg.text:SetText(part.text or "")
            seg.text:SetTextColor(unpack(part.icon == "alt" and spec.color or UI.MUTED))
            seg.text:Show()
            prev = (part.text and part.text ~= "") and seg.text or seg.icon
        end
        for i = #parts + 1, #self.segs do
            self.segs[i].icon:Hide()
            self.segs[i].text:Hide()
        end
    end
    return row
end

local function MatCard(i)
    if recipe.mats[i] then return recipe.mats[i] end
    local UI = ns.UI
    local card = CreateFrame("Button", nil, recipe.body.child)
    card:SetHeight(MAT_H)
    UI.Card(card)
    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(30, 30)
    holder:SetPoint("LEFT", 6, 0)
    ns.AddItemFrame(holder, nil, 2)
    card.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, card.icon, nil, 2)
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.count = UI.Text(card, 12, "RIGHT")
    card.count:SetPoint("RIGHT", -8, 0)
    card.name = UI.Text(card, 12, "LEFT")
    card.name:SetWordWrap(false)
    card.holder = holder
    -- where the missing part can come from (#53): bank, alt, crafting, vendor, auction
    card.sources = SourceRow(card)
    card.sources:SetPoint("TOPLEFT", holder, "RIGHT", 10, -4)
    card.sources:SetPoint("RIGHT", -8, 0)
    -- two lines with a source, else name and count centred
    function card:SetTwoLines(two)
        self.name:ClearAllPoints()
        self.count:ClearAllPoints()
        if two then
            self.name:SetPoint("BOTTOMLEFT", self.holder, "RIGHT", 10, 3)
            self.count:SetPoint("BOTTOMRIGHT", self, "RIGHT", -8, 3)
        else
            self.name:SetPoint("LEFT", self.holder, "RIGHT", 10, 0)
            self.count:SetPoint("RIGHT", -8, 0)
        end
        self.name:SetPoint("RIGHT", self.count, "LEFT", -6, 0)
    end
    ns.SetScript(card, "OnEnter", "OnEnter Professions.lua:629", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    ns.SetScript(card, "OnLeave", "OnLeave Professions.lua:635", function() GameTooltip:Hide() end)
    ns.SetScript(card, "OnClick", "OnClick Professions.lua:636", function(self)
        if self.itemID and IsModifiedClick() then
            local _, link = C_Item.GetItemInfo(self.itemID)
            HandleModifiedItemClick(link)
        end
    end)
    recipe.mats[i] = card
    return card
end

-- Where a missing reagent can come from, cheapest first: bank, crafting here, vendor, auction, alt
local function CraftInfo() return ns.db.professionCraftInfo ~= false and ns.Craft or nil end

-- Queue all (#172): bags first; nothing there -> bags and bank; still nothing -> also buying what
-- vendors sell (only if at least one reagent isn't sold, else there is no limit to count)
local function QueueAllCount(id, bags)
    if bags > 0 then return bags, "bags" end
    local own, withVendor, any = math.huge, math.huge, false
    for _, r in ipairs(ns.Craft.Reagents(id)) do
        any = true
        local n = math.floor((r.have + r.bank) / math.max(r.need, 1))
        own = math.min(own, n)
        if not ns.Craft.IsVendorItem(r.itemID) then withVendor = math.min(withVendor, n) end
    end
    if not any then return 0 end
    if own > 0 then return own, "bank" end
    if withVendor > 0 and withVendor ~= math.huge then return withVendor, "vendor" end
    return 0
end

local function UpdateDetail(entry)
    local UI = ns.UI
    local d = recipe
    d.detail:SetShown(entry ~= nil)
    d.empty:SetShown(entry == nil)
    if not entry then return end
    local id, info = entry.id, entry.info
    local output = Has("GetRecipeOutputItemData") and C_TradeSkillUI.GetRecipeOutputItemData(id) or nil
    d.icon:SetTexture((output and output.icon) or info.icon)
    local schematic = C_TradeSkillUI.GetRecipeSchematic(id, false)
    local low = schematic and schematic.quantityMin or 1
    local high = math.max(low, schematic and schematic.quantityMax or low)
    -- like Blizzard: for gathering and salvage the numbers are a cost, not what comes out
    local types = Enum.TradeskillRecipeType
    if info.isGatheringRecipe or (schematic and types and (schematic.recipeType == types.Salvage or schematic.recipeType == types.Gathering)) then
        low, high = 1, 1
    end
    d.made:SetText(high > 1 and (low == high and low or (low .. "-" .. high)) or "")
    d.iconButton.link = output and output.hyperlink
    d.name:SetText(info.name or "")
    local color = DIFFICULTY[info.relativeDifficulty or 3] or UI.TEXT
    d.name:SetTextColor(unpack(color))
    -- Disabled (e.g. skill too low): show Blizzard's reason instead of the difficulty hint, which
    -- would read like "no skill point" for a recipe that is actually locked
    if info.disabled then
        d.hint:SetText("|cffff5050" .. (info.disabledReason or L["Not available yet"]) .. "|r")
    else
        d.hint:SetText(info.relativeDifficulty and L[DIFFICULTY_HINT[info.relativeDifficulty]] or "")
    end
    d.star:SetVertexColor(unpack(info.favorite and { 1, 0.82, 0 } or UI.MUTED))
    -- Requirements (location, tool) and cooldown
    local parts, missing = {}, false
    for _, req in ipairs(Has("GetRecipeRequirements") and C_TradeSkillUI.GetRecipeRequirements(id) or {}) do
        parts[#parts + 1] = (req.met and "|cffe8e6de" or "|cffff5050") .. (req.name or "") .. "|r"
        if not req.met then missing = true end
    end
    local cooldown = Has("GetRecipeCooldown") and C_TradeSkillUI.GetRecipeCooldown(id)
    local text = #parts > 0 and (L["Requires:"] .. " " .. table.concat(parts, ", ")) or ""
    if cooldown and cooldown > 0 then
        text = text .. (text ~= "" and "   " or "") .. "|cffff5050" .. L["Cooldown: %s"]:format(SecondsToTime(cooldown)) .. "|r"
    end
    d.require:SetText(text)
    local description = Has("GetRecipeDescription") and C_TradeSkillUI.GetRecipeDescription(id, {}) or ""
    d.desc:SetText(description or "")
    d.matsLabel:ClearAllPoints() -- no description: reagents start at the top
    if (description or "") ~= "" then
        d.matsLabel:SetPoint("TOPLEFT", d.desc, "BOTTOMLEFT", 0, -12)
    else
        d.matsLabel:SetPoint("TOPLEFT", d.body.child, "TOPLEFT", 0, 0)
    end
    -- Reagents in two columns
    local mats = Reagents(id)
    if d.shownID ~= id then d.body:ScrollToTop() end
    d.shownID = id
    local colW = (math.max(d.body:GetWidth() - 2, 100) - 6) / 2
    for i, mat in ipairs(mats) do
        local card = MatCard(i)
        card.itemID = mat.itemID
        card:SetWidth(colW)
        card:ClearAllPoints()
        local col, rowIndex = (i - 1) % 2, math.floor((i - 1) / 2)
        card:SetPoint("TOPLEFT", d.matsLabel, "BOTTOMLEFT", col * (colW + 6), -6 - rowIndex * (MAT_H + MAT_GAP))
        card.icon:SetTexture(mat.icon)
        card.name:SetText(mat.name or "")
        local ok = mat.have >= mat.need
        card.name:SetTextColor(unpack(ok and UI.TEXT or UI.MUTED))
        card.count:SetText(mat.have .. "/" .. mat.need)
        card.count:SetTextColor(unpack(ok and UI.TEXT or { 1, 0.31, 0.31 }))
        card.icon:SetDesaturated(not ok)
        local parts = (ok or not CraftInfo()) and {} or SourceParts(mat.itemID, true)
        card.sources:SetParts(parts)
        card:SetTwoLines(#parts > 0)
        card:Show()
    end
    -- scroll range: everything below the banner (many reagents scroll instead of running into the buttons)
    local bottomElement = (#mats > 0 and d.mats[#mats]) or d.desc
    local top, bottom = d.body.child:GetTop(), bottomElement:GetBottom()
    d.body:SetContentHeight(top and bottom and (top - bottom + 4) or 0)
    for i = #mats + 1, #d.mats do d.mats[i]:Hide() end
    d.matsLabel:SetShown(#mats > 0)
    -- Track, amount, create
    local tracked = Has("IsRecipeTracked") and C_TradeSkillUI.IsRecipeTracked(id, false)
    d.trackTick:SetShown(tracked and true or false)
    d.trackable = Has("SetRecipeTracked") and #mats > 0 and not info.isGatheringRecipe and true or false
    local craftable = entry.count
    local canCraft = info.craftable ~= false and not info.disabled and craftable > 0 and not missing
        and not (cooldown and cooldown > 0) and not info.isGatheringRecipe
    -- the amount is not capped at what the bags allow: queue 5 even with reagents for 1 (#60);
    -- Create makes as many as possible
    amount = math.max(1, amount)
    d.ShowAmount()
    d.createAll.Text:SetText(L["All (%d)"]:format(craftable))
    d.createAll:SetShown(info.canCreateMultiple ~= false and not info.isGatheringRecipe)
    d.createAll.Text:SetTextColor(unpack(canCraft and UI.TEXT or UI.MUTED))
    d.create.Text:SetText(info.abilityVerb ~= "" and info.abilityVerb or (CREATE_PROFESSION or L["Create"]))
    -- part of the queue: Create works the queue off, intermediates first (#60)
    d.runsQueue = (recipe.inQueue and recipe.inQueue[id] and recipe.nextStep and not recipe.nextStep.open) and true or false
    d.create.Text:SetTextColor(unpack((canCraft or d.runsQueue) and UI.ACCENT or UI.MUTED))
    d.canCraft = canCraft
    d.entry = entry
    local queue = ns.CraftQueue and ns.CraftQueue.Enabled() and #mats > 0 and not info.isGatheringRecipe and true or false
    d.PlaceRows(queue)
    if queue then
        d.queueAllCount, d.queueAllSource = QueueAllCount(id, craftable)
        d.queueAdd.Text:SetText(L["Add %d"]:format(amount))
        d.queueAll.Text:SetText(L["Add all (%d)"]:format(d.queueAllCount))
        d.queueAll:SetEnabled(d.queueAllCount > 0)
        d.queueAll.Text:SetTextColor(unpack(d.queueAllCount > 0 and UI.TEXT or UI.MUTED))
        for _, button in ipairs({ d.queueAdd, d.queueAll }) do -- longer translations: grow with the text
            button:SetWidth(math.max(60, math.ceil(button.Text:GetStringWidth() + 20)))
        end
    end
end

-- Countdown while crafting several: the amount box shows how many are still to come, the create
-- button fills up. Finished items are counted here (successful casts): GetRemainingRecasts briefly
-- reads 0 between two casts. Casts are matched by their cast GUID, not the spell ID (recipe and
-- spell IDs may differ).
local crafting           -- recipe ID being crafted
local craftTotal, craftDone = 0, 0
local craftGUID, casting -- GUID of the current cast / its cast bar is running
local countedGUID        -- SUCCEEDED of this cast already counted
local castStart, castEnd -- running cast in ms (UnitCastingInfo); nil = no smooth fill
local idleSince          -- no cast running since (GetTime); safety net if the run ends silently
local IDLE_LIMIT = 3

local function CraftLeft()
    return craftTotal - craftDone
end

local function StopCountdown()
    crafting, craftGUID, casting, countedGUID, castStart, castEnd, idleSince = nil, nil, false, nil, nil, nil, nil
    craftTotal, craftDone = 0, 0
    if recipe.ShowAmount then recipe.ShowAmount() end
end

-- every run is counted (also single crafts): finished crafts count against the queue
local function CraftRecipeID(id, count)
    C_TradeSkillUI.CraftRecipe(id, count)
    StopCountdown()
    crafting, craftTotal, idleSince = id, count, GetTime()
    recipe.ShowAmount()
    -- refused without any cast (reagent missing, moving ...): the countdown driver only runs for the
    -- recipe shown in the details, so end the run here too
    ns.After("Timer Professions.lua:810", IDLE_LIMIT + 0.5, function()
        if crafting == id and craftDone == 0 and not casting then StopCountdown() end
    end)
end

local function Craft(count)
    local entry = recipe.entry
    if not entry then return end
    if recipe.runsQueue and ns.CraftNextQueueStep then return ns.CraftNextQueueStep() end
    if not recipe.canCraft then return end
    CraftRecipeID(entry.id, math.min(count, entry.count))
end

local function OnCraftCast(event, unit, guid)
    if unit ~= "player" or not crafting then return end
    if issecretvalue and issecretvalue(guid) then return end
    if event == "UNIT_SPELLCAST_START" then
        craftGUID, casting, idleSince = guid, true, nil
        local _, _, _, startMS, endMS = UnitCastingInfo("player")
        if issecretvalue and (issecretvalue(startMS) or issecretvalue(endMS)) then startMS, endMS = nil, nil end
        castStart, castEnd = startMS, endMS
    elseif guid ~= craftGUID then
        return
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        return StopCountdown()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if countedGUID == guid then return end
        countedGUID = guid
        craftDone = craftDone + 1
        -- the queue also counts every craft by its spell ID (CraftQueue.lua); one cast counts once
        if ns.CraftQueue and ns.CraftQueue.CountCast(guid, crafting) and window then window.Refresh() end
        casting, idleSince = false, GetTime()
        if craftDone >= craftTotal then return StopCountdown() end
    else -- STOP (comes with SUCCEEDED or INTERRUPTED, order not fixed)
        casting = false
        idleSince = idleSince or GetTime()
    end
    recipe.ShowAmount()
end

-- Docked windows (#53 rework): profit and crafting queue open beside the profession window, right of
-- the side tabs, each switched by its own button in the header (state kept per account). The main
-- window stays calm for skilling; the queue shows its steps as a chain with one button each. --------

local DOCK_W, DOCK_GAP = 330, 8
local STEP_H, STEP_GAP = 46, 6
local docks = {}
local inQueue = {}   -- recipes of the open profession that are part of the queue
local pendingSelect  -- recipe to select once its profession has opened (click on a queue step)
local nextStep       -- the next step the key binding crafts: { id, casts, name, index } or { open = skillLine }

local function ItemName(itemID) return KnownName(itemID) or ("#" .. itemID) end

local function ProfessionOf(skillLine)
    for _, entry in ipairs(Professions()) do
        if entry.skillLine == skillLine then return entry end
    end
end

local function QueueOn() return ns.CraftQueue and ns.CraftQueue.Enabled() and true or false end

local function DockOpen(which)
    if which == "profit" then return CraftInfo() ~= nil and ns.db.professionProfitDock == true end
    return QueueOn() and ns.db.professionQueueDock == true
end

-- profit belongs to the selected recipe (recipe page only); the queue spans all professions and
-- stays reachable from every tab, the overview too
local function ProfitShown() return mode == "recipes" and DockOpen("profit") end
local function QueueShown() return (mode == "recipes" or mode == "overview") and DockOpen("queue") and docks.queue ~= nil end
local function AnyDockOpen() return ProfitShown() or QueueShown() end

local function SetDock(which, open)
    if which == "profit" then ns.db.professionProfitDock = open or nil else ns.db.professionQueueDock = open or nil end
    PlaySound(open and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    window.Refresh()
end

-- Crafting progress (the run started by Create or a queue step): share of the whole run, smooth
-- within the running cast
local function CraftProgress()
    local total = math.max(craftTotal, 1)
    local part = 0
    if casting and castStart and castEnd and castEnd > castStart then
        part = math.min(1, math.max(0, (GetTime() * 1000 - castStart) / (castEnd - castStart)))
    end
    return math.min(1, math.max(0, (craftDone + part) / total)), math.min(craftDone + 1, craftTotal), craftTotal
end

local function DockFrame(title)
    local UI = ns.UI
    local dock = CreateFrame("Frame", nil, window)
    dock:SetWidth(DOCK_W)
    dock:EnableMouse(true) -- clicks on the dock don't fall through into the world
    UI.Box(dock, ns.STYLE.panelColor, true)
    ns.RuneFrame(dock)
    dock.title = UI.Heading(dock, 14, "LEFT")
    dock.title:SetPoint("TOPLEFT", 16, -16)
    dock.title:SetText(title)
    dock.close = UI.IconButton(dock, "Close", nil, 20)
    dock.close:SetPoint("TOPRIGHT", -12, -12)
    dock.sub = UI.Text(dock, 11, "LEFT", UI.MUTED)
    dock.sub:SetPoint("TOPLEFT", dock.title, "BOTTOMLEFT", 0, -4)
    dock.sub:SetPoint("RIGHT", -16, 0)
    dock.sub:SetWordWrap(false)
    dock:Hide()
    return dock
end

-- Profit dock -----------------------------------------------------------------------------------

local function CreateProfitDock()
    local UI = ns.UI
    local dock = DockFrame(L["Profit"])
    dock:SetHeight(196)
    ns.SetScript(dock.close, "OnClick", "OnClick Professions.lua:925", function() SetDock("profit", false) end)
    dock.rows = {}
    local labels = { L["Auction value"], L["Auction cut"], L["Materials (cheapest way)"] }
    local tips = { L["What one craft sells for, from your auction scan."], L["5 % fee when it sells."],
        L["All reagents at full value, the cheapest way each (vendor, auction or crafting)."] }
    for i, label in ipairs(labels) do
        local row = CreateFrame("Frame", nil, dock)
        row:SetHeight(18)
        row:SetPoint("TOPLEFT", 16, -56 - (i - 1) * 22)
        row:SetPoint("RIGHT", -16, 0)
        row.label = UI.Text(row, 12, "LEFT", UI.MUTED)
        row.label:SetPoint("LEFT")
        row.label:SetText(label)
        row.value = UI.Text(row, 12, "RIGHT")
        row.value:SetPoint("RIGHT")
        ns.SetScript(row, "OnEnter", "OnEnter Professions.lua:940", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(label, 1, 1, 1)
            GameTooltip:AddLine(tips[i], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        ns.SetScript(row, "OnLeave", "OnLeave Professions.lua:946", function() GameTooltip:Hide() end)
        dock.rows[i] = row
    end
    local line = dock:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(ns.Material().dark[1], ns.Material().dark[2], ns.Material().dark[3], 1)
    line:SetHeight(ns.PixelSize())
    line:SetPoint("TOPLEFT", 16, -126)
    line:SetPoint("RIGHT", -16, 0)
    dock.profitLabel = UI.Text(dock, 14, "LEFT")
    dock.profitLabel:SetPoint("TOPLEFT", 16, -136)
    dock.profitLabel:SetText(L["Profit"])
    dock.profit = UI.Text(dock, 14, "RIGHT")
    dock.profit:SetPoint("TOPRIGHT", -16, -136)
    dock.ownLabel = UI.Text(dock, 11, "LEFT", UI.MUTED)
    dock.ownLabel:SetPoint("TOPLEFT", 16, -160)
    dock.ownLabel:SetText(L["Profit with your materials"])
    dock.own = UI.Text(dock, 11, "RIGHT")
    dock.own:SetPoint("TOPRIGHT", -16, -160)
    dock.none = UI.Text(dock, 12, "CENTER", UI.MUTED)
    dock.none:SetPoint("TOPLEFT", 16, -70)
    dock.none:SetPoint("RIGHT", -16, 0)
    dock.none:SetText(L["No price for this recipe yet. Scan in the auction house."])
    docks.profit = dock
end

local function Money(amount, sign)
    local money = ns.AH and ns.AH.Money or GetMoneyString
    if not amount then return "–" end
    return (sign and amount > 0 and "− " or "") .. money(math.floor(math.abs(amount)))
end

local function UpdateProfitDock(entry)
    local dock = docks.profit
    if not (dock and dock:IsShown()) then return end
    local info = entry and entry.info
    local C = ns.Craft
    local usable = info and C and not info.isGatheringRecipe
    local auction = usable and C.Value(entry.id)
    local cost = usable and C.Cost(entry.id)
    local toBuy = usable and C.ToBuy(entry.id)
    local profit = usable and C.Profit(entry.id)
    dock.sub:SetText(info and (info.name .. (ns.AH and ("  ·  " .. L["from your auction scan"]) or "")) or "")
    local known = auction ~= nil and auction ~= false
    dock.none:SetShown(not known)
    for _, row in ipairs(dock.rows) do row:SetShown(known) end
    for _, part in ipairs({ dock.profitLabel, dock.profit, dock.ownLabel, dock.own }) do part:SetShown(known) end
    if not known then return end
    dock.rows[1].value:SetText(Money(auction))
    dock.rows[2].value:SetText(Money(math.floor(auction * 0.05), true))
    dock.rows[3].value:SetText(cost and Money(cost, true) or "–")
    local function Result(text, amount)
        if not amount then
            text:SetText("–")
            text:SetTextColor(unpack(ns.UI.MUTED))
            return
        end
        text:SetText((amount < 0 and "− " or "+ ") .. Money(math.abs(amount)))
        text:SetTextColor(unpack(amount < 0 and LOSS_COLOR or PROFIT_COLOR))
    end
    Result(dock.profit, profit or nil)
    Result(dock.own, toBuy and math.floor(auction * 0.95 - toBuy) or nil)
end

-- Queue dock ------------------------------------------------------------------------------------

-- A missing reagent on a step card: item icon and red amount, the name is in the tooltip
local STEP_MAT, STEP_MAT_GAP = 16, 10
local function StepMat(card, i)
    if card.mats[i] then return card.mats[i] end
    local mat = CreateFrame("Button", nil, card)
    mat:SetHeight(STEP_MAT)
    mat.icon = mat:CreateTexture(nil, "ARTWORK")
    mat.icon:SetSize(STEP_MAT, STEP_MAT)
    mat.icon:SetPoint("LEFT")
    mat.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    mat.count = ns.UI.Text(mat, 11, "LEFT", { 0.95, 0.35, 0.3 })
    mat.count:SetPoint("LEFT", mat.icon, "RIGHT", 4, 0)
    ns.SetScript(mat, "OnEnter", "OnEnter Professions.lua:mat", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    ns.SetScript(mat, "OnLeave", "OnLeave Professions.lua:mat", function() GameTooltip:Hide() end)
    ns.SetScript(mat, "OnClick", "OnClick Professions.lua:mat", function() card:Click() end)
    card.mats[i] = mat
    return mat
end

-- Second line of a card: the missing reagents, wrapped at the right edge. Returns the extra height.
local function LayoutMats(card, missing, width)
    local counts, order = {}, {}
    for _, m in ipairs(missing) do -- the same item twice (step used by several others): one number
        if not counts[m.itemID] then order[#order + 1] = m.itemID end
        counts[m.itemID] = (counts[m.itemID] or 0) + m.count
    end
    local x, line = 0, 0
    for i, itemID in ipairs(order) do
        local mat = StepMat(card, i)
        mat.itemID = itemID
        mat.icon:SetTexture(C_Item.GetItemIconByID(itemID))
        mat.count:SetText(counts[itemID])
        local w = STEP_MAT + 4 + math.ceil(mat.count:GetStringWidth())
        if x > 0 and x + w > width then x, line = 0, line + 1 end
        mat:SetWidth(w)
        mat:ClearAllPoints()
        mat:SetPoint("TOPLEFT", card.holder, "TOPRIGHT", 8 + x, -15 - line * (STEP_MAT + 4))
        mat:Show()
        x = x + w + STEP_MAT_GAP
    end
    for i = #order + 1, #card.mats do card.mats[i]:Hide() end
    return line * (STEP_MAT + 4)
end

local function StepCard(i)
    local q = docks.queue
    if q.cards[i] then return q.cards[i] end
    local UI = ns.UI
    local card = CreateFrame("Button", nil, q.list.child)
    UI.Card(card)
    card.tint = UI.CardTint(card)
    card.num = CreateFrame("Frame", nil, card)
    card.num:SetSize(20, 20)
    card.num:SetPoint("TOPLEFT", 8, -13)
    card.num.bg = card.num:CreateTexture(nil, "ARTWORK")
    card.num.bg:SetAllPoints()
    card.num.text = UI.Text(card.num, 11, "CENTER")
    card.num.text:SetPoint("CENTER")
    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(28, 28)
    holder:SetPoint("LEFT", card.num, "RIGHT", 8, 0)
    card.holder = holder
    ns.AddItemFrame(holder, nil, 2)
    card.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, card.icon, nil, 2)
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.action = UI.Button(card, "", nil, 88)
    card.action:SetHeight(26)
    card.action:SetPoint("TOPRIGHT", -8, -10)
    ns.HookScript(card.action, "OnLeave", "OnLeave Professions.lua:1084", function(self)
        self.Text:SetTextColor(unpack(self.live and UI.ACCENT or UI.MUTED)) -- the bevel resets it
    end)
    card.remove = UI.IconButton(card, "Close", nil, 16)
    card.user = UI.Text(card, 11, "RIGHT", UI.MUTED) -- waiting intermediate: arrow and the step it is for
    card.user:SetPoint("TOPRIGHT", -10, -16)
    card.mats = {}
    card.name = UI.Text(card, 12, "LEFT")
    card.name:SetWordWrap(false)
    card.sub = UI.Text(card, 10, "LEFT", UI.MUTED)
    card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
    card.sub:SetPoint("RIGHT", card.name, "RIGHT")
    card.sub:SetWordWrap(false)
    card.bar = CreateFrame("StatusBar", nil, card)
    card.bar:SetHeight(5)
    card.bar:SetPoint("TOPLEFT", 8, -STEP_H)
    card.bar:SetPoint("RIGHT", -8, 0)
    card.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    card.bar:SetStatusBarColor(unpack(UI.ACCENT))
    card.bar:SetMinMaxValues(0, 1)
    UI.Groove(card.bar)
    ns.SetScript(card, "OnEnter", "OnEnter Professions.lua:1105", function(self)
        UI.CardTintState(self.tint, false, true)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetItemByID(self.itemID)
        if self.about then GameTooltip:AddLine(self.about, 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    ns.SetScript(card, "OnLeave", "OnLeave Professions.lua:1113", function(self)
        UI.CardTintState(self.tint, false, false)
        GameTooltip:Hide()
    end)
    ns.SetScript(card, "OnClick", "OnClick Professions.lua:1117", function(self) -- show the recipe (and open its profession)
        if tradeOpen and self.skill == (CurrentProfession() or {}).skillLine then
            selectedID, amount = self.recipeID, 1
            window.Refresh()
        elseif self.skill then
            pendingSelect = self.recipeID
            C_TradeSkillUI.OpenTradeSkill(self.skill)
        end
    end)
    ns.SetScript(card.remove, "OnEnter", "OnEnter Professions.lua:1126", function(self)
        self.icon:SetVertexColor(unpack(UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Remove from queue"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(card.remove, "OnLeave", "OnLeave Professions.lua:1132", function(self)
        self.icon:SetVertexColor(unpack(UI.MUTED))
        GameTooltip:Hide()
    end)
    card.remove.icon:SetVertexColor(unpack(UI.MUTED))
    q.cards[i] = card
    return card
end

local BuyTooltip -- below

-- one "still to get" line: icon, amount and name, where it comes from on the right
local function BuyLine(i)
    local q = docks.queue
    if q.buys[i] then return q.buys[i] end
    local UI = ns.UI
    local line = CreateFrame("Button", nil, q.buyBox)
    line:SetHeight(20)
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(16, 16)
    line.icon:SetPoint("LEFT")
    line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    line.where = UI.Text(line, 11, "RIGHT", UI.MUTED)
    line.where:SetPoint("RIGHT")
    line.name = UI.Text(line, 12, "LEFT")
    line.name:SetPoint("LEFT", line.icon, "RIGHT", 6, 0)
    line.name:SetPoint("RIGHT", line.where, "LEFT", -8, 0)
    line.name:SetWordWrap(false)
    ns.SetScript(line, "OnEnter", "OnEnter Professions.lua:1160", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetItemByID(self.itemID)
        BuyTooltip(self.item)
        if self.ahOpen then GameTooltip:AddLine(L["Click: search in the auction house"], 0.56, 0.8, 0.71) end
        GameTooltip:Show()
    end)
    ns.SetScript(line, "OnLeave", "OnLeave Professions.lua:1167", function() GameTooltip:Hide() end)
    ns.SetScript(line, "OnClick", "OnClick Professions.lua:1168", function(self)
        if IsModifiedClick() then
            local _, link = C_Item.GetItemInfo(self.itemID)
            if link then HandleModifiedItemClick(link) end
        elseif self.ahOpen and ns.AH then
            ns.AH.SearchFor(ItemName(self.itemID))
        end
    end)
    q.buys[i] = line
    return line
end

-- where a missing item comes from: how many are in the bank, then where to get the rest
-- (source "vendor"/"ah" with the unit price, or "alt")
local function BuySource(item)
    local C = ns.Craft
    local bank = math.min(item.bank or 0, item.count)
    local rest = item.count - bank
    if rest == 0 then return bank, 0 end
    local ah, vendor = C.AHPrice(item.itemID), C.VendorPrice(item.itemID)
    if vendor and (not ah or vendor <= ah) then return bank, rest, "vendor", vendor end
    if ah then return bank, rest, "ah", ah end
    if C.IsVendorItem(item.itemID) then return bank, rest, "vendor" end
    if item.alts and item.alts[1] then return bank, rest, "alt" end
    return bank, rest
end

-- icon and number only, so the amount and name on the left keep their room; words are in the tooltip
local function WhereFrom(item)
    local C = ns.Craft
    local function Mark(key) return ns.UI.IconMarkup(SOURCE_ICONS[key].icon, 12, SOURCE_ICONS[key].color, 2) end
    local bank, rest, source, unit = BuySource(item)
    local parts = {}
    if bank > 0 then parts[#parts + 1] = Mark("bank") .. " " .. bank end
    if source == "vendor" then
        parts[#parts + 1] = Mark("vendor") .. (unit and " " .. C.Short(unit * rest) or "")
    elseif source == "ah" then
        parts[#parts + 1] = L["AH %s"]:format(C.Short(unit * rest))
    elseif source == "alt" then
        local count = 0
        for _, alt in ipairs(item.alts) do count = count + alt.count end
        parts[#parts + 1] = Mark("alt") .. " " .. count
    end
    return table.concat(parts, "   ")
end

-- only what the item tooltip lacks: bank, alts and auction price are in mUI's own block there
function BuyTooltip(item)
    local bank, rest, source, unit = BuySource(item)
    local function Add(label, value) GameTooltip:AddDoubleLine(label, value, 0.8, 0.8, 0.8, 1, 1, 1) end
    if not ns.ModuleLoaded("Tooltip") then
        if bank > 0 then Add(L["Bank"], bank) end
        if source == "alt" then
            for _, alt in ipairs(item.alts) do Add(alt.name, alt.count) end
        end
    end
    if source == "vendor" and unit then Add(L["Merchant"], rest .. "× " .. Money(unit)) end
end

local function CreateQueueDock()
    local UI, Q = ns.UI, ns.CraftQueue
    local dock = DockFrame(L["Queue"])
    ns.SetScript(dock.close, "OnClick", "OnClick Professions.lua:1230", function() SetDock("queue", false) end)
    dock.cards, dock.buys = {}, {}
    dock.clear = UI.IconButton(dock, "Broom", function()
        Q.Clear()
        window.Refresh()
    end, 20)
    dock.clear:SetPoint("RIGHT", dock.close, "LEFT", -6, 0)
    ns.HookScript(dock.clear, "OnEnter", "OnEnter Professions.lua:1237", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Clear queue"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(dock.clear, "OnLeave", "OnLeave Professions.lua:1242", function() GameTooltip:Hide() end)
    dock.sub:SetPoint("RIGHT", dock.clear, "LEFT", -6, 0)
    -- a learned profession whose recipes mUI never saw: the queue can't plan its intermediates
    dock.hint = CreateFrame("Frame", nil, dock)
    dock.hint:SetHeight(44)
    dock.hint:SetPoint("TOPLEFT", 12, -52)
    dock.hint:SetPoint("RIGHT", -12, 0)
    UI.Card(dock.hint)
    dock.hint.open = UI.Button(dock.hint, L["Open"], nil, 70)
    dock.hint.open:SetHeight(24)
    dock.hint.open:SetPoint("RIGHT", -8, 0)
    dock.hint.text = UI.Text(dock.hint, 11, "LEFT", { 0.88, 0.64, 0.42 })
    dock.hint.text:SetPoint("LEFT", 10, 0)
    dock.hint.text:SetPoint("RIGHT", dock.hint.open, "LEFT", -8, 0)
    dock.hint.text:SetWordWrap(true)
    dock.list = UI.ScrollArea(dock)
    dock.list:SetPoint("TOPLEFT", 12, -52)
    dock.list:SetPoint("BOTTOMRIGHT", -12, 40)
    dock.list.child:SetWidth(DOCK_W - 24 - 8)
    dock.empty = UI.Text(dock, 12, "CENTER", UI.MUTED)
    dock.empty:SetPoint("TOPLEFT", 24, -90)
    dock.empty:SetPoint("RIGHT", -24, 0)
    dock.empty:SetWordWrap(true)
    dock.empty:SetText(L["The queue is empty. Pick a recipe and click the hourglass next to the amount."])
    -- bottom: what is still missing, totals
    dock.total = UI.Text(dock, 11, "LEFT", UI.MUTED)
    dock.total:SetPoint("BOTTOMLEFT", 16, 14)
    dock.total:SetPoint("RIGHT", -16, 0)
    dock.buyBox = CreateFrame("Frame", nil, dock)
    dock.buyBox:SetPoint("BOTTOMLEFT", 12, 34)
    dock.buyBox:SetPoint("RIGHT", -12, 0)
    UI.Card(dock.buyBox)
    dock.buyLabel = UI.Heading(dock.buyBox, 12, "LEFT")
    dock.buyLabel:SetPoint("TOPLEFT", 10, -8)
    dock.buyLabel:SetText(L["Still to get"])
    docks.queue = dock
end

local function UpdateQueue(profession)
    local Q = ns.CraftQueue
    if not (Q and ns.Craft) then return end -- queue switched off (setting) or not Forever
    local UI, q = ns.UI, docks.queue
    local openSkill = tradeOpen and profession and profession.skillLine
    local steps, shopping = Q.Plan()
    wipe(inQueue)
    for _, step in ipairs(steps) do
        if step.skill == openSkill then inQueue[step.id] = true end
    end
    recipe.inQueue = inQueue
    nextStep = nil
    local position = {}
    for i, step in ipairs(steps) do position[step] = i end
    local function UserSteps(step) -- "3" / "3, 5"
        local list = {}
        for _, user in ipairs(step.users or {}) do list[#list + 1] = position[user] end
        table.sort(list)
        return table.concat(list, ", "), #list
    end
    -- the key binding (and Create on a queued recipe) take the first step that can run
    local plan = {}
    for i, step in ipairs(steps) do
        local isOpen = step.skill == openSkill
        local info = isOpen and C_TradeSkillUI.GetRecipeInfo(step.id) or nil
        local outputID = ns.Craft.Output(step.id)
        local name = info and info.name or (outputID and KnownName(outputID)) or ""
        local craftable = isOpen and Has("GetCraftableCount") and C_TradeSkillUI.GetCraftableCount(step.id) or 0
        local canNow = step.ready and craftable > 0 and info and not info.disabled
        local elsewhere = step.ready and not isOpen and #step.missing == 0 and ProfessionOf(step.skill)
        plan[i] = { info = info, outputID = outputID, name = name, craftable = craftable, canNow = canNow, elsewhere = elsewhere }
        if not nextStep then
            if canNow then
                nextStep = { id = step.id, casts = math.min(step.casts, craftable), name = name, index = i }
            elseif elsewhere then
                nextStep = { open = step.skill, name = elsewhere.name, index = i }
            end
        end
    end
    recipe.nextStep = nextStep
    if not (q and q:IsShown()) then return #steps > 0 end

    local count = Q.Count()
    q.sub:SetText(count == 0 and "" or (count == 1 and L["1 craft queued"] or L["%d crafts queued"]:format(count)))
    q.clear:SetShown(#steps > 0)
    q.empty:SetShown(#steps == 0)
    -- hint: a learned profession mUI never saw (its intermediates would land on the shopping list)
    local known = ns.Craft.KnownSkillLines and ns.Craft.KnownSkillLines() or {}
    local unseen
    if #steps > 0 then
        for _, entry in ipairs(Professions()) do
            if entry.hasRecipes and entry.skillLine and not known[entry.skillLine] then unseen = entry break end
        end
    end
    q.hint:SetShown(unseen ~= nil)
    if unseen then
        q.hint.text:SetText(L["Open %s once so the queue knows its recipes."]:format(unseen.name))
        ns.SetScript(q.hint.open, "OnClick", "OnClick Professions.lua:1337", function() OpenProfession(unseen) end)
    end

    local y = 0
    q.runningBar = nil
    for i, step in ipairs(steps) do
        local p = plan[i]
        local card = StepCard(i)
        card.itemID, card.recipeID, card.skill = p.outputID, step.id, step.skill
        card.icon:SetTexture(p.info and p.info.icon or (p.outputID and C_Item.GetItemIconByID(p.outputID)))
        card.name:SetText(step.casts .. "× " .. p.name) -- amount first, like the recipe list: a long name is cut, not the amount
        local running = crafting == step.id
        local prof = ProfessionOf(step.skill)
        local users, userCount = UserSteps(step)
        local isGoal = step.goal and true or false
        -- words only in the tooltip; the card names the profession only where another one has to be opened
        card.about = nil
        if not isGoal and userCount > 0 then
            card.about = (userCount == 1 and L["Intermediate for step %d"] or L["Intermediate for steps %s"]):format(userCount == 1 and tonumber(users) or users)
        end
        if step.skill ~= openSkill and prof then card.about = prof.name .. (card.about and " · " .. card.about or "") end
        local sub = #step.missing == 0 and step.skill ~= openSkill and prof and prof.name or ""
        card.sub:SetText(sub)
        -- number badge only for a chain (waiting steps point to the number they are for); green for the step that runs or can run next
        local isNext = nextStep and nextStep.index == i
        local numbered = #steps > 1
        card.num:SetShown(numbered)
        card.holder:ClearAllPoints()
        if numbered then card.holder:SetPoint("LEFT", card.num, "RIGHT", 8, 0) else card.holder:SetPoint("TOPLEFT", 8, -9) end
        card.num.text:SetText(i)
        if running or isNext then
            card.num.bg:SetColorTexture(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 1)
            card.num.text:SetTextColor(0.05, 0.05, 0.06)
        else
            card.num.bg:SetColorTexture(0.17, 0.18, 0.2, 1)
            card.num.text:SetTextColor(unpack((p.canNow or p.elsewhere) and UI.TEXT or UI.MUTED))
        end
        card.name:SetTextColor(unpack((p.canNow or p.elsewhere or running) and UI.TEXT or UI.MUTED))
        -- the step's own button: create here, open its profession, or wait
        local label, onClick, live
        if running then
            label, live = L["Crafting …"], false
        elseif p.canNow then
            label, live = CREATE_PROFESSION or L["Create"], true
            onClick = function()
                if crafting and casting then return end
                CraftRecipeID(step.id, math.min(step.casts, p.craftable))
            end
        elseif p.elsewhere then
            label, live = L["Open"], true
            onClick = function()
                pendingSelect = step.id
                C_TradeSkillUI.OpenTradeSkill(step.skill)
            end
        else
            label, live = "", false
        end
        -- a waiting step has no button: the name gets its room
        card.action:SetShown(running or live)
        card.action.Text:SetText(label)
        card.action.live = live
        card.action.Text:SetTextColor(unpack(live and UI.ACCENT or UI.MUTED))
        ns.SetScript(card.action, "OnClick", "OnClick Professions.lua:1399", function() if onClick then onClick() end end)
        card.remove:SetShown(isGoal)
        card.remove:ClearAllPoints()
        if card.action:IsShown() then card.remove:SetPoint("RIGHT", card.action, "LEFT", -4, 0) else card.remove:SetPoint("TOPRIGHT", -8, -15) end
        card.user:SetShown(not isGoal and not card.action:IsShown() and userCount > 0)
        card.user:SetText(UI.ArrowMarkup(10) .. " " .. users)
        card.name:ClearAllPoints()
        if #step.missing > 0 or sub ~= "" then
            card.name:SetPoint("TOPLEFT", card.holder, "TOPRIGHT", 8, 0)
        else
            card.name:SetPoint("LEFT", card.holder, "RIGHT", 8, 0)
        end
        local edge = isGoal and card.remove or card.action:IsShown() and card.action or card.user
        card.name:SetPoint("RIGHT", edge, "LEFT", -6, 0)
        ns.SetScript(card.remove, "OnClick", "OnClick Professions.lua:1413", function()
            Q.Remove(step.id)
            window.Refresh()
        end)
        -- what this step still lacks (fetching from the bank counts as missing in the bags)
        local left = 8 + (numbered and 28 or 0) + 28 + 8
        local right = card.action:IsShown() and 88 + 12 or 8
        local height = STEP_H + LayoutMats(card, step.missing, DOCK_W - 32 - left - right)
        card.bar:SetShown(running)
        if running then
            card.bar:SetPoint("TOPLEFT", 8, -height)
            card.bar:SetValue((CraftProgress()))
            q.runningBar = card.bar
            height = height + 9
        end
        card:SetHeight(height)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", 0, -y)
        card:SetPoint("RIGHT", q.list.child, "RIGHT")
        card:Show()
        y = y + height + STEP_GAP
    end
    for i = #steps + 1, #q.cards do q.cards[i]:Hide() end
    q.list:SetContentHeight(y)

    -- still to get: buy, fetch from the bank or ask an alt
    local ahOpen = ns.AH and ns.AH.window and ns.AH.window:IsShown() and true or false
    local by = 28
    for i, item in ipairs(shopping) do
        local line = BuyLine(i)
        line.item, line.itemID, line.ahOpen = item, item.itemID, ahOpen
        line.icon:SetTexture(C_Item.GetItemIconByID(item.itemID))
        line.name:SetText(item.count .. "× " .. ItemName(item.itemID))
        line.where:SetText(WhereFrom(item))
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 10, -by)
        line:SetPoint("RIGHT", q.buyBox, "RIGHT", -10, 0)
        line:Show()
        by = by + 22
    end
    for i = #shopping + 1, #q.buys do q.buys[i]:Hide() end
    q.buyBox:SetShown(#shopping > 0)
    q.buyBox:SetHeight(by + 6)
    -- the step list fills the room between the hint (or title) and the box below
    q.list:ClearAllPoints()
    q.list:SetPoint("TOPLEFT", 12, unseen and -102 or -52)
    q.list:SetPoint("BOTTOMRIGHT", -12, 34 + (#shopping > 0 and (by + 6 + 8) or 6))
    local cost, profit = Q.Totals(shopping)
    local total = #steps > 0 and L["Still to buy: %s"]:format(cost and (cost > 0 and Money(cost) or L["nothing"]) or L["no price"]) or ""
    if #steps > 0 and profit then
        total = total .. "   ·   " .. L["Profit: %s"]:format((profit < 0 and "|cffd46b59− " or "|cff8ecbb4+ ") .. Money(math.abs(profit)) .. "|r")
    end
    q.total:SetText(total)
    return #steps > 0
end

local function CraftNextStep()
    if not (window and window:IsShown() and mode == "recipes" and nextStep) then return end
    if nextStep.open then -- another profession's turn: open it
        C_TradeSkillUI.OpenTradeSkill(nextStep.open)
        return
    end
    if crafting and casting then return end -- a run is going on
    CraftRecipeID(nextStep.id, nextStep.casts)
end
ns.CraftNextQueueStep = CraftNextStep

-- docks beside the window and the header buttons that switch them
local function LayoutDocks()
    if not docks.profit then return end
    local profitOpen, queueOpen = ProfitShown(), QueueShown()
    local reach = ns.WindowFrameReach()
    local x = ns.SideTabX() + 40 + DOCK_GAP + reach -- right of the side tabs, frames apart
    docks.profit:ClearAllPoints()
    docks.profit:SetPoint("TOPLEFT", window, "TOPRIGHT", x, 0)
    docks.profit:SetShown(profitOpen)
    if docks.queue then
        docks.queue:ClearAllPoints()
        if profitOpen then
            docks.queue:SetPoint("TOPLEFT", docks.profit, "BOTTOMLEFT", 0, -(DOCK_GAP + 2 * reach))
        else
            docks.queue:SetPoint("TOPLEFT", window, "TOPRIGHT", x, 0)
        end
        docks.queue:SetPoint("BOTTOMLEFT", window, "BOTTOMRIGHT", x, 0)
        docks.queue:SetShown(queueOpen)
    end
    -- the profit check box in the recipe toolbar
    local button = recipe.profitToggle
    if button then
        button:SetShown(CraftInfo() ~= nil)
        button.tick:SetShown(profitOpen and true or false)
    end
end

-- Overview --------------------------------------------------------------------------------------

-- Secure spell card (fishing, skinning, lures, ...) like the mUI spellbook: icon, name, grey subline;
-- draggable to action bars. Attributes may only be set out of combat.
local SPELL_CARD_H = 48
local function SpellButton(parent, i)
    parent.spells = parent.spells or {}
    if parent.spells[i] then return parent.spells[i] end
    local UI = ns.UI
    -- Separate layer (UIParent child) so the window itself does not become protected
    local button = CreateFrame("Button", nil, overview.spellLayer, "SecureActionButtonTemplate")
    -- Cast on release only (like Blizzard's spellbook), otherwise every drag onto a bar starts with
    -- a cast. useOnKeyDown false is needed: with "cast on key down" an "AnyUp"-only button would
    -- never fire.
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false)
    button:RegisterForDrag("LeftButton")
    ns.SetScript(button, "OnDragStart", "OnDragStart Professions.lua:1524", function(self)
        if self.spellID and not InCombatLockdown() then C_Spell.PickupSpell(self.spellID) end
    end)
    -- a click on a card brings the window to the front, like a click anywhere else on it
    ns.HookScript(button, "PostClick", "PostClick Professions.lua:1528", function()
        if not InCombatLockdown() then window:Raise() end
    end)
    button:SetHeight(SPELL_CARD_H)
    UI.Card(button)
    local bg = button:CreateTexture(nil, "BACKGROUND", nil, 2) -- hover tint over the card
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0)
    local holder = CreateFrame("Frame", nil, button)
    holder:SetSize(36, 36)
    holder:SetPoint("LEFT", 6, 0)
    ns.AddSlotBackground(holder)
    ns.AddItemFrame(holder, nil, 2)
    button.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, button.icon, nil, 2)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.text = UI.Text(button, 13, "LEFT")
    button.text:SetPoint("BOTTOMLEFT", holder, "RIGHT", 10, 1)
    button.text:SetPoint("RIGHT", -8, 0)
    button.text:SetWordWrap(false)
    button.holder = holder
    -- two lines centred on the icon: name above the middle, subline below
    button.sub = UI.Text(button, 11, "LEFT", UI.MUTED)
    button.sub:SetPoint("TOPLEFT", holder, "RIGHT", 10, -3)
    button.sub:SetPoint("RIGHT", -8, 0)
    button.sub:SetWordWrap(false)
    ns.HookScript(button, "OnEnter", "OnEnter Professions.lua:1554", function(self)
        bg:SetColorTexture(1, 1, 1, 0.04)
        if self.spellID then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(self.spellID)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Drag onto an action bar to place it there."], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end
    end)
    ns.HookScript(button, "OnLeave", "OnLeave Professions.lua:1564", function()
        bg:SetColorTexture(1, 1, 1, 0)
        GameTooltip:Hide()
    end)
    parent.spells[i] = button
    return button
end

-- Profession art fills the card: crop the atlas's own frame and rounded corners (ART_INSET px),
-- then crop the rest to the card's aspect ratio instead of stretching
local function Card(slot)
    local UI = ns.UI
    local primary = slot <= 2
    local card = CreateFrame("Frame", nil, overview.frame)
    UI.Inset(card)
    card.art = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    card.art:SetAllPoints()
    card.art:SetVertexColor(0.6, 0.6, 0.6) -- art visible but dimmed
    ns.SetScript(card, "OnSizeChanged", "OnSizeChanged Professions.lua:1582", function(self) if self.atlas then FillArt(self.art, self.atlas) end end)
    card.shade = card:CreateTexture(nil, "BACKGROUND", nil, 2)
    card.shade:SetAllPoints()
    card.shade:SetColorTexture(1, 1, 1, 1)
    if primary then
        card.shade:SetGradient("HORIZONTAL", CreateColor(0.06, 0.06, 0.07, 0.9), CreateColor(0.06, 0.06, 0.07, 0.2))
    else
        -- Motif sits at the bottom: dark top (text), lighter bottom
        card.shade:SetGradient("VERTICAL", CreateColor(0.06, 0.06, 0.07, 0.15), CreateColor(0.06, 0.06, 0.07, 0.85))
    end
    local holder = CreateFrame("Button", nil, card)
    holder:SetSize(primary and 46 or 36, primary and 46 or 36)
    if primary then holder:SetPoint("LEFT", 14, 0) else holder:SetPoint("TOPLEFT", 14, -14) end
    ns.AddSlotBackground(holder)
    ns.AddItemFrame(holder, nil, 2)
    card.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, card.icon, nil, 2)
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ns.SetScript(holder, "OnClick", "OnClick Professions.lua:1600", function() OpenProfession(card.entry) end)
    -- Dragging the icon picks up the profession's recipe spell for the action bar
    holder:RegisterForDrag("LeftButton")
    ns.SetScript(holder, "OnDragStart", "OnDragStart Professions.lua:1603", function()
        local entry = card.entry
        if entry and entry.spellID and not InCombatLockdown() then C_Spell.PickupSpell(entry.spellID) end
    end)
    ns.SetScript(holder, "OnEnter", "OnEnter Professions.lua:1607", function(self)
        if not (card.entry and card.entry.hasRecipes) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- The recipe spell may be named differently from the profession - append it then
        local spellName = card.entry.spellID and C_Spell.GetSpellName(card.entry.spellID)
        local extra = spellName and spellName ~= card.entry.name and (" (" .. spellName .. ")") or ""
        GameTooltip:SetText(L["Open recipes"] .. extra, 1, 1, 1)
        GameTooltip:AddLine(L["Drag onto an action bar to place it there."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.SetScript(holder, "OnLeave", "OnLeave Professions.lua:1617", function() GameTooltip:Hide() end)
    card.holder = holder
    card.name = UI.Text(card, primary and 15 or 14, "LEFT")
    card.name:SetPoint("TOPLEFT", holder, "TOPRIGHT", 10, -4)
    card.rankName = UI.Text(card, primary and 12 or 11, "LEFT", UI.MUTED)
    card.rankName:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
    if primary then
        -- Like Blizzard: profession name on top, its spells stacked below on the left, bar on the right
        holder:Hide()
        card.name:ClearAllPoints()
        card.name:SetPoint("TOPLEFT", 14, -10)
        card.rankName:ClearAllPoints()
        card.rankName:SetPoint("BOTTOMLEFT", card.name, "BOTTOMRIGHT", 8, 0)
    end
    card.bar = CreateFrame("StatusBar", nil, card)
    card.bar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    card.bar:SetStatusBarColor(unpack(SKILL_BLUE))
    card.bar:SetHeight(primary and 16 or 14)
    ns.UI.Groove(card.bar)
    card.bar.text = UI.Text(card.bar, primary and 11 or 10, "CENTER")
    card.bar.text:SetPoint("CENTER")
    card.rankBar = CreateRankBar(card, 200, primary and 16 or 14)
    card.rankBar:SetAllPoints(card.bar)
    if primary then
        card.bar:SetPoint("LEFT", card, "LEFT", 270, 6)
        card.bar:SetPoint("RIGHT", card, "RIGHT", -50, 0)
        -- Unlearn: red X like Blizzard, level with the rank bar
        local RED, RED_HOVER = { 0.9, 0.25, 0.25 }, { 1, 0.45, 0.45 }
        card.unlearn = CreateFrame("Button", nil, card)
        card.unlearn:SetSize(22, 22)
        card.unlearn:SetPoint("LEFT", card.bar, "RIGHT", 14, 0)
        UI.Bevel(card.unlearn)
        local cross = UI.Icon(card.unlearn, "Close", 14, RED)
        cross:SetPoint("CENTER")
        ns.SetScript(card.unlearn, "OnClick", "OnClick Professions.lua:1651", function()
            if card.entry then StaticPopup_Show("UNLEARN_SKILL", card.entry.name, nil, card.entry.skillLine) end
        end)
        ns.SetScript(card.unlearn, "OnEnter", "OnEnter Professions.lua:1654", function(self)
            self.muiBevel("hover")
            cross:SetVertexColor(unpack(RED_HOVER))
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Unlearn"], 1, 0.38, 0.38)
            GameTooltip:Show()
        end)
        ns.SetScript(card.unlearn, "OnLeave", "OnLeave Professions.lua:1661", function(self)
            self.muiBevel("normal")
            cross:SetVertexColor(unpack(RED))
            GameTooltip:Hide()
        end)
    else
        card.bar:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -12)
        card.bar:SetPoint("RIGHT", card, "RIGHT", -14, 0)
    end
    card.empty = UI.Text(card, 12, "LEFT", UI.MUTED)
    card.empty:SetPoint("LEFT", holder, "RIGHT", 10, 0)
    card.empty:SetText(L["No profession learned"])
    card.primary = primary
    overview.cards[slot] = card
    return card
end

local function FillCard(card, entry)
    card.entry = entry.name and entry or nil
    local has = card.entry ~= nil
    card.empty:SetShown(not has)
    card.name:SetShown(has)
    card.rankName:SetShown(has)
    card.bar:SetShown(has)
    if card.rankBar then card.rankBar:SetShown(has) end
    if card.unlearn then card.unlearn:SetShown(has) end
    card.icon:SetTexture(has and entry.icon or 134400)
    card.icon:SetDesaturated(not has)
    if card.primary then card.holder:SetShown(not has) end
    local atlas = has and ns.ProfessionBannerAtlas and ns.ProfessionBannerAtlas(entry.name)
    card.art:SetShown(atlas and true or false)
    card.atlas = atlas or nil
    if atlas then FillArt(card.art, atlas) end
    if not has then
        if not InCombatLockdown() then
            for _, button in ipairs(card.spells or {}) do button:Hide() end
        end
        return
    end
    card.name:SetText(entry.name)
    card.rankName:SetText(RankName(entry.maxRank))
    card.bar:SetMinMaxValues(0, math.max(entry.maxRank, 1))
    card.bar:SetValue(entry.rank)
    card.bar.text:SetText(RankText(entry.rank, entry.maxRank, entry.modifier))
    if card.rankBar then
        -- Blizzard-style bar replaces the plain one (same position and width)
        card.bar:SetAlpha(0)
        card.rankBar:SetProfession({ name = entry.name, rank = entry.rank, maxRank = entry.maxRank, skillLine = entry.skillLine, modifier = entry.modifier })
        card.rankBar:Show()
    end
    -- Profession spells as cards (secure attributes: out of combat only). Secondary professions skip
    -- the recipe spell, their icon opens it; primaries list it first.
    if InCombatLockdown() then return end
    ns.MirrorRect(overview.spellLayer, overview.frame)
    local spells = {}
    for i = 1, entry.numSpells do
        local item = C_SpellBook.GetSpellBookItemInfo(entry.spellOffset + i, Enum.SpellBookSpellBank.Player)
        if item and item.spellID and not item.isPassive then
            if item.spellID ~= entry.spellID then spells[#spells + 1] = item
            elseif card.primary then table.insert(spells, 1, item) end -- primary: recipe spell top left
        end
    end
    local shown = 0
    for _, item in ipairs(spells) do
        shown = shown + 1
        local button = SpellButton(card, shown)
        button.spellID = item.spellID
        button:SetAttribute("type", "spell")
        button:SetAttribute("spell", item.spellID)
        button.icon:SetTexture(item.iconID)
        button.text:SetText(item.name or "")
        -- Rank is already shown with the profession; just label it as an ability here
        local sub = item.spellID == entry.spellID and L["Open recipes"] or L["Ability"]
        button.sub:SetText(sub or "")
        button.text:ClearAllPoints()
        button.text:SetPoint(sub and "BOTTOMLEFT" or "LEFT", button.holder, "RIGHT", 10, sub and 1 or 0)
        button.text:SetPoint("RIGHT", button, "RIGHT", -8, 0)
        button:ClearAllPoints()
        if card.primary then
            button:SetWidth(236)
            button:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -32 - (shown - 1) * (SPELL_CARD_H + 6))
        else
            button:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 12 + (shown - 1) * (SPELL_CARD_H + 6))
            button:SetPoint("RIGHT", card, "RIGHT", -12, 0)
        end
        -- Compute position from the card, then anchor only to the layer (else the window turns protected)
        ns.MirrorRect(button, button, overview.spellLayer)
        button:Show()
    end
    for i = shown + 1, #(card.spells or {}) do card.spells[i]:Hide() end
end

-- Spell layer is only shown with the overview visible. The "[combat] hide" state driver is only
-- registered while the overview is open - otherwise it would show the layer on login or after
-- combat even without the window.
local function SyncSpellLayer()
    local layer = overview.spellLayer
    if not layer or InCombatLockdown() then return end
    local wanted = window and window:IsShown() and mode == "overview" or false
    if wanted and not layer.driven then
        RegisterStateDriver(layer, "visibility", "[combat] hide; show")
        layer.driven = true
    elseif not wanted and layer.driven then
        UnregisterStateDriver(layer, "visibility")
        layer.driven = nil
    end
    layer:SetShown(wanted)
end

-- Secondary row: three cards, plus one per extra profession (Poisons) - the row splits evenly
local function LayoutSecondaryRow(list)
    local slots = { 3, 4, 5 }
    for _, entry in ipairs(list) do
        if entry.slot > 5 then slots[#slots + 1] = entry.slot end
    end
    for _, slot in ipairs(EXTRA_SLOTS) do overview.cards[slot]:Hide() end
    local n = #slots
    local colW = (WIDTH - 2 * PAD - 10 * (n - 1)) / n
    for i, slot in ipairs(slots) do
        local card = overview.cards[slot]
        card:ClearAllPoints()
        card:SetSize(colW, 166)
        card:SetPoint("TOPLEFT", (i - 1) * (colW + 10), -20 - 2 * 152 - 26)
        card:Show()
    end
end

local function LayoutOverview()
    local list = Professions()
    LayoutSecondaryRow(list)
    local primaries, secondaries = 0, 0
    for _, entry in ipairs(list) do
        FillCard(overview.cards[entry.slot], entry)
        if entry.name then
            if entry.primary then primaries = primaries + 1 else secondaries = secondaries + 1 end
        end
    end
    window:SetNpc(nil, PROFESSIONS_BUTTON or TRADE_SKILLS or L["Professions"],
        L["%d primary · %d secondary professions"]:format(primaries, secondaries), "Interface\\Icons\\INV_Misc_Book_09")
end

-- Side tabs ------------------------------------------------------------------------------------

local function Tab(i)
    if tabs[i] then return tabs[i] end
    local UI = ns.UI
    local tab = CreateFrame("Button", nil, window)
    tab:SetSize(40, 40)
    tab:SetPoint("TOPLEFT", window, "TOPRIGHT", ns.SideTabX(), -60 - (i - 1) * 46)
    ns.AddSlotBackground(tab)
    ns.AddItemFrame(tab, nil, 2)
    tab.icon = tab:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(tab, tab.icon, nil, 2)
    tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tab.active = ns.AddBorder(tab, true, 2)
    for _, e in ipairs(tab.active) do e:SetVertexColor(unpack(UI.ACCENT)) end
    ns.SetScript(tab, "OnEnter", "OnEnter Professions.lua:1817", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.label or "", 1, 1, 1)
        if self.entry and not self.entry.hasRecipes then GameTooltip:AddLine(L["No recipes – use the spell on the overview."], 0.8, 0.8, 0.8, true) end
        GameTooltip:Show()
    end)
    ns.SetScript(tab, "OnLeave", "OnLeave Professions.lua:1823", function() GameTooltip:Hide() end)
    ns.SetScript(tab, "OnClick", "OnClick Professions.lua:1824", function(self)
        if self.overview then
            if tradeOpen then
                keepWindow = true
                C_TradeSkillUI.CloseTradeSkill()
            end
            mode = "overview"
            window.Refresh()
        elseif self.current and tradeOpen then -- the profession is open already
            mode = "recipes"
            window.Refresh()
        else
            mode = "recipes"
            OpenProfession(self.entry)
        end
    end)
    tabs[i] = tab
    return tab
end

local function LayoutTabs(currentName)
    local overviewTab = Tab(1)
    overviewTab.overview, overviewTab.label = true, L["Overview"]
    overviewTab.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    for _, e in ipairs(overviewTab.active) do e:SetShown(mode == "overview") end
    overviewTab.icon:SetDesaturated(mode ~= "overview") -- inactive tabs grey
    local n = 1
    for _, entry in ipairs(Professions()) do
        if entry.name then
            n = n + 1
            local tab = Tab(n)
            tab.entry, tab.label = entry, entry.name
            tab.icon:SetTexture(entry.icon)
            local active = mode == "recipes" and entry.name == currentName
            tab.current = entry.name == currentName
            tab.icon:SetDesaturated(not active or not entry.hasRecipes)
            tab.icon:SetAlpha(entry.hasRecipes and 1 or 0.5)
            for _, e in ipairs(tab.active) do e:SetShown(active) end
            tab:Show()
        end
    end
    for i = n + 1, #tabs do tabs[i]:Hide() end
    -- the crafting queue (all professions): a tab a little apart; it opens the queue window beside
    if QueueOn() and not recipe.queueTab then
        local tab = Tab(#tabs + 1)
        tabs[#tabs] = nil -- not one of the profession tabs
        tab.label = L["Queue"]
        tab.icon:SetTexture("Interface\\Icons\\inv_relics_hourglass")
        ns.SetScript(tab, "OnClick", "OnClick Professions.lua:1872", function() SetDock("queue", not DockOpen("queue")) end)
        tab.count = ns.UI.Text(tab, 11, "RIGHT")
        tab.count:SetPoint("BOTTOMRIGHT", -3, 3)
        recipe.queueTab = tab
    end
    local queueTab = recipe.queueTab
    if queueTab then
        queueTab:SetShown(QueueOn())
        queueTab:ClearAllPoints()
        queueTab:SetPoint("TOPLEFT", window, "TOPRIGHT", ns.SideTabX(), -60 - n * 46 - 12)
        local open = QueueShown()
        queueTab.icon:SetDesaturated(not open)
        for _, e in ipairs(queueTab.active) do e:SetShown(open and true or false) end
        local count = QueueOn() and ns.CraftQueue and ns.CraftQueue.Count() or 0
        queueTab.count:SetText(count > 0 and count or "")
    end
end

-- Build ------------------------------------------------------------------------------------------

local function LayoutRecipes()
    local UI = ns.UI
    local profession = CurrentProfession()
    if not profession then return end
    window:SetNpc(nil, profession.name, RankName(profession.maxRank), profession.icon)
    recipe.bar:SetMinMaxValues(0, math.max(profession.maxRank, 1))
    recipe.bar:SetValue(profession.rank)
    recipe.bar.text:SetText(profession.rank .. " / " .. profession.maxRank)
    if recipe.rankBar then recipe.rankBar:SetProfession(profession) end
    Banner(profession.name)
    if recipe.filterUpdate then recipe.filterUpdate() end -- filter icon green while a filter is on

    local groups, total, makeable, profitable = Recipes()
    recipe.capHint:SetShown(skillCapped)
    recipe.list:SetPoint("TOPLEFT", skillCapped and recipe.capHint or recipe.search, "BOTTOMLEFT", 0, skillCapped and -6 or -8)
    local y, r, h = 0, 0, 0
    local selected, first
    for _, group in ipairs(groups) do
        local key = group.favorites and "__fav" or group.key or group.name
        if group.name ~= "" then
            h = h + 1
            local header = Header(h)
            header.key = key
            header.text:SetText(group.name:upper())
            header.sign:SetText(IsCollapsed(key) and "+" or "−")
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", 0, -y)
            header:SetPoint("RIGHT", recipe.list.child, "RIGHT")
            header:Show()
            y = y + HEADER_H
        end
        if not IsCollapsed(key) then
            for _, entry in ipairs(group.entries) do
                r = r + 1
                local row = Row(r)
                row.entry = entry
                local info = entry.info
                row.icon:SetTexture(info.icon)
                row.name:SetText(info.name)
                row.name:SetTextColor(unpack(DIFFICULTY[info.relativeDifficulty or 3] or UI.TEXT))
                local skillAtlas = info.canSkillUp ~= false and SKILL_ATLAS[info.relativeDifficulty or 3]
                if info.disabled then
                    -- Disabled: lock icon like Blizzard, muted name
                    row.skill:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
                    row.name:SetTextColor(unpack(UI.MUTED))
                    skillAtlas = true
                elseif skillAtlas then
                    row.skill:SetAtlas(skillAtlas)
                end
                row.skill:SetShown(skillAtlas and true or false)
                row.name:SetPoint("LEFT", skillAtlas and row.skill or row.holder, "RIGHT", skillAtlas and 4 or 10, 0)
                -- profit only while the profit window is open (or sorted by profit): skilling stays calm
                local showProfit = DockOpen("profit") or ns.db.professionSort == "profit"
                -- only what you can make right now; where the rest is comes from the icons and their tooltips
                row.count:SetText(entry.count > 0 and (entry.count .. "×") or "")
                row.count:SetTextColor(unpack(UI.TEXT))
                if entry.profit and showProfit then
                    row.profit:SetText((entry.profit < 0 and "−" or "+") .. (ns.Craft and ns.Craft.Short(entry.profit) or ""))
                    row.profit:SetTextColor(unpack(entry.profit < 0 and LOSS_COLOR or PROFIT_COLOR))
                    row.profit:SetWidth(76)
                else
                    row.profit:SetText("")
                    row.profit:SetWidth(1)
                end
                -- status icons only while not craftable; packed from the right
                local last = row.profit
                for i, spec in ipairs(STATUS_ICONS) do
                    local icon = row.flags[i]
                    local on = entry.status and entry.status[spec.key] or false
                    icon:SetShown(on)
                    if on then
                        icon:ClearAllPoints()
                        icon:SetPoint("RIGHT", last, "LEFT", -5, 0)
                        last = icon
                    end
                end
                row.count:ClearAllPoints()
                row.count:SetPoint("RIGHT", last, "LEFT", -6, 0)
                row.star:SetShown(info.favorite and true or false)
                row.selected = entry.id == selectedID
                row.strip:SetShown(row.selected)
                ns.UI.CardTintState(row.tint, row.selected, row:IsMouseOver())
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("RIGHT", recipe.list.child, "RIGHT")
                row:Show()
                y = y + ROW_H + ROW_GAP
                if row.selected then selected = entry end
                first = first or entry
            end
        end
    end
    for i = r + 1, #rows do rows[i]:Hide() end
    for i = h + 1, #headers do headers[i]:Hide() end
    recipe.list:SetContentHeight(y)
    if not selected and first then -- select first recipe
        selectedID = first.id
        for i = 1, r do rows[i].selected = rows[i].entry.id == selectedID end
        LayoutRecipes()
        return
    end
    -- docks first (shown or not), then the queue: the details ask whether the recipe is part of it
    LayoutDocks()
    if ns.CraftQueue and ns.CraftQueue.Enabled() then
        UpdateQueue(profession) -- also when hidden: keeps the merchant box and the key binding up to date
    end
    UpdateDetail(selected)
    UpdateProfitDock(selected)
    local footer = L["%d recipes · %d makeable"]:format(total, makeable)
    if profitable > 0 then footer = footer .. " · " .. L["%d with profit"]:format(profitable) end
    recipe.footer:SetText(footer)
end

local function Layout()
    if not (window and window:IsShown()) then return end
    recipe.frame:SetShown(mode == "recipes")
    overview.frame:SetShown(mode == "overview")
    local current = mode == "recipes" and CurrentProfession()
    LayoutTabs(current and current.name)
    if mode == "recipes" then LayoutRecipes() elseif mode == "overview" then
        LayoutDocks() -- profit hides, the queue may stay
        if QueueShown() then UpdateQueue(nil) end
        LayoutOverview()
    end
    SyncSpellLayer()
end

local function Refresh()
    if pendingRefresh then return end
    pendingRefresh = true
    ns.After("Timer Professions.lua:2022", 0, function()
        pendingRefresh = nil
        Layout()
    end)
end

local function ResetFilters()
    if Has("SetRecipeItemNameFilter") then C_TradeSkillUI.SetRecipeItemNameFilter(nil) end
    if Has("SetOnlyShowMakeableRecipes") then C_TradeSkillUI.SetOnlyShowMakeableRecipes(false) end
    if Has("SetOnlyShowSkillUpRecipes") then C_TradeSkillUI.SetOnlyShowSkillUpRecipes(false) end
end

local function CreateFilter()
    local UI = ns.UI
    -- icon only like the map and friends filters; green while a filter is on
    local button = UI.IconButton(recipe.frame, "Filter", nil, 30)
    button.icon:SetSize(16, 16)
    local menu = CreateFrame("Frame", nil, recipe.frame)
    menu:SetSize(220, 1 * 28 + 12)
    menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -4)
    menu:SetFrameLevel(recipe.frame:GetFrameLevel() + 40)
    UI.Box(menu, ns.STYLE.panelColor, true)
    ns.RuneFrame(menu, { small = true })
    menu:Hide()
    local options = {
        { label = L["Only makeable"], get = "GetOnlyShowMakeableRecipes", set = "SetOnlyShowMakeableRecipes" },
    }
    local function Update()
        local any = false
        for _, entry in ipairs(options) do
            local on = Has(entry.get) and C_TradeSkillUI[entry.get]() or false
            entry.tick:SetShown(on)
            any = any or on
        end
        button.active = any
        button.icon:SetVertexColor(unpack(any and UI.ACCENT or UI.TEXT))
    end
    ns.HookScript(button, "OnEnter", "OnEnter Professions.lua:2059", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(FILTER or L["Filter"], 1, 1, 1)
        for _, entry in ipairs(options) do
            if Has(entry.get) and C_TradeSkillUI[entry.get]() then GameTooltip:AddLine(entry.label, 0.56, 0.8, 0.71) end
        end
        GameTooltip:Show()
    end)
    ns.HookScript(button, "OnLeave", "OnLeave Professions.lua:2067", function(self)
        GameTooltip:Hide()
        self.icon:SetVertexColor(unpack(self.active and UI.ACCENT or UI.TEXT))
    end)
    for i, entry in ipairs(options) do
        local row = CreateFrame("Button", nil, menu)
        row:SetHeight(28)
        row:SetPoint("TOPLEFT", 0, -6 - (i - 1) * 28)
        row:SetPoint("RIGHT", menu, "RIGHT")
        local hover = row:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        local box = CreateFrame("Frame", nil, row)
        box:SetSize(14, 14)
        box:SetPoint("LEFT", 12, 0)
        UI.CheckBg(box)
        entry.tick = UI.CheckFill(box) -- filled box when on, like the settings
        local text = UI.Text(row, 13, "LEFT")
        text:SetPoint("LEFT", box, "RIGHT", 10, 0)
        text:SetText(entry.label)
        ns.SetScript(row, "OnClick", "OnClick Professions.lua:2087", function()
            if not (Has(entry.get) and Has(entry.set)) then return end
            C_TradeSkillUI[entry.set](not C_TradeSkillUI[entry.get]())
            Update()
        end)
    end
    ns.SetScript(button, "OnClick", "OnClick Professions.lua:2093", function()
        Update()
        menu:SetShown(not menu:IsShown())
        GameTooltip:Hide()
    end)
    menu:RegisterEvent("GLOBAL_MOUSE_DOWN")
    ns.SetScript(menu, "OnEvent", "OnEvent Professions.lua:2099", function(self)
        if self:IsShown() and not self:IsMouseOver() and not button:IsMouseOver() then self:Hide() end
    end)
    recipe.filterUpdate = Update
    recipe.filterMenu = menu
    return button
end

local function CreateWindow()
    local UI = ns.UI
    window = ns.CreateNpcWindow("MeredanUIProfessions", WIDTH, ns.NPC_HEIGHT, "professions")
    window.Refresh = Refresh
    ns.RefreshProfessions = function() if window:IsShown() then Refresh() end end
    -- side tabs (40 + 6) and the docks right of them: neighbor windows keep clear
    window.extraRight = function()
        if not AnyDockOpen() then return 46 end
        return 46 + DOCK_GAP + 2 * ns.WindowFrameReach() + DOCK_W
    end
    ns.WatchBlizzardFrame(window, function()
        -- Only while a profession is open does Blizzard's parked frame drive our lifetime
        return mode == "recipes" and tradeOpen and ProfessionsFrame or nil
    end)
    local top = ns.NPC_HEADER_BOTTOM + 16

    -- Recipe page
    recipe.frame = CreateFrame("Frame", nil, window)
    recipe.frame:SetPoint("TOPLEFT", 0, -top)
    recipe.frame:SetPoint("BOTTOMRIGHT")
    recipe.rankBar = CreateRankBar(recipe.frame, LIST_W, 16) -- as wide as the search box below
    recipe.rankBar:SetPoint("TOPLEFT", PAD, 0)
    recipe.bar = CreateFrame("StatusBar", nil, recipe.frame)
    recipe.bar:SetSize(LIST_W, 16)
    recipe.bar:SetPoint("TOPLEFT", PAD, 0)
    recipe.bar:SetStatusBarTexture(ns.MEDIA .. "BarShade")
    recipe.bar:SetStatusBarColor(unpack(SKILL_BLUE))
    ns.UI.Groove(recipe.bar)
    recipe.bar.text = UI.Text(recipe.bar, 11, "CENTER")
    recipe.bar.text:SetPoint("CENTER")
    recipe.bar:SetShown(recipe.rankBar == nil)
    local filter = CreateFilter()
    filter:SetPoint("TOPRIGHT", -PAD, 6)
    -- sort (#53): what you can make now (default), Blizzard's categories, skill-up chance, profit
    local SORTS = { { value = "available", label = L["Available"] }, { value = "category", label = L["Category"] },
        { value = "skill", label = L["Skill-up"] }, { value = "profit", label = L["Profit"] } }
    local function SortLabel()
        local current = ns.db.professionSort or "available"
        for _, item in ipairs(SORTS) do if item.value == current then return L["Sort: %s"]:format(item.label) end end
    end
    local sort
    sort = UI.Button(recipe.frame, "", function()
        UI.OpenList(sort, SORTS, ns.db.professionSort or "available", function(value)
            ns.db.professionSort = value ~= "available" and value or nil
            sort.Text:SetText(SortLabel())
            window.Refresh()
        end)
    end, 180)
    sort:SetHeight(28)
    sort.Text:SetText(SortLabel())
    local sortChevron = UI.Icon(sort, "ChevronDown", 12, UI.MUTED)
    sortChevron:SetPoint("RIGHT", -8, 0)
    sort:SetPoint("RIGHT", filter, "LEFT", -8, 0)
    -- profit of the selected recipe: a check box like "track in quest log"; opens its window beside
    local profit = CreateFrame("Button", nil, recipe.frame)
    profit:SetHeight(28)
    profit:SetPoint("RIGHT", sort, "LEFT", -14, 0)
    local profitBox = CreateFrame("Frame", nil, profit)
    profitBox:SetSize(14, 14)
    profitBox:SetPoint("LEFT")
    UI.CheckBg(profitBox)
    profit.tick = UI.CheckFill(profitBox) -- filled box when on, like the settings
    profit.Text = UI.Text(profit, 12, "LEFT")
    profit.Text:SetPoint("LEFT", profitBox, "RIGHT", 8, 0)
    profit.Text:SetText(L["Show profit"])
    profit:SetWidth(22 + profit.Text:GetUnboundedStringWidth())
    ns.SetScript(profit, "OnClick", "OnClick Professions.lua:2173", function() SetDock("profit", not DockOpen("profit")) end)
    ns.SetScript(profit, "OnEnter", "OnEnter Professions.lua:2174", function(self)
        self.Text:SetTextColor(unpack(UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Show profit"], 1, 1, 1)
        GameTooltip:AddLine(L["Auction value, costs and profit of the selected recipe."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    ns.SetScript(profit, "OnLeave", "OnLeave Professions.lua:2181", function(self)
        self.Text:SetTextColor(unpack(UI.TEXT))
        GameTooltip:Hide()
    end)
    recipe.profitToggle = profit

    recipe.search = UI.EditBox(recipe.frame, 30)
    UI.AddClearButton(recipe.search)
    recipe.search:SetPoint("TOPLEFT", PAD, -30)
    recipe.search:SetWidth(LIST_W)
    local hint = UI.Text(recipe.search, 13, "LEFT", UI.MUTED)
    hint:SetPoint("LEFT", 10, 0)
    hint:SetPoint("RIGHT", -26, 0) -- long translations end with "…" before the X
    hint:SetWordWrap(false)
    hint:SetText(L["Search recipes"])
    ns.HookScript(recipe.search, "OnTextChanged", "OnTextChanged Professions.lua:2196", function(self)
        local text = self:GetText()
        hint:SetShown(text == "")
        if Has("SetRecipeItemNameFilter") then C_TradeSkillUI.SetRecipeItemNameFilter(text ~= "" and text or nil) end
    end)
    recipe.capHint = UI.Text(recipe.frame, 12, "LEFT", UI.ACCENT)
    recipe.capHint:SetPoint("TOPLEFT", recipe.search, "BOTTOMLEFT", 2, -8)
    recipe.capHint:SetWidth(LIST_W - 4)
    recipe.capHint:SetText(L["Skill capped – learn the next rank at a trainer"])
    recipe.capHint:Hide()
    recipe.list = UI.ScrollArea(recipe.frame)
    recipe.list:SetPoint("TOPLEFT", recipe.search, "BOTTOMLEFT", 0, -8)
    recipe.list:SetPoint("BOTTOMLEFT", PAD, 46)
    recipe.list:SetWidth(LIST_W - 8)
    recipe.list.child:SetWidth(LIST_W - 8)

    -- Details on the right
    local panel = CreateFrame("Frame", nil, recipe.frame)
    panel:SetPoint("TOPLEFT", recipe.search, "TOPRIGHT", 14, 0)
    panel:SetPoint("BOTTOMRIGHT", -PAD, 46)
    UI.Inset(panel)
    recipe.banner = CreateFrame("Frame", nil, panel)
    recipe.banner:SetPoint("TOPLEFT", 1, -1)
    recipe.banner:SetPoint("TOPRIGHT", -1, -1)
    recipe.banner:SetHeight(BANNER_H)
    recipe.banner:SetClipsChildren(true)
    recipe.banner.art = recipe.banner:CreateTexture(nil, "BACKGROUND")
    recipe.banner.art:SetAllPoints()
    recipe.banner.art:SetVertexColor(0.45, 0.45, 0.45)
    local line = recipe.banner:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(ns.PixelSize())
    line:SetColorTexture(0, 0, 0, 1)
    recipe.detail = CreateFrame("Frame", nil, panel)
    recipe.detail:SetAllPoints()
    recipe.empty = UI.Text(panel, 13, "CENTER", UI.MUTED)
    recipe.empty:SetPoint("CENTER", 0, -30)
    recipe.empty:SetText(L["No recipes."])
    -- docks right of the side tabs, switched by two buttons left of the close button
    CreateProfitDock()
    if ns.CraftQueue then CreateQueueDock() end -- queue: CraftQueue module
    local d = recipe
    d.iconButton = CreateFrame("Button", nil, d.detail)
    d.iconButton:SetSize(56, 56)
    -- icon, name and hints sit in the banner (top left), so reagents and profit get the room below
    d.iconButton:SetPoint("TOPLEFT", 16, -16)
    d.iconButton:SetFrameLevel(recipe.banner:GetFrameLevel() + 5)
    ns.AddSlotBackground(d.iconButton)
    ns.AddItemFrame(d.iconButton, nil, 2)
    d.icon = d.iconButton:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(d.iconButton, d.icon, nil, 2)
    d.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- how many one craft makes (#176), like the count on a stack: "3" or "2-4"
    d.made = ns.CreateText(d.iconButton, 14, "RIGHT", "OUTLINE")
    d.made:SetDrawLayer("OVERLAY", 7)
    d.made:SetPoint("BOTTOMRIGHT", -5, 5)
    ns.SetScript(d.iconButton, "OnEnter", "OnEnter Professions.lua:2253", function(self)
        if not d.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetRecipeResultItem then GameTooltip:SetRecipeResultItem(d.entry.id) elseif self.link then GameTooltip:SetHyperlink(self.link) end
        GameTooltip:Show()
        ShowCompare(GameTooltip)
        self:RegisterEvent("MODIFIER_STATE_CHANGED")
    end)
    ns.SetScript(d.iconButton, "OnLeave", "OnLeave Professions.lua:2261", function(self)
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")
        GameTooltip:Hide()
    end)
    ns.SetScript(d.iconButton, "OnEvent", "OnEvent Professions.lua:2265", function(self)
        if GameTooltip:IsOwned(self) then ShowCompare(GameTooltip) end
    end)
    ns.SetScript(d.iconButton, "OnClick", "OnClick Professions.lua:2268", function(self) if self.link and IsModifiedClick() then HandleModifiedItemClick(self.link) end end)
    d.starButton = CreateFrame("Button", nil, d.detail)
    d.starButton:SetSize(26, 26)
    d.starButton:SetPoint("TOPRIGHT", -10, -10)
    d.starButton:SetFrameLevel(recipe.banner:GetFrameLevel() + 5)
    UI.Box(d.starButton, { 0, 0, 0, 0.55 })
    d.star = UI.Icon(d.starButton, "Star", 16, UI.MUTED)
    d.star:SetPoint("CENTER")
    ns.SetScript(d.starButton, "OnClick", "OnClick Professions.lua:2276", function()
        if d.entry then C_TradeSkillUI.SetRecipeFavorite(d.entry.id, not d.entry.info.favorite) end
    end)
    ns.SetScript(d.starButton, "OnEnter", "OnEnter Professions.lua:2279", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Favorite"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(d.starButton, "OnLeave", "OnLeave Professions.lua:2284", function() GameTooltip:Hide() end)
    d.name = UI.Text(d.detail, 17, "LEFT")
    d.name:SetPoint("TOPLEFT", d.iconButton, "TOPRIGHT", 14, -2)
    d.name:SetPoint("RIGHT", -56, 0) -- clear of the favorite star
    d.hint = UI.Text(d.detail, 12, "LEFT", UI.MUTED)
    d.hint:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -4)
    d.require = UI.Text(d.detail, 12, "LEFT", UI.MUTED)
    d.require:SetPoint("TOPLEFT", d.hint, "BOTTOMLEFT", 0, -6)
    d.require:SetPoint("RIGHT", -16, 0)
    -- everything below the banner scrolls when it doesn't fit (recipes with many reagents)
    d.body = UI.ScrollArea(d.detail)
    d.body:SetPoint("TOPLEFT", recipe.banner, "BOTTOMLEFT", 15, -12)
    d.body:SetPoint("BOTTOMRIGHT", d.detail, "BOTTOMRIGHT", -20, 84)
    local body = d.body.child
    d.desc = UI.Text(body, 12, "LEFT", { 0.79, 0.78, 0.75 })
    d.desc:SetPoint("TOPLEFT", 0, 0)
    d.desc:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    d.desc:SetWordWrap(true)
    d.desc:SetSpacing(2)
    d.matsLabel = UI.Heading(body, 12, "LEFT")
    d.matsLabel:SetPoint("TOPLEFT", d.desc, "BOTTOMLEFT", 0, -12)
    d.matsLabel:SetText(L["Reagents"])
    d.mats = {}
    -- Bottom row: amount (− box +), create all, queue, create; above it the progress bar while
    -- crafting (else the "track in quest log" box)
    d.create = UI.Button(d.detail, "", function()
        d.amountBox:ClearFocus() -- applies a typed number
        Craft(amount)
    end, 110)
    d.create:SetHeight(30)
    d.create:SetPoint("BOTTOMRIGHT", -14, 14)
    ns.HookScript(d.create, "OnEnter", "OnEnter Professions.lua:2315", function(self)
        local step = d.runsQueue and recipe.nextStep
        if not step then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Runs the queue"], 1, 1, 1)
        GameTooltip:AddLine(L["Step %d: create %d× %s"]:format(step.index, step.casts, step.name or ""), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    ns.HookScript(d.create, "OnLeave", "OnLeave Professions.lua:2323", function(self)
        GameTooltip:Hide()
        self.Text:SetTextColor(unpack((d.canCraft or d.runsQueue) and ns.UI.ACCENT or ns.UI.MUTED)) -- the bevel resets it
    end)
    local minus = UI.Button(d.detail, "−", function()
        d.amountBox:ClearFocus()
        amount = math.max(1, amount - 1)
        UpdateDetail(d.entry)
    end, 26)
    minus:SetHeight(30)
    minus:SetPoint("BOTTOMLEFT", 14, 14)
    -- Amount: type a number (Enter or click elsewhere applies it); counts down while crafting
    local box = CreateFrame("EditBox", nil, d.detail)
    box:SetSize(44, 30)
    box:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(4)
    box:SetJustifyH("CENTER")
    box:SetFont(ns.STYLE.font, ns.FontPx(13), "")
    box:SetTextColor(unpack(UI.TEXT))
    UI.Groove(box)
    d.amountBox = box
    local plus = UI.Button(d.detail, "+", function()
        d.amountBox:ClearFocus()
        amount = amount + 1
        UpdateDetail(d.entry)
    end, 26)
    plus:SetHeight(30)
    plus:SetPoint("LEFT", box, "RIGHT", 4, 0)
    d.createAll = UI.Button(d.detail, "", function() if d.entry then Craft(d.entry.count) end end, 84)
    d.createAll:SetHeight(30)
    d.createAll:SetPoint("LEFT", plus, "RIGHT", 8, 0)
    -- Queue row (#53, #172): its own line under the create row, a divider on top; the hourglass of
    -- the queue tab as its label. Add N = the amount, Add all = like Skillet (see QueueAllCount)
    d.queueRow = CreateFrame("Frame", nil, d.detail)
    d.queueRow:SetHeight(24)
    d.queueRow:SetPoint("BOTTOMLEFT", 14, 14)
    d.queueRow:SetPoint("BOTTOMRIGHT", -14, 14)
    local divider = d.queueRow:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(0.17, 0.16, 0.13, 1)
    divider:SetHeight(1)
    divider:SetPoint("BOTTOMLEFT", d.queueRow, "TOPLEFT", 0, 10)
    divider:SetPoint("BOTTOMRIGHT", d.queueRow, "TOPRIGHT", 0, 10)
    local queueIcon = UI.Icon(d.queueRow, "Hourglass", 12, UI.MUTED)
    queueIcon:SetPoint("LEFT", 0, 0)
    local queueLabel = UI.Text(d.queueRow, 12, "LEFT", UI.MUTED)
    queueLabel:SetPoint("LEFT", queueIcon, "RIGHT", 6, 0)
    queueLabel:SetText(L["Queue"])
    local function QueueAdd(casts)
        d.amountBox:ClearFocus()
        local profession = CurrentProfession()
        if not (d.entry and profession and ns.CraftQueue and casts > 0) then return end
        ns.CraftQueue.Add(profession.skillLine, d.entry.id, casts)
        ns.db.professionQueueDock = true -- show where it went
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        window.Refresh()
    end
    d.queueAll = UI.Button(d.queueRow, "", function() QueueAdd(d.queueAllCount or 0) end, 84)
    d.queueAll:SetHeight(24)
    d.queueAll:SetPoint("RIGHT", 0, 0)
    d.queueAdd = UI.Button(d.queueRow, "", function() QueueAdd(amount) end, 60)
    d.queueAdd:SetHeight(24)
    d.queueAdd:SetPoint("RIGHT", d.queueAll, "LEFT", -6, 0)
    ns.HookScript(d.queueAdd, "OnEnter", "OnEnter Professions.lua:queueAdd", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Add to queue"], 1, 1, 1)
        GameTooltip:AddLine(L["Missing intermediates are queued too."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    ns.HookScript(d.queueAdd, "OnLeave", "OnLeave Professions.lua:queueAdd", function() GameTooltip:Hide() end)
    ns.HookScript(d.queueAll, "OnEnter", "OnEnter Professions.lua:queueAll", function(self)
        if (d.queueAllCount or 0) == 0 then self.Text:SetTextColor(unpack(UI.MUTED)) end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Queue all you can make (%d)"]:format(d.queueAllCount or 0), 1, 1, 1)
        GameTooltip:AddLine(L["Counts your bags and bank. Missing intermediates are queued too."], 0.6, 0.6, 0.6, true)
        if d.queueAllSource == "vendor" then
            GameTooltip:AddLine(L["Includes reagents you can buy from vendors."], 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end)
    ns.HookScript(d.queueAll, "OnLeave", "OnLeave Professions.lua:queueAll", function(self)
        if (d.queueAllCount or 0) == 0 then self.Text:SetTextColor(unpack(UI.MUTED)) end -- the button resets it
        GameTooltip:Hide()
    end)
    -- the create row sits above the queue row, or at the bottom when there is no queue
    function d.PlaceRows(queue)
        local y = queue and 58 or 14
        minus:SetPoint("BOTTOMLEFT", 14, y)
        d.create:SetPoint("BOTTOMRIGHT", -14, y)
        d.body:SetPoint("BOTTOMRIGHT", d.detail, "BOTTOMRIGHT", -20, 84 + y - 14)
        d.queueRow:SetShown(queue)
    end
    -- progress of a run (Create, Create all or a queue step): text and bar, smooth across all items
    d.progress = CreateFrame("Frame", nil, d.detail)
    d.progress:SetHeight(26)
    d.progress:SetPoint("BOTTOMLEFT", minus, "TOPLEFT", 0, 10)
    d.progress:SetPoint("RIGHT", d.create, "RIGHT")
    d.progress:Hide()
    d.progress.text = UI.Text(d.progress, 11, "LEFT", UI.MUTED)
    d.progress.text:SetPoint("TOPLEFT")
    d.progress.bar = CreateFrame("StatusBar", nil, d.progress)
    d.progress.bar:SetHeight(8)
    d.progress.bar:SetPoint("BOTTOMLEFT")
    d.progress.bar:SetPoint("BOTTOMRIGHT")
    d.progress.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    d.progress.bar:SetStatusBarColor(unpack(UI.ACCENT))
    d.progress.bar:SetMinMaxValues(0, 1)
    UI.Groove(d.progress.bar)
    local driver = CreateFrame("Frame", nil, recipe.frame)
    driver:Hide()
    ns.SetOnUpdate(driver, "OnUpdate Professions.lua:2434", function()
        if idleSince and GetTime() - idleSince > IDLE_LIMIT then return StopCountdown() end
        local pct, current, total = CraftProgress()
        if d.progress:IsShown() then
            d.progress.bar:SetValue(pct)
            d.progress.text:SetText(L["Creating %d of %d"]:format(current, total))
        end
        local bar = docks.queue and docks.queue:IsShown() and docks.queue.runningBar
        if bar and bar:IsVisible() then bar:SetValue(pct) end
    end)
    function d.ShowAmount()
        driver:SetShown(crafting ~= nil)
        local running = crafting and d.entry and d.entry.id == crafting
        d.progress:SetShown(running and true or false)
        d.track:SetShown(not running and d.trackable or false)
        if running then
            box:ClearFocus()
            box:EnableMouse(false)
            box:SetText(math.max(CraftLeft(), 0))
            box:SetTextColor(unpack(UI.ACCENT))
        else
            box:EnableMouse(true)
            box:SetTextColor(unpack(UI.TEXT))
            if box:HasFocus() then return end
            box:SetText(amount)
        end
        box:SetCursorPosition(0)
    end
    local function ApplyTyped()
        local typed = tonumber(box:GetText())
        if typed and typed > 0 then amount = typed end
        if d.entry then UpdateDetail(d.entry) else d.ShowAmount() end
    end
    ns.SetScript(box, "OnEnterPressed", "OnEnterPressed Professions.lua:2467", box.ClearFocus)
    ns.SetScript(box, "OnEscapePressed", "OnEscapePressed Professions.lua:2468", function(self)
        self:SetText(amount) -- discard the typed number
        self:ClearFocus()
    end)
    ns.SetScript(box, "OnEditFocusGained", "OnEditFocusGained Professions.lua:2472", function(self)
        self:HighlightText()
        self:RegisterEvent("GLOBAL_MOUSE_DOWN")
    end)
    ns.SetScript(box, "OnEditFocusLost", "OnEditFocusLost Professions.lua:2476", function(self)
        self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
        self:HighlightText(0, 0)
        ApplyTyped()
    end)
    ns.SetScript(box, "OnEvent", "OnEvent Professions.lua:2481", function(self) -- click outside the box applies the number
        if not self:IsMouseOver() then self:ClearFocus() end
    end)
    d.track = CreateFrame("Button", nil, d.detail)
    d.track:SetSize(260, 18)
    d.track:SetPoint("BOTTOMLEFT", minus, "TOPLEFT", 0, 14)
    local trackBox = CreateFrame("Frame", nil, d.track)
    trackBox:SetSize(14, 14)
    trackBox:SetPoint("LEFT")
    UI.CheckBg(trackBox)
    d.trackTick = UI.CheckFill(trackBox) -- filled box when on, like the settings
    local trackText = UI.Text(d.track, 12, "LEFT", UI.MUTED)
    trackText:SetPoint("LEFT", trackBox, "RIGHT", 8, 0)
    trackText:SetText(L["Track in quest log (missing reagents)"])
    ns.SetScript(d.track, "OnClick", "OnClick Professions.lua:2495", function()
        if not d.entry then return end
        C_TradeSkillUI.SetRecipeTracked(d.entry.id, not C_TradeSkillUI.IsRecipeTracked(d.entry.id, false), false)
        UpdateDetail(d.entry)
    end)
    recipe.footer = UI.Text(recipe.frame, 12, "LEFT", UI.MUTED)
    recipe.footer:SetPoint("BOTTOMLEFT", PAD, 20)
    local footerHint = UI.Text(recipe.frame, 12, "RIGHT", UI.MUTED)
    footerHint:SetPoint("BOTTOMRIGHT", -PAD, 20)
    footerHint:SetText(L["Right-click: favorite · Shift-click: into chat"])

    -- Overview page
    overview.frame = CreateFrame("Frame", nil, window)
    overview.frame:SetPoint("TOPLEFT", PAD, -top)
    overview.frame:SetPoint("BOTTOMRIGHT", -PAD, 16)
    overview.cards = {}
    overview.spellLayer = CreateFrame("Frame", "MeredanUIProfessionSpells", UIParent, "SecureHandlerStateTemplate")
    ns.FollowFrame(overview.spellLayer, overview.frame) -- not SetAllPoints (see Core.lua)
    ns.StackLayer(overview.spellLayer, window)
    overview.spellLayer:Hide()
    local primaryLabel = UI.Heading(overview.frame, 12, "LEFT")
    primaryLabel:SetPoint("TOPLEFT")
    primaryLabel:SetText(L["Primary professions"])
    for slot = 1, 2 do
        local card = Card(slot)
        card:SetHeight(144)
        card:SetPoint("TOPLEFT", 0, -20 - (slot - 1) * 152)
        card:SetPoint("RIGHT", overview.frame, "RIGHT")
    end
    local secondaryLabel = UI.Heading(overview.frame, 12, "LEFT")
    secondaryLabel:SetPoint("TOPLEFT", 0, -20 - 2 * 152 - 6)
    secondaryLabel:SetText(L["Secondary professions"])
    for slot = 3, 7 do Card(slot) end -- placed by LayoutSecondaryRow
    local overviewHint = UI.Text(overview.frame, 11, "LEFT", UI.MUTED)
    overviewHint:SetPoint("BOTTOMLEFT", 0, 4)
    overviewHint:SetText(L["Click a profession icon to open its recipes · buttons cast the spell (Fishing …)"])

    ns.HookScript(window, "OnShow", "OnShow Professions.lua:2532", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        Layout()
    end)
    ns.HookScript(window, "OnHide", "OnHide Professions.lua:2536", function()
        SyncSpellLayer()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
        recipe.filterMenu:Hide()
        recipe.search:SetText("")
        ResetFilters()
        if tradeOpen then C_TradeSkillUI.CloseTradeSkill() end
    end)
end

-- Open/close -----------------------------------------------------------------------------------

local function ShowOverview()
    if not window then CreateWindow() end
    mode = "overview"
    if window:IsShown() then Refresh() else window:Show() end
end

-- The overview has secure spell buttons, so the window counts as protected and cannot be shown or
-- hidden in combat - defer until combat ends
local function Blocked(fn)
    if InCombatLockdown() and window and window:IsProtected() then
        ns.AfterCombat(fn)
        return true
    end
end

local function Toggle()
    if Blocked(Toggle) then return end
    if window and window:IsShown() then
        window:Hide()
    else
        ShowOverview()
    end
end
ns.ToggleProfessions = Toggle

ns:On("PLAYER_LOGIN", "Professions.lua:2573", function()
    if not Enabled() then return end
    CreateWindow()
    -- Park Blizzard's frame invisibly once its load-on-demand addon loads. Opening a profession in
    -- combat loads it there, and reparenting the protected frame is blocked then: invisible right
    -- away (alpha may change in combat), parked once combat ends.
    local function Park()
        if not ProfessionsFrame then return end
        if InCombatLockdown() then
            pcall(ProfessionsFrame.SetAlpha, ProfessionsFrame, 0)
            return ns.AfterCombat(Park)
        end
        ProfessionsFrame:SetParent(hidden)
        ProfessionsFrame:SetAlpha(1)
    end
    EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", Park)
    -- K and the micro button open our window directly (overview)
    local toggle = CreateFrame("Button", "MeredanUIProfessionsToggle", UIParent)
    ns.SetScript(toggle, "OnClick", "OnClick Professions.lua:2591", Toggle)
    local function BindKeys()
        if InCombatLockdown() then return ns.AfterCombat(BindKeys) end
        ClearOverrideBindings(toggle)
        for _, key in ipairs({ GetBindingKey("TOGGLEPROFESSIONBOOK") }) do
            SetOverrideBindingClick(toggle, false, key, "MeredanUIProfessionsToggle", "LeftButton")
        end
    end
    BindKeys()
    ns:On("UPDATE_BINDINGS", "Professions.lua:2600", BindKeys)
    if ProfessionMicroButton then ns.SetScript(ProfessionMicroButton, "OnClick", "OnClick Professions.lua:2601", Toggle) end

    ns:On("TRADE_SKILL_SHOW", "Professions.lua:2603", function()
        tradeOpen = true
        mode = "recipes"
        selectedID, amount = pendingSelect, 1
        pendingSelect = nil
        local function Open()
            if Blocked(Open) then return end
            if window:IsShown() then Refresh() else window:Show() end
        end
        ns.After("Timer Professions.lua:2612", 0, Open)
    end)
    ns:On("TRADE_SKILL_CLOSE", "Professions.lua:2614", function()
        tradeOpen = false
        ns.After("Timer Professions.lua:2616", 0.1, function()
            if tradeOpen then return end -- switched to another profession
            if keepWindow then
                keepWindow = nil
                return
            end
            if mode == "recipes" and window:IsShown() and not (InCombatLockdown() and window:IsProtected()) then window:Hide() end
        end)
    end)
    ns:On("TRADE_SKILL_DATA_SOURCE_CHANGED", "Professions.lua:2625", function() selectedID = nil; Refresh() end)
    -- key binding: craft the next queue step (Bindings.xml)
    local stepKey = CreateFrame("Button", "MeredanUIQueueStep", UIParent)
    ns.SetScript(stepKey, "OnClick", "OnClick Professions.lua:2628", CraftNextStep)
    for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do -- search buttons on the shopping list
        ns:On(event, "Professions.lua:2630", function() ns.After("Timer Professions.lua:2630", 0.2, function() if window:IsShown() then Refresh() end end) end)
    end
    for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_INTERRUPTED" }) do
        ns:On(event, "Professions.lua:2634", OnCraftCast)
    end
    ns:On("UPDATE_TRADESKILL_CAST_STOPPED", "Professions.lua:2636", function() -- the run ended (out of reagents, cancelled)
        ns.After("Timer Professions.lua:2637", 1, function() if crafting and not casting then StopCountdown() end end)
    end)
    ns:On("TRADE_SKILL_LIST_UPDATE", "Professions.lua:2639", function()
        if C_TradeSkillUI.IsDataSourceChanging and C_TradeSkillUI.IsDataSourceChanging() then return end
        if window:IsShown() then Refresh() end
    end)
    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "TRADE_SKILL_FAVORITES_CHANGED", "TRACKED_RECIPE_UPDATE",
        "SKILL_LINES_CHANGED", "UPDATE_TRADESKILL_CAST_STOPPED" }) do
        ns:On(event, "Professions.lua:2645", function() if window:IsShown() then Refresh() end end)
    end
    -- item data arrives in bursts (dozens per second in cities): one refresh once it settles
    local itemInfoPending
    local function ItemDataArrived()
        if itemInfoPending or not window:IsShown() then return end
        itemInfoPending = true
        ns.After("Timer Professions.lua:2652", 0.3, function()
            itemInfoPending = nil
            if window:IsShown() then Refresh() end
        end)
    end
    ns:On("GET_ITEM_INFO_RECEIVED", "Professions.lua:2657", ItemDataArrived)
    OnItemLoaded = ItemDataArrived -- KnownName's item callbacks
    -- After combat the state driver shows the spell layer again - resync with the window
    ns:On("PLAYER_REGEN_ENABLED", "Professions.lua:2660", function()
        ns.After("Timer Professions.lua:2661", 0, SyncSpellLayer)
        if window:IsShown() then Refresh() end
    end)
end)
