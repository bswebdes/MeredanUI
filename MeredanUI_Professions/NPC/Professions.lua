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
        ns.Hook("Hook Professions.lua:80", bar.Mask, "SetWidth", function(_, w) clip:SetWidth(math.max(w or 0, 0.01)) end)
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
        self.text:SetText(data.skillLevel .. " / " .. data.maxSkillLevel)
        Apply(self)
    end
    -- New width: recompute the mask
    ns.SetScript(holder, "OnSizeChanged", "OnSizeChanged Professions.lua:124", function(self) Apply(self, true) end)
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
local mode                 -- "overview", "recipes" or "queue" (the open profession's queue, #60)
local tradeOpen            -- Blizzard has a profession open (TRADE_SKILL_SHOW ... CLOSE)
local keepWindow           -- recipes -> overview switch: closing the trade skill must not close the window
local selectedID, amount = nil, 1
local recipe, overview = {}, {}
local rows, headers, collapsed = {}, {}, {}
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
    local entryIcon, skillLine
    for _, entry in ipairs(Professions()) do
        if entry.name == info.professionName or entry.skillLine == info.profession then
            entryIcon, skillLine = entry.icon, entry.skillLine
            if maxRank == 0 then rank, maxRank = entry.rank, entry.maxRank end -- Forever sometimes returns 0/0
        end
    end
    return { name = info.professionName or "", rank = rank, maxRank = maxRank, icon = entryIcon, skillLine = skillLine }
end

local function CategoryName(id)
    local info = id and C_TradeSkillUI.GetCategoryInfo(id)
    if not info then return "", 0 end
    -- Category directly above the recipe, as Blizzard shows it
    return info.name or "", info.uiOrder or 0
end

-- Sort modes (#53): Blizzard's categories, by skill-up chance, by profit
local SKILL_GROUPS = { [0] = "Sure skill point", [1] = "Usually a skill point", [2] = "Rarely a skill point", [3] = "No skill point" }

local function GroupOf(entry, mode)
    local info = entry.info
    if mode == "skill" then
        local bucket = (info.canSkillUp == false) and 3 or (info.relativeDifficulty or 3)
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
    local mode = ns.db.professionSort or "category"
    local craft = ns.db.professionCraftInfo ~= false and ns.Craft or nil
    if craft or (ns.CraftQueue and ns.CraftQueue.Enabled()) then
        -- index over all learned recipes (not only the filtered ones): intermediates count even
        -- when a search hides them
        -- (and they go into the recipe book for the shared queue, #60)
        local all = Has("GetAllRecipeIDs") and C_TradeSkillUI.GetAllRecipeIDs() or C_TradeSkillUI.GetFilteredRecipeIDs()
        local profession = CurrentProfession()
        ns.Craft.BeginPass(all, profession and profession.skillLine)
    end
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
            local name, uiOrder = GroupOf(entry, mode)
            if not groups[name] then
                groups[name] = { name = name, order = uiOrder, entries = {} }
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
    end
    if #favorites > 0 then table.insert(order, 1, { name = L["Favorites"], entries = favorites, favorites = true }) end
    return order, total, makeable, profitable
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
                name = C_Item.GetItemNameByID(itemID), icon = C_Item.GetItemIconByID(itemID) }
        end
    end
    return list
end

-- Recipe list -----------------------------------------------------------------------------------

-- Hover on a status icon: what it means, then one line per missing reagent with a short summary
-- (alts are added up: ten alts stay one line; who has how many is in the item tooltip)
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
            local name = C_Item.GetItemNameByID(r.itemID) or ("#" .. r.itemID)
            local parts = {}
            if flag.key == "alt" then
                if r.bank > 0 then parts[#parts + 1] = L["Bank %d"]:format(r.bank) end
                local alts = craft.AltCount(r.itemID)
                if alts > 0 then parts[#parts + 1] = L["Alts %d"]:format(alts) end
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
    -- what the three numbers mean (#60); motion only, clicks still reach the row
    local countHit = CreateFrame("Frame", nil, row)
    countHit:SetAllPoints(row.count)
    countHit:SetMouseClickEnabled(false)
    ns.SetScript(countHit, "OnEnter", "OnEnter Professions.lua:374", function()
        local e = row.entry
        if not (e and e.stock) then return end
        GameTooltip:SetOwner(countHit, "ANCHOR_TOP")
        GameTooltip:SetText(L["Craftable"], 1, 1, 1)
        GameTooltip:AddDoubleLine(L["From your bags"], e.count, 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(L["With bank and alts"], e.stock, 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(L["Buying vendor reagents too"], e.vendor == math.huge and "∞" or e.vendor, 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(countHit, "OnLeave", "OnLeave Professions.lua:384", function() GameTooltip:Hide() end)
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
        ns.SetScript(flag, "OnEnter", "OnEnter Professions.lua:396", StatusTooltip)
        ns.SetScript(flag, "OnLeave", "OnLeave Professions.lua:397", function() GameTooltip:Hide() end)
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
    ns.SetScript(row, "OnEnter", "OnEnter Professions.lua:410", function(self) ns.UI.CardTintState(self.tint, self.selected, true) end)
    ns.SetScript(row, "OnLeave", "OnLeave Professions.lua:411", function(self) ns.UI.CardTintState(self.tint, self.selected, false) end)
    ns.SetScript(row, "OnClick", "OnClick Professions.lua:412", function(self, button)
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
    ns.SetScript(header, "OnClick", "OnClick Professions.lua:441", function(self)
        collapsed[self.key] = not collapsed[self.key] or nil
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
    ns.SetScript(card, "OnEnter", "OnEnter Professions.lua:587", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    ns.SetScript(card, "OnLeave", "OnLeave Professions.lua:593", function() GameTooltip:Hide() end)
    ns.SetScript(card, "OnClick", "OnClick Professions.lua:594", function(self)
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

local function UpdateDetail(entry)
    local UI = ns.UI
    local d = recipe
    d.detail:SetShown(entry ~= nil)
    d.empty:SetShown(entry == nil)
    if not entry then return end
    local id, info = entry.id, entry.info
    local output = Has("GetRecipeOutputItemData") and C_TradeSkillUI.GetRecipeOutputItemData(id) or nil
    d.icon:SetTexture((output and output.icon) or info.icon)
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
    -- profit (#53): cheapest material cost, auction value, cut, profit
    local rowsUsed = math.ceil(#mats / 2)
    d.profitLabel:ClearAllPoints()
    d.profitLabel:SetPoint("TOPLEFT", d.matsLabel, "BOTTOMLEFT", 0, -6 - rowsUsed * (MAT_H + MAT_GAP) - 8)
    local profit = ns.Craft and not info.isGatheringRecipe and ns.Craft.Profit(id) or nil
    local money = ns.AH and ns.AH.Money or GetMoneyString
    local showProfit = #mats > 0 and CraftInfo() ~= nil and not info.isGatheringRecipe
    d.profitLabel:SetShown(showProfit)
    d.profitAge:SetShown(showProfit)
    d.profitBox:SetShown(showProfit)
    d.profitAge:SetText(ns.AH and L["from your auction scan"] or "")
    -- icons instead of labels, the names are in the tooltips:
    --   [gold] value  [down] cut  [hammer] materials      = profit
    --                             [bag]    still to buy   = profit with your materials
    local craftCost = ns.Craft and ns.Craft.Cost(id)
    local toBuy = ns.Craft and ns.Craft.ToBuy(id)
    local auction = ns.Craft and ns.Craft.Value(id)
    local cells, results = d.profitCells, d.profitResults
    local function Cost(cell, amount, sign)
        if amount then
            cell.text:SetText((sign and amount > 0 and "−" or "") .. money(math.floor(amount)))
            cell.text:SetTextColor(unpack(UI.TEXT))
        else
            cell.text:SetText("–")
            cell.text:SetTextColor(unpack(UI.MUTED))
        end
        cell:SetWidth(cell.icon:GetWidth() + 5 + cell.text:GetUnboundedStringWidth())
    end
    Cost(cells.auction, auction)
    Cost(cells.cut, auction and math.floor(auction * 0.05), true)
    Cost(cells.mats, craftCost, true)
    Cost(cells.buy, toBuy, true)
    local function Result(result, amount)
        if amount then
            result.text:SetText((amount < 0 and "−" or "+") .. money(math.abs(amount)))
            result.text:SetTextColor(unpack(amount < 0 and LOSS_COLOR or PROFIT_COLOR))
        else
            result.text:SetText("–")
            result.text:SetTextColor(unpack(UI.MUTED))
        end
        result:SetWidth(result.text:GetUnboundedStringWidth() + 2)
    end
    Result(results[1], profit)
    Result(results[2], (auction and toBuy) and math.floor(auction * 0.95 - toBuy) or nil)
    -- scroll range: everything below the banner (many reagents scroll instead of running into the buttons)
    local bottomElement = showProfit and d.profitBox or (#mats > 0 and d.mats[#mats]) or d.desc
    local top, bottom = d.body.child:GetTop(), bottomElement:GetBottom()
    d.body:SetContentHeight(top and bottom and (top - bottom + 4) or 0)
    for i = #mats + 1, #d.mats do d.mats[i]:Hide() end
    d.matsLabel:SetShown(#mats > 0)
    -- Track, amount, create
    local tracked = Has("IsRecipeTracked") and C_TradeSkillUI.IsRecipeTracked(id, false)
    d.trackTick:SetShown(tracked and true or false)
    d.track:SetShown(Has("SetRecipeTracked") and #mats > 0 and not info.isGatheringRecipe)
    local craftable = entry.count
    local canCraft = info.craftable ~= false and not info.disabled and craftable > 0 and not missing
        and not (cooldown and cooldown > 0) and not info.isGatheringRecipe
    -- the amount is not capped at what the bags allow: queue 5 even with reagents for 1 (#60);
    -- Create makes as many as possible
    amount = math.max(1, amount)
    d.ShowAmount()
    d.createAll.Text:SetText(L["Create all (%d)"]:format(craftable))
    d.createAll:SetShown(info.canCreateMultiple ~= false and not info.isGatheringRecipe)
    d.createAll.Text:SetTextColor(unpack(canCraft and UI.TEXT or UI.MUTED))
    d.create.Text:SetText(info.abilityVerb ~= "" and info.abilityVerb or (CREATE_PROFESSION or L["Create"]))
    -- part of the queue: Create works the queue off, intermediates first (#60)
    d.runsQueue = (recipe.inQueue and recipe.inQueue[id] and recipe.nextStep and not recipe.nextStep.open) and true or false
    d.create.Text:SetTextColor(unpack((canCraft or d.runsQueue) and UI.ACCENT or UI.MUTED))
    d.canCraft = canCraft
    d.entry = entry
    d.queueAdd:SetShown(ns.CraftQueue and ns.CraftQueue.Enabled() and #mats > 0 and not info.isGatheringRecipe and true or false)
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
    ns.After("Timer Professions.lua:775", IDLE_LIMIT + 0.5, function()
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
        if ns.CraftQueue and ns.CraftQueue.OnCrafted(crafting) and window then window.Refresh() end
        casting, idleSince = false, GetTime()
        if craftDone >= craftTotal then return StopCountdown() end
    else -- STOP (comes with SUCCEEDED or INTERRUPTED, order not fixed)
        casting = false
        idleSince = idleSince or GetTime()
    end
    recipe.ShowAmount()
end

-- Crafting queue (#53) ---------------------------------------------------------------------------

local QROW_H, QUEUE_GAP = 48, 6 -- two text lines with air between them
local nextStep -- { id, casts } the craft button and the key binding start

local function QueueRow(kind, i)
    local q = recipe.queue
    local pool = kind == "step" and q.steps or q.buys
    if pool[i] then return pool[i] end
    local UI = ns.UI
    local row = CreateFrame("Button", nil, (kind == "step" and q.stepList or q.buyList).child)
    row:SetHeight(QROW_H)
    row.bg = UI.Card(row)
    local x = 6
    if kind == "step" then
        row.num = UI.Text(row, 12, "CENTER", UI.MUTED)
        row.num:SetPoint("LEFT", 4, 0)
        row.num:SetWidth(18)
        x = 26
    end
    local holder = CreateFrame("Frame", nil, row)
    holder:SetSize(32, 32)
    holder:SetPoint("LEFT", x, 0)
    ns.AddItemFrame(holder, nil, 2)
    row.icon = holder:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(holder, row.icon, nil, 2)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.action = UI.IconButton(row, kind == "step" and "Close" or "Search", nil, 20)
    row.action:SetPoint("RIGHT", -8, 0)
    row.name = UI.Text(row, 12, "LEFT")
    row.name:SetPoint("BOTTOMLEFT", holder, "RIGHT", 10, 3)
    row.name:SetPoint("RIGHT", row.action, "LEFT", -6, 0)
    row.name:SetWordWrap(false)
    if kind == "buy" then -- where to get it: icons with numbers
        row.sources = SourceRow(row)
        row.sources:SetPoint("TOPLEFT", holder, "RIGHT", 10, -4)
        row.sources:SetPoint("RIGHT", row.action, "LEFT", -6, 0)
    else
        row.sub = UI.Text(row, 10, "LEFT", UI.MUTED)
        row.sub:SetPoint("TOPLEFT", holder, "RIGHT", 10, -4)
        row.sub:SetPoint("RIGHT", row.action, "LEFT", -6, 0)
        row.sub:SetWordWrap(false)
    end
    ns.SetScript(row, "OnEnter", "OnEnter Professions.lua:857", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    ns.SetScript(row, "OnLeave", "OnLeave Professions.lua:863", function() GameTooltip:Hide() end)
    pool[i] = row
    return row
end

local function ItemName(itemID) return C_Item.GetItemNameByID(itemID) or ("#" .. itemID) end

-- recipes of the open profession that are part of the queue (queued or an intermediate step)
local inQueue = {}
local stayOnQueue    -- the queue page opened a profession: stay on the page when it shows
local pendingSelect  -- recipe to select once its profession has opened (row click on the queue page)

local function ProfessionOf(skillLine)
    for _, entry in ipairs(Professions()) do
        if entry.skillLine == skillLine then return entry end
    end
end

-- profession header between the steps (one queue for all professions, #60)
local function QueueHeader(i)
    local q = recipe.queue
    q.heads = q.heads or {}
    if q.heads[i] then return q.heads[i] end
    local head = ns.UI.Heading(q.stepList.child, 11, "LEFT")
    head:SetTextColor(unpack(ns.UI.MUTED))
    q.heads[i] = head
    return head
end

local function UpdateQueue(profession)
    local Q = ns.CraftQueue
    if not (Q and ns.Craft) then return end -- queue lives in the CraftQueue module
    local UI, q = ns.UI, recipe.queue
    local openSkill = tradeOpen and profession and profession.skillLine
    local steps, shopping = Q.Plan()
    wipe(inQueue)
    for _, step in ipairs(steps) do
        if step.skill == openSkill then inQueue[step.id] = true end
    end
    recipe.inQueue = inQueue
    q.stepsLabel:SetText(L["Steps"] .. "  |cff8a918e" .. (#steps == 1 and L["1 step"] or L["%d steps"]:format(#steps)) .. "|r")
    q.stepsLabel:SetShown(#steps > 0)
    q.clear:SetShown(#steps > 0)
    q.empty:SetShown(#steps == 0)
    nextStep = nil
    local position = {}
    for i, step in ipairs(steps) do position[step] = i end
    local function ForSteps(step) -- "for step 3" / "for steps 3, 5"
        local list = {}
        for _, user in ipairs(step.users or {}) do list[#list + 1] = position[user] end
        table.sort(list)
        if #list == 0 then return L["Intermediate"] end
        if #list == 1 then return L["Intermediate for step %d"]:format(list[1]) end
        return L["Intermediate for steps %s"]:format(table.concat(list, ", "))
    end
    local y, h, lastSkill = 0, 0, false
    for i, step in ipairs(steps) do
        if step.skill ~= lastSkill then -- the profession changes: header
            lastSkill = step.skill
            h = h + 1
            local head = QueueHeader(h)
            local prof = ProfessionOf(step.skill)
            head:SetText(prof and prof.name or L["Professions"])
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 4, -(y + (y > 0 and 6 or 0)))
            head:Show()
            y = y + (y > 0 and 6 or 0) + 18
        end
        local row = QueueRow("step", i)
        local isOpen = step.skill == openSkill
        local info = isOpen and C_TradeSkillUI.GetRecipeInfo(step.id) or nil
        local outputID = ns.Craft.Output(step.id)
        row.itemID = outputID
        row.recipeID = step.id
        row.skill = step.skill
        row.num:SetText(i)
        row.icon:SetTexture(info and info.icon or (outputID and C_Item.GetItemIconByID(outputID)))
        local name = info and info.name or (outputID and C_Item.GetItemNameByID(outputID)) or ""
        row.name:SetText(step.casts .. "× " .. name)
        row.name:SetTextColor(unpack(info and DIFFICULTY[info.relativeDifficulty or 3] or UI.TEXT))
        local craftable = isOpen and Has("GetCraftableCount") and C_TradeSkillUI.GetCraftableCount(step.id) or 0
        local canNow = step.ready and craftable > 0 and info and not info.disabled
        local status
        if #step.missing > 0 then
            local parts = {}
            for _, m in ipairs(step.missing) do parts[#parts + 1] = m.count .. "× " .. ItemName(m.itemID) end
            status = "|cffff5a4a" .. table.concat(parts, ", ") .. "|r" -- red says "missing" already
        elseif canNow then
            status = "|cff8ecbb4" .. L["Ready"] .. "|r"
        else
            status = step.goal and L["Waiting for the steps before"] or ForSteps(step)
        end
        if step.ready and not isOpen and #step.missing == 0 then
            local prof = ProfessionOf(step.skill)
            status = "|cff8ecbb4" .. L["Ready"] .. "|r · " .. L["in %s"]:format(prof and prof.name or "")
        end
        if canNow and not step.goal then status = status .. " · " .. ForSteps(step) end
        row.sub:SetText(status)
        if not nextStep then
            if canNow then
                nextStep = { id = step.id, casts = math.min(step.casts, craftable), name = name, index = i }
            elseif step.ready and not isOpen and #step.missing == 0 and ProfessionOf(step.skill) then
                -- the next step belongs to another profession: the button opens it
                nextStep = { open = step.skill, name = ProfessionOf(step.skill).name, index = i }
            end
        end
        -- only recipes you queued can be removed; intermediates follow them
        row.action:SetShown(step.goal and true or false)
        ns.SetScript(row.action, "OnClick", "OnClick Professions.lua:971", function()
            Q.Remove(step.id)
            window.Refresh()
        end)
        ns.SetScript(row.action, "OnEnter", "OnEnter Professions.lua:975", function(self)
            self.icon:SetVertexColor(unpack(UI.ACCENT))
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Remove from queue"], 1, 1, 1)
            GameTooltip:Show()
        end)
        ns.SetScript(row.action, "OnLeave", "OnLeave Professions.lua:981", function(self) self.icon:SetVertexColor(unpack(UI.TEXT)) GameTooltip:Hide() end)
        ns.SetScript(row, "OnClick", "OnClick Professions.lua:982", function(self) -- open the recipe (and its profession)
            if tradeOpen and self.skill == (CurrentProfession() or {}).skillLine then
                selectedID, amount, mode = self.recipeID, 1, "recipes"
                window.Refresh()
            elseif self.skill then
                pendingSelect = self.recipeID
                C_TradeSkillUI.OpenTradeSkill(self.skill)
            end
        end)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", q.stepList.child, "RIGHT")
        row:Show()
        y = y + QROW_H + QUEUE_GAP
    end
    for i = #steps + 1, #q.steps do q.steps[i]:Hide() end
    for i = h + 1, #(q.heads or {}) do q.heads[i]:Hide() end
    q.stepList:SetContentHeight(y)
    -- shopping list
    local showBuy = #steps > 0
    q.buyLabel:SetShown(showBuy)
    q.buyNone:SetShown(showBuy and #shopping == 0)
    local ahOpen = ns.AH and ns.AH.window and ns.AH.window:IsShown()
    y = 0
    for i, item in ipairs(shopping) do
        local row = QueueRow("buy", i)
        row.itemID = item.itemID
        row.icon:SetTexture(C_Item.GetItemIconByID(item.itemID))
        row.name:SetText(item.count .. "× " .. ItemName(item.itemID))
        row.sources:SetParts(SourceParts(item.itemID, false))
        row.action:SetShown(ahOpen and true or false)
        ns.SetScript(row.action, "OnClick", "OnClick Professions.lua:1013", function() ns.AH.SearchFor(ItemName(item.itemID)) end)
        ns.SetScript(row.action, "OnEnter", "OnEnter Professions.lua:1014", function(self)
            self.icon:SetVertexColor(unpack(UI.ACCENT))
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Search in the auction house"], 1, 1, 1)
            GameTooltip:Show()
        end)
        ns.SetScript(row.action, "OnLeave", "OnLeave Professions.lua:1020", function(self) self.icon:SetVertexColor(unpack(UI.TEXT)) GameTooltip:Hide() end)
        ns.SetScript(row, "OnClick", "OnClick Professions.lua:1021", function(self)
            if IsModifiedClick() then
                local _, link = C_Item.GetItemInfo(self.itemID)
                if link then HandleModifiedItemClick(link) end
            end
        end)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", q.buyList.child, "RIGHT")
        row:Show()
        y = y + QROW_H + QUEUE_GAP
    end
    for i = #shopping + 1, #q.buys do q.buys[i]:Hide() end
    q.buyList:SetContentHeight(y)
    -- totals and the craft button
    local cost, profit = Q.Totals(shopping)
    local money = ns.AH and ns.AH.Money or GetMoneyString
    q.cost:SetShown(#steps > 0)
    q.profit:SetShown(#steps > 0 and profit ~= nil)
    q.cost:SetText(L["Still to buy: %s"]:format(cost and (cost > 0 and money(math.floor(cost)) or L["nothing"]) or L["no price"]))
    if profit then
        local color = profit < 0 and "|cffd46b59" or "|cff8ecbb4"
        q.profit:SetText(L["Profit: %s"]:format(color .. (profit < 0 and "−" or "+") .. money(math.abs(math.floor(profit))) .. "|r"))
    end
    q.craft:SetShown(#steps > 0)
    if nextStep and nextStep.open then
        q.craft.Text:SetText(L["Step %d: open %s"]:format(nextStep.index, nextStep.name or ""))
        q.craft.Text:SetTextColor(unpack(UI.ACCENT))
    elseif nextStep then
        q.craft.Text:SetText(L["Step %d: create %d× %s"]:format(nextStep.index, nextStep.casts, nextStep.name or ""))
        q.craft.Text:SetTextColor(unpack(UI.ACCENT))
    else
        q.craft.Text:SetText(L["Nothing to craft yet"])
        q.craft.Text:SetTextColor(unpack(UI.MUTED))
    end
    recipe.nextStep = nextStep
    return #steps > 0
end

local function CraftNextStep()
    if not (window and window:IsShown() and (mode == "recipes" or mode == "queue") and nextStep) then return end
    if nextStep.open then -- another profession's turn: open it and stay on the queue page
        stayOnQueue = mode == "queue"
        C_TradeSkillUI.OpenTradeSkill(nextStep.open)
        return
    end
    if crafting and casting then return end -- a run is going on
    CraftRecipeID(nextStep.id, nextStep.casts)
end
ns.CraftNextQueueStep = CraftNextStep

local function UpdateQueueButton(profession)
    local Q = ns.CraftQueue
    local on = Q and Q.Enabled()
    recipe.queueToggle:SetShown(on and true or false)
    if not on then return end
    local n = Q.Count()
    recipe.queueToggle.Text:SetText(n)
    recipe.queueToggle.countColor = n > 0 and ns.UI.ACCENT or ns.UI.MUTED
    recipe.queueToggle.Text:SetTextColor(unpack(recipe.queueToggle.countColor))
end

-- Queue page (#60): its own side tab while a profession is open. Steps on the left, shopping list
-- on the right, totals and the step button below.
local function CreateQueuePage(top) -- mui:needs CraftQueue
    local UI, Q = ns.UI, ns.CraftQueue
    local q = CreateFrame("Frame", nil, window)
    q:SetPoint("TOPLEFT", 0, -top)
    q:SetPoint("BOTTOMRIGHT")
    q:Hide()
    q.steps, q.buys = {}, {}
    local colW = (WIDTH - 2 * PAD - 14) / 2
    q.stepsLabel = UI.Heading(q, 12, "LEFT")
    q.stepsLabel:SetPoint("TOPLEFT", PAD, -4)
    q.buyLabel = UI.Heading(q, 12, "LEFT")
    q.buyLabel:SetPoint("TOPLEFT", PAD + colW + 14, -4)
    q.buyLabel:SetText(L["Shopping list"])
    q.clear = UI.IconButton(q, "Broom", function()
        Q.Clear()
        window.Refresh()
    end, 22)
    q.clear:SetPoint("TOPRIGHT", -PAD, 0)
    ns.HookScript(q.clear, "OnEnter", "OnEnter Professions.lua:1103", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Clear queue"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(q.clear, "OnLeave", "OnLeave Professions.lua:1108", function() GameTooltip:Hide() end)
    q.empty = UI.Text(q, 13, "CENTER", UI.MUTED)
    q.empty:SetPoint("CENTER", 0, 20)
    q.empty:SetWidth(360)
    q.empty:SetText(L["The queue is empty. Pick a recipe and click the hourglass next to the amount."])
    local function List(left)
        local list = UI.ScrollArea(q)
        list:SetPoint("TOPLEFT", left, -30)
        list:SetPoint("BOTTOMLEFT", left, 66)
        list:SetWidth(colW)
        list.child:SetWidth(colW - 8)
        return list
    end
    q.stepList = List(PAD)
    q.buyList = List(PAD + colW + 14)
    q.buyNone = UI.Text(q, 12, "LEFT", UI.MUTED)
    q.buyNone:SetPoint("TOPLEFT", q.buyList, "TOPLEFT", 4, -4)
    q.buyNone:SetText(L["Nothing to buy."])
    q.craft = UI.Button(q, "", CraftNextStep, 10)
    q.craft:SetHeight(32)
    q.craft:SetWidth(colW)
    q.craft:SetPoint("BOTTOMRIGHT", -PAD, 20)
    ns.HookScript(q.craft, "OnEnter", "OnEnter Professions.lua:1130", function(self)
        local key = GetBindingKey("CLICK MeredanUIQueueStep:LeftButton")
        if not key then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Key binding: %s"]:format(GetBindingText(key)), 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(q.craft, "OnLeave", "OnLeave Professions.lua:1137", function(self)
        GameTooltip:Hide()
        self.Text:SetTextColor(unpack(nextStep and UI.ACCENT or UI.MUTED)) -- the bevel resets it
    end)
    q.cost = UI.Text(q, 12, "LEFT", UI.MUTED)
    q.cost:SetPoint("BOTTOMLEFT", PAD, 38)
    q.profit = UI.Text(q, 12, "LEFT", UI.MUTED)
    q.profit:SetPoint("TOPLEFT", q.cost, "BOTTOMLEFT", 0, -4)
    recipe.queue = q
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
    ns.SetScript(button, "OnDragStart", "OnDragStart Professions.lua:1165", function(self)
        if self.spellID and not InCombatLockdown() then C_Spell.PickupSpell(self.spellID) end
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
    ns.HookScript(button, "OnEnter", "OnEnter Professions.lua:1191", function(self)
        bg:SetColorTexture(1, 1, 1, 0.04)
        if self.spellID then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(self.spellID)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Drag onto an action bar to place it there."], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end
    end)
    ns.HookScript(button, "OnLeave", "OnLeave Professions.lua:1201", function()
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
    ns.SetScript(card, "OnSizeChanged", "OnSizeChanged Professions.lua:1219", function(self) if self.atlas then FillArt(self.art, self.atlas) end end)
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
    ns.SetScript(holder, "OnClick", "OnClick Professions.lua:1237", function() OpenProfession(card.entry) end)
    -- Dragging the icon picks up the profession's recipe spell for the action bar
    holder:RegisterForDrag("LeftButton")
    ns.SetScript(holder, "OnDragStart", "OnDragStart Professions.lua:1240", function()
        local entry = card.entry
        if entry and entry.spellID and not InCombatLockdown() then C_Spell.PickupSpell(entry.spellID) end
    end)
    ns.SetScript(holder, "OnEnter", "OnEnter Professions.lua:1244", function(self)
        if not (card.entry and card.entry.hasRecipes) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- The recipe spell may be named differently from the profession - append it then
        local spellName = card.entry.spellID and C_Spell.GetSpellName(card.entry.spellID)
        local extra = spellName and spellName ~= card.entry.name and (" (" .. spellName .. ")") or ""
        GameTooltip:SetText(L["Open recipes"] .. extra, 1, 1, 1)
        GameTooltip:AddLine(L["Drag onto an action bar to place it there."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ns.SetScript(holder, "OnLeave", "OnLeave Professions.lua:1254", function() GameTooltip:Hide() end)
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
        ns.SetScript(card.unlearn, "OnClick", "OnClick Professions.lua:1288", function()
            if card.entry then StaticPopup_Show("UNLEARN_SKILL", card.entry.name, nil, card.entry.skillLine) end
        end)
        ns.SetScript(card.unlearn, "OnEnter", "OnEnter Professions.lua:1291", function(self)
            self.muiBevel("hover")
            cross:SetVertexColor(unpack(RED_HOVER))
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Unlearn"], 1, 0.38, 0.38)
            GameTooltip:Show()
        end)
        ns.SetScript(card.unlearn, "OnLeave", "OnLeave Professions.lua:1298", function(self)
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
    card.bar.text:SetText(entry.rank .. " / " .. entry.maxRank)
    if card.rankBar then
        -- Blizzard-style bar replaces the plain one (same position and width)
        card.bar:SetAlpha(0)
        card.rankBar:SetProfession({ name = entry.name, rank = entry.rank, maxRank = entry.maxRank, skillLine = entry.skillLine })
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
    ns.SetScript(tab, "OnEnter", "OnEnter Professions.lua:1454", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.label or "", 1, 1, 1)
        if self.entry and not self.entry.hasRecipes then GameTooltip:AddLine(L["No recipes – use the spell on the overview."], 0.8, 0.8, 0.8, true) end
        GameTooltip:Show()
    end)
    ns.SetScript(tab, "OnLeave", "OnLeave Professions.lua:1460", function() GameTooltip:Hide() end)
    ns.SetScript(tab, "OnClick", "OnClick Professions.lua:1461", function(self)
        if self.overview then
            if tradeOpen then
                keepWindow = true
                C_TradeSkillUI.CloseTradeSkill()
            end
            mode = "overview"
            window.Refresh()
        elseif self.current and tradeOpen then -- back from the queue page: the profession is open already
            mode = "recipes"
            window.Refresh()
        else
            mode = "recipes" -- leaving the queue page: the profession opens on its recipes
            OpenProfession(self.entry)
        end
    end)
    tabs[i] = tab
    return tab
end

local queueTab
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
    -- queue of the open profession (#60): its own tab, a little apart from the professions
    local Q = ns.CraftQueue
    local showQueue = Q and Q.Enabled() and true or false
    if not queueTab and showQueue then
        queueTab = Tab(#tabs + 1)
        tabs[#tabs] = nil -- not one of the profession tabs
        queueTab.label = L["Queue"]
        queueTab.icon:SetTexture("Interface\\Icons\\inv_relics_hourglass")
        ns.SetScript(queueTab, "OnClick", "OnClick Professions.lua:1512", function()
            mode = "queue"
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            window.Refresh()
        end)
        queueTab.count = ns.UI.Text(queueTab, 11, "RIGHT")
        queueTab.count:SetPoint("BOTTOMRIGHT", -3, 3)
    end
    if queueTab then
        queueTab:SetShown(showQueue)
        if showQueue then
            queueTab:ClearAllPoints()
            queueTab:SetPoint("TOPLEFT", window, "TOPRIGHT", ns.SideTabX(), -60 - n * 46 - 12)
            local active = mode == "queue"
            queueTab.icon:SetDesaturated(not active)
            for _, e in ipairs(queueTab.active) do e:SetShown(active) end
            local count = Q.Count()
            queueTab.count:SetText(count > 0 and count or "")
        end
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
    local y, r, h = 0, 0, 0
    local selected, first
    for _, group in ipairs(groups) do
        local key = group.favorites and "__fav" or group.name
        if group.name ~= "" then
            h = h + 1
            local header = Header(h)
            header.key = key
            header.text:SetText(group.name:upper())
            header.sign:SetText(collapsed[key] and "+" or "−")
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", 0, -y)
            header:SetPoint("RIGHT", recipe.list.child, "RIGHT")
            header:Show()
            y = y + HEADER_H
        end
        if not collapsed[key] then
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
                -- [bags/bank+alts/vendor] like Skillet (#60); only the first while the others add nothing
                local stock, vendor = entry.stock or entry.count, entry.vendor or entry.count
                if stock > entry.count or vendor > entry.count then
                    row.count:SetText("[" .. entry.count .. "/" .. stock .. "/" .. (vendor == math.huge and "∞" or vendor) .. "]")
                else
                    row.count:SetText(entry.count > 0 and ("[" .. entry.count .. "]") or "")
                end
                if entry.profit then
                    row.profit:SetText((entry.profit < 0 and "−" or "+") .. (ns.Craft and ns.Craft.Short(entry.profit) or ""))
                    row.profit:SetTextColor(unpack(entry.profit < 0 and LOSS_COLOR or PROFIT_COLOR))
                else
                    row.profit:SetText("")
                end
                -- status icons only while not craftable; packed from the right
                local last = row.profit
                for i, spec in ipairs(STATUS_ICONS) do
                    local icon = row.flags[i]
                    local on = entry.status and entry.status[spec.key] or false
                    icon:SetShown(on)
                    if on then
                        icon:ClearAllPoints()
                        icon:SetPoint("RIGHT", last, last == row.profit and "LEFT" or "LEFT", -5, 0)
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
    -- queue first: the details ask whether the recipe is part of it (Create runs the queue)
    if ns.CraftQueue and ns.CraftQueue.Enabled() then
        UpdateQueue(profession) -- also when hidden: keeps the merchant box up to date
    end
    UpdateDetail(selected)
    UpdateQueueButton(profession)
    local footer = L["%d recipes · %d makeable"]:format(total, makeable)
    if profitable > 0 then footer = footer .. " · " .. L["%d with profit"]:format(profitable) end
    recipe.footer:SetText(footer)
end

-- Queue page of the open profession (#60)
local function LayoutQueue()
    if not (ns.CraftQueue and ns.CraftQueue.Enabled()) then
        mode = tradeOpen and "recipes" or "overview"
        return false
    end
    local profession = tradeOpen and CurrentProfession() or nil
    if profession and ns.Craft then -- live data of the open profession (the others come from the recipe book)
        local all = Has("GetAllRecipeIDs") and C_TradeSkillUI.GetAllRecipeIDs() or C_TradeSkillUI.GetFilteredRecipeIDs()
        ns.Craft.BeginPass(all, profession.skillLine)
    end
    local n = ns.CraftQueue.Count()
    window:SetNpc(nil, L["Queue"], n == 1 and L["1 craft queued"] or L["%d crafts queued"]:format(n),
        "Interface\\Icons\\inv_relics_hourglass")
    UpdateQueue(profession)
    return true
end

local function Layout()
    if not (window and window:IsShown()) then return end
    recipe.frame:SetShown(mode == "recipes")
    overview.frame:SetShown(mode == "overview")
    if recipe.queue then recipe.queue:SetShown(mode == "queue") end -- queue page: CraftQueue module
    local current = (mode == "recipes" or mode == "queue") and CurrentProfession()
    LayoutTabs(current and current.name)
    if mode == "queue" and not LayoutQueue() then return Layout() end
    if mode == "recipes" then LayoutRecipes() elseif mode == "overview" then LayoutOverview() end
    SyncSpellLayer()
end

local function Refresh()
    if pendingRefresh then return end
    pendingRefresh = true
    ns.After("Timer Professions.lua:1679", 0, function()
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
    menu:SetSize(220, 2 * 28 + 12)
    menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -4)
    menu:SetFrameLevel(recipe.frame:GetFrameLevel() + 40)
    UI.Box(menu, ns.STYLE.panelColor, true)
    ns.RuneFrame(menu, { small = true })
    menu:Hide()
    local options = {
        { label = L["Only with skill point"], get = "GetOnlyShowSkillUpRecipes", set = "SetOnlyShowSkillUpRecipes" },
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
    ns.HookScript(button, "OnEnter", "OnEnter Professions.lua:1717", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(FILTER or L["Filter"], 1, 1, 1)
        for _, entry in ipairs(options) do
            if Has(entry.get) and C_TradeSkillUI[entry.get]() then GameTooltip:AddLine(entry.label, 0.56, 0.8, 0.71) end
        end
        GameTooltip:Show()
    end)
    ns.HookScript(button, "OnLeave", "OnLeave Professions.lua:1725", function(self)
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
        ns.SetScript(row, "OnClick", "OnClick Professions.lua:1745", function()
            if not (Has(entry.get) and Has(entry.set)) then return end
            C_TradeSkillUI[entry.set](not C_TradeSkillUI[entry.get]())
            Update()
        end)
    end
    ns.SetScript(button, "OnClick", "OnClick Professions.lua:1751", function()
        Update()
        menu:SetShown(not menu:IsShown())
        GameTooltip:Hide()
    end)
    menu:RegisterEvent("GLOBAL_MOUSE_DOWN")
    ns.SetScript(menu, "OnEvent", "OnEvent Professions.lua:1757", function(self)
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
    window.extraRight = 46 -- side tabs (40 + 6): neighbor windows keep clear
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
    -- sort (#53): Blizzard's categories, skill-up chance, profit
    local SORTS = { { value = "category", label = L["Category"] }, { value = "skill", label = L["Skill-up"] },
        { value = "profit", label = L["Profit"] } }
    local function SortLabel()
        local current = ns.db.professionSort or "category"
        for _, item in ipairs(SORTS) do if item.value == current then return L["Sort: %s"]:format(item.label) end end
    end
    local sort
    sort = UI.Button(recipe.frame, "", function()
        UI.OpenList(sort, SORTS, ns.db.professionSort or "category", function(value)
            ns.db.professionSort = value ~= "category" and value or nil
            sort.Text:SetText(SortLabel())
            window.Refresh()
        end)
    end, 180)
    sort:SetHeight(28)
    sort.Text:SetText(SortLabel())
    local sortChevron = UI.Icon(sort, "ChevronDown", 12, UI.MUTED)
    sortChevron:SetPoint("RIGHT", -8, 0)
    sort:SetPoint("RIGHT", filter, "LEFT", -8, 0)
    -- crafting queue (#53): opens the queue page (side tab)
    recipe.queueToggle = UI.Button(recipe.frame, "", function()
        mode = "queue"
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        window.Refresh()
    end, 56)
    recipe.queueToggle:SetHeight(28)
    recipe.queueToggle:SetPoint("RIGHT", sort, "LEFT", -8, 0)
    local queueIcon = UI.Icon(recipe.queueToggle, "Hourglass", 14)
    queueIcon:SetPoint("LEFT", 10, 0)
    recipe.queueToggle.Text:ClearAllPoints()
    recipe.queueToggle.Text:SetPoint("LEFT", queueIcon, "RIGHT", 6, 0)
    ns.HookScript(recipe.queueToggle, "OnEnter", "OnEnter Professions.lua:1826", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Queue"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(recipe.queueToggle, "OnLeave", "OnLeave Professions.lua:1831", function(self)
        GameTooltip:Hide()
        if self.countColor then self.Text:SetTextColor(unpack(self.countColor)) end -- the bevel resets it
    end)
    recipe.queueToggle.focusEdges = ns.AddBorder(recipe.queueToggle, true)
    for _, e in ipairs(recipe.queueToggle.focusEdges) do
        e:SetVertexColor(unpack(UI.ACCENT))
        e:Hide()
    end

    recipe.search = UI.EditBox(recipe.frame, 30)
    UI.AddClearButton(recipe.search)
    recipe.search:SetPoint("TOPLEFT", PAD, -30)
    recipe.search:SetWidth(LIST_W)
    local hint = UI.Text(recipe.search, 13, "LEFT", UI.MUTED)
    hint:SetPoint("LEFT", 10, 0)
    hint:SetPoint("RIGHT", -26, 0) -- long translations end with "…" before the X
    hint:SetWordWrap(false)
    hint:SetText(L["Search recipes"])
    ns.HookScript(recipe.search, "OnTextChanged", "OnTextChanged Professions.lua:1850", function(self)
        local text = self:GetText()
        hint:SetShown(text == "")
        if Has("SetRecipeItemNameFilter") then C_TradeSkillUI.SetRecipeItemNameFilter(text ~= "" and text or nil) end
    end)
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
    if ns.CraftQueue then CreateQueuePage(top) end -- queue: CraftQueue module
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
    ns.SetScript(d.iconButton, "OnEnter", "OnEnter Professions.lua:1896", function(self)
        if not d.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetRecipeResultItem then GameTooltip:SetRecipeResultItem(d.entry.id) elseif self.link then GameTooltip:SetHyperlink(self.link) end
        GameTooltip:Show()
        ShowCompare(GameTooltip)
        self:RegisterEvent("MODIFIER_STATE_CHANGED")
    end)
    ns.SetScript(d.iconButton, "OnLeave", "OnLeave Professions.lua:1904", function(self)
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")
        GameTooltip:Hide()
    end)
    ns.SetScript(d.iconButton, "OnEvent", "OnEvent Professions.lua:1908", function(self)
        if GameTooltip:IsOwned(self) then ShowCompare(GameTooltip) end
    end)
    ns.SetScript(d.iconButton, "OnClick", "OnClick Professions.lua:1911", function(self) if self.link and IsModifiedClick() then HandleModifiedItemClick(self.link) end end)
    d.starButton = CreateFrame("Button", nil, d.detail)
    d.starButton:SetSize(26, 26)
    d.starButton:SetPoint("TOPRIGHT", -10, -10)
    d.starButton:SetFrameLevel(recipe.banner:GetFrameLevel() + 5)
    UI.Box(d.starButton, { 0, 0, 0, 0.55 })
    d.star = UI.Icon(d.starButton, "Star", 16, UI.MUTED)
    d.star:SetPoint("CENTER")
    ns.SetScript(d.starButton, "OnClick", "OnClick Professions.lua:1919", function()
        if d.entry then C_TradeSkillUI.SetRecipeFavorite(d.entry.id, not d.entry.info.favorite) end
    end)
    ns.SetScript(d.starButton, "OnEnter", "OnEnter Professions.lua:1922", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Favorite"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.SetScript(d.starButton, "OnLeave", "OnLeave Professions.lua:1927", function() GameTooltip:Hide() end)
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
    -- profit box (#53)
    d.profitLabel = UI.Heading(body, 12, "LEFT")
    d.profitLabel:SetText(L["Profit"])
    d.profitAge = UI.Text(body, 10, "LEFT", UI.MUTED)
    d.profitAge:SetPoint("LEFT", d.profitLabel, "RIGHT", 8, 0)
    d.profitBox = CreateFrame("Frame", nil, body)
    d.profitBox:SetPoint("TOPLEFT", d.profitLabel, "BOTTOMLEFT", 0, -6)
    d.profitBox:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    -- full material value (the list compares by it) plus what you still have to buy: your own
    -- materials can be sold too, so both profits are shown. Icons instead of labels (tooltips name
    -- them); row 2 swaps the material value for what's still to buy, right under it.
    local ROW1, ROW2 = -16, -42 -- row centres
    d.profitBox:SetHeight(58)
    UI.Card(d.profitBox)
    local function Cell(icon, color, title, text)
        local cell = CreateFrame("Frame", nil, d.profitBox)
        cell:SetHeight(20)
        cell.icon = UI.Icon(cell, icon, 14, color)
        cell.icon:SetPoint("LEFT")
        cell.text = UI.Text(cell, 12, "LEFT")
        cell.text:SetPoint("LEFT", cell.icon, "RIGHT", 5, 0)
        ns.SetScript(cell, "OnEnter", "OnEnter Professions.lua:1970", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(title, 1, 1, 1)
            GameTooltip:AddLine(text, 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        ns.SetScript(cell, "OnLeave", "OnLeave Professions.lua:1976", function() GameTooltip:Hide() end)
        return cell
    end
    local cells = {
        auction = Cell("Gold", { 0.9, 0.76, 0.36 }, L["Auction value"], L["What one craft sells for, from your auction scan."]),
        cut = Cell("Downgrade", LOSS_COLOR, L["Auction cut"], L["5 % fee when it sells."]),
        mats = Cell("Crafting", { 0.62, 0.71, 0.91 }, L["Materials"], L["All reagents at full value, the cheapest way each (vendor, auction or crafting)."]),
        buy = Cell("Bag", UI.TEXT, L["Still to buy"], L["Only what's not in your bags or bank. Your own reagents count as free."]),
    }
    cells.auction:SetPoint("LEFT", d.profitBox, "TOPLEFT", 12, ROW1)
    cells.cut:SetPoint("LEFT", cells.auction, "RIGHT", 18, 0)
    cells.mats:SetPoint("LEFT", cells.cut, "RIGHT", 18, 0)
    cells.buy:SetPoint("LEFT", cells.mats, "LEFT", 0, ROW2 - ROW1)
    d.profitCells = cells
    d.profitResults = {}
    for i, spec in ipairs({ { ROW1, L["Profit"], L["With the full material value."] },
        { ROW2, L["Profit with your materials"], L["Counting only what you still have to buy."] } }) do
        local result = CreateFrame("Frame", nil, d.profitBox)
        result:SetHeight(20)
        result:SetPoint("RIGHT", d.profitBox, "TOPRIGHT", -12, spec[1])
        result.text = UI.Text(result, 12, "RIGHT") -- same size as the other numbers; colour marks it
        result.text:SetPoint("RIGHT")
        ns.SetScript(result, "OnEnter", "OnEnter Professions.lua:1998", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(spec[2], 1, 1, 1)
            GameTooltip:AddLine(spec[3], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        ns.SetScript(result, "OnLeave", "OnLeave Professions.lua:2004", function() GameTooltip:Hide() end)
        d.profitResults[i] = result
    end
    d.mats = {}
    -- Bottom: track, create all, amount, create
    d.create = UI.Button(d.detail, "", function()
        d.amountBox:ClearFocus() -- applies a typed number
        Craft(amount)
    end, 110)
    d.create:SetHeight(30)
    d.create:SetPoint("BOTTOMRIGHT", -14, 14)
    ns.HookScript(d.create, "OnEnter", "OnEnter Professions.lua:2015", function(self)
        local step = d.runsQueue and recipe.nextStep
        if not step then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Runs the queue"], 1, 1, 1)
        GameTooltip:AddLine(L["Step %d: create %d× %s"]:format(step.index, step.casts, step.name or ""), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    ns.HookScript(d.create, "OnLeave", "OnLeave Professions.lua:2023", function(self)
        GameTooltip:Hide()
        self.Text:SetTextColor(unpack((d.canCraft or d.runsQueue) and ns.UI.ACCENT or ns.UI.MUTED)) -- the bevel resets it
    end)
    -- Progress of a multi-craft run: the button fills from the left, smoothly across all items
    -- (the cast bar is often hidden behind the window). Above the bevel, below the label.
    local fill = d.create:CreateTexture(nil, "ARTWORK")
    fill:SetTexture("Interface\\Buttons\\WHITE8x8")
    fill:SetVertexColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 0.35)
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMLEFT", 2, 2)
    fill:Hide()
    local driver = CreateFrame("Frame", nil, d.create)
    driver:Hide()
    ns.SetOnUpdate(driver, "OnUpdate Professions.lua:2037", function()
        if idleSince and GetTime() - idleSince > IDLE_LIMIT then return StopCountdown() end
        local total = math.max(craftTotal, 1)
        local finished = craftDone
        local part = 0
        if casting and castStart and castEnd and castEnd > castStart then
            part = math.min(1, math.max(0, (GetTime() * 1000 - castStart) / (castEnd - castStart)))
        end
        local pct = math.min(1, math.max(0, (finished + part) / total))
        local width = (d.create:GetWidth() - 4) * pct
        fill:SetWidth(math.max(width, 0.01))
        fill:SetShown(width > 0)
    end)
    d.createFill = function(on)
        driver:SetShown(on)
        if not on then fill:Hide() end
    end
    local plus = UI.Button(d.detail, "+", function()
        d.amountBox:ClearFocus()
        amount = amount + 1
        UpdateDetail(d.entry)
    end, 26)
    plus:SetHeight(30)
    plus:SetPoint("RIGHT", d.create, "LEFT", -8, 0)
    -- Amount: type a number (Enter or click elsewhere applies it); counts down while crafting
    local box = CreateFrame("EditBox", nil, d.detail)
    box:SetSize(44, 30)
    box:SetPoint("RIGHT", plus, "LEFT", -4, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(4)
    box:SetJustifyH("CENTER")
    box:SetFont(ns.STYLE.font, ns.FontPx(13), "")
    box:SetTextColor(unpack(UI.TEXT))
    UI.Groove(box)
    d.amountBox = box
    function d.ShowAmount()
        local running = crafting and d.entry and d.entry.id == crafting
        d.createFill(running and true or false)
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
    ns.SetScript(box, "OnEnterPressed", "OnEnterPressed Professions.lua:2094", box.ClearFocus)
    ns.SetScript(box, "OnEscapePressed", "OnEscapePressed Professions.lua:2095", function(self)
        self:SetText(amount) -- discard the typed number
        self:ClearFocus()
    end)
    ns.SetScript(box, "OnEditFocusGained", "OnEditFocusGained Professions.lua:2099", function(self)
        self:HighlightText()
        self:RegisterEvent("GLOBAL_MOUSE_DOWN")
    end)
    ns.SetScript(box, "OnEditFocusLost", "OnEditFocusLost Professions.lua:2103", function(self)
        self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
        self:HighlightText(0, 0)
        ApplyTyped()
    end)
    ns.SetScript(box, "OnEvent", "OnEvent Professions.lua:2108", function(self) -- click outside the box applies the number
        if not self:IsMouseOver() then self:ClearFocus() end
    end)
    local minus = UI.Button(d.detail, "−", function()
        d.amountBox:ClearFocus()
        amount = math.max(1, amount - 1)
        UpdateDetail(d.entry)
    end, 26)
    minus:SetHeight(30)
    minus:SetPoint("RIGHT", box, "LEFT", -4, 0)
    -- add the amount to the crafting queue (#53)
    d.queueAdd = CreateFrame("Button", nil, d.detail)
    d.queueAdd:SetSize(30, 30)
    d.queueAdd:SetPoint("RIGHT", minus, "LEFT", -10, 0)
    UI.Bevel(d.queueAdd)
    local hourglass = UI.Icon(d.queueAdd, "Hourglass", 16)
    hourglass:SetPoint("CENTER")
    ns.SetScript(d.queueAdd, "OnEnter", "OnEnter Professions.lua:2125", function(self)
        self.muiBevel("hover")
        hourglass:SetVertexColor(unpack(UI.ACCENT))
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Add to queue"], 1, 1, 1)
        GameTooltip:AddLine(L["Missing intermediates are queued too."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    ns.SetScript(d.queueAdd, "OnLeave", "OnLeave Professions.lua:2133", function(self)
        self.muiBevel("normal")
        hourglass:SetVertexColor(unpack(UI.TEXT))
        GameTooltip:Hide()
    end)
    ns.SetScript(d.queueAdd, "OnClick", "OnClick Professions.lua:2138", function()
        d.amountBox:ClearFocus()
        local profession = CurrentProfession()
        if not (d.entry and profession and ns.CraftQueue) then return end
        ns.CraftQueue.Add(profession.skillLine, d.entry.id, amount)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        window.Refresh()
    end)
    d.createAll = UI.Button(d.detail, "", function() if d.entry then Craft(d.entry.count) end end, 10)
    d.createAll:SetHeight(30)
    d.createAll:SetWidth(130)
    d.createAll:SetPoint("BOTTOMLEFT", 14, 14)
    d.track = CreateFrame("Button", nil, d.detail)
    d.track:SetSize(260, 18)
    d.track:SetPoint("BOTTOMLEFT", d.createAll, "TOPLEFT", 0, 10)
    local trackBox = CreateFrame("Frame", nil, d.track)
    trackBox:SetSize(14, 14)
    trackBox:SetPoint("LEFT")
    UI.CheckBg(trackBox)
    d.trackTick = UI.CheckFill(trackBox) -- filled box when on, like the settings
    local trackText = UI.Text(d.track, 12, "LEFT", UI.MUTED)
    trackText:SetPoint("LEFT", trackBox, "RIGHT", 8, 0)
    trackText:SetText(L["Track in quest log (missing reagents)"])
    ns.SetScript(d.track, "OnClick", "OnClick Professions.lua:2161", function()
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
    overview.spellLayer:SetFrameStrata("DIALOG") -- always above the window, even when raised
    ns.FollowFrame(overview.spellLayer, overview.frame) -- not SetAllPoints (see Core.lua)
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

    ns.HookScript(window, "OnShow", "OnShow Professions.lua:2198", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        Layout()
    end)
    ns.HookScript(window, "OnHide", "OnHide Professions.lua:2202", function()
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

ns:On("PLAYER_LOGIN", "Professions.lua:2239", function()
    if not Enabled() then return end
    CreateWindow()
    -- Park Blizzard's frame invisibly once its load-on-demand addon loads
    EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", function()
        if ProfessionsFrame then ProfessionsFrame:SetParent(hidden) end
    end)
    -- K and the micro button open our window directly (overview)
    local toggle = CreateFrame("Button", "MeredanUIProfessionsToggle", UIParent)
    ns.SetScript(toggle, "OnClick", "OnClick Professions.lua:2248", Toggle)
    local function BindKeys()
        if InCombatLockdown() then return ns.AfterCombat(BindKeys) end
        ClearOverrideBindings(toggle)
        for _, key in ipairs({ GetBindingKey("TOGGLEPROFESSIONBOOK") }) do
            SetOverrideBindingClick(toggle, false, key, "MeredanUIProfessionsToggle", "LeftButton")
        end
    end
    BindKeys()
    ns:On("UPDATE_BINDINGS", "Professions.lua:2257", BindKeys)
    if ProfessionMicroButton then ns.SetScript(ProfessionMicroButton, "OnClick", "OnClick Professions.lua:2258", Toggle) end

    ns:On("TRADE_SKILL_SHOW", "Professions.lua:2260", function()
        tradeOpen = true
        mode = (stayOnQueue or (mode == "queue" and not pendingSelect)) and "queue" or "recipes"
        stayOnQueue = nil
        selectedID, amount = pendingSelect, 1
        pendingSelect = nil
        local function Open()
            if Blocked(Open) then return end
            if window:IsShown() then Refresh() else window:Show() end
        end
        ns.After("Timer Professions.lua:2270", 0, Open)
    end)
    ns:On("TRADE_SKILL_CLOSE", "Professions.lua:2272", function()
        tradeOpen = false
        ns.After("Timer Professions.lua:2274", 0.1, function()
            if tradeOpen then return end -- switched to another profession
            if keepWindow then
                keepWindow = nil
                return
            end
            if mode == "recipes" and window:IsShown() and not (InCombatLockdown() and window:IsProtected()) then window:Hide() end
        end)
    end)
    ns:On("TRADE_SKILL_DATA_SOURCE_CHANGED", "Professions.lua:2283", function() selectedID = nil; Refresh() end)
    -- key binding: craft the next queue step (Bindings.xml)
    local stepKey = CreateFrame("Button", "MeredanUIQueueStep", UIParent)
    ns.SetScript(stepKey, "OnClick", "OnClick Professions.lua:2286", CraftNextStep)
    for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do -- search buttons on the shopping list
        ns:On(event, "Professions.lua:2288", function() ns.After("Timer Professions.lua:2288", 0.2, function() if window:IsShown() then Refresh() end end) end)
    end
    for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_INTERRUPTED" }) do
        ns:On(event, "Professions.lua:2292", OnCraftCast)
    end
    ns:On("UPDATE_TRADESKILL_CAST_STOPPED", "Professions.lua:2294", function() -- the run ended (out of reagents, cancelled)
        ns.After("Timer Professions.lua:2295", 1, function() if crafting and not casting then StopCountdown() end end)
    end)
    ns:On("TRADE_SKILL_LIST_UPDATE", "Professions.lua:2297", function()
        if C_TradeSkillUI.IsDataSourceChanging and C_TradeSkillUI.IsDataSourceChanging() then return end
        if window:IsShown() then Refresh() end
    end)
    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "TRADE_SKILL_FAVORITES_CHANGED", "TRACKED_RECIPE_UPDATE",
        "SKILL_LINES_CHANGED", "UPDATE_TRADESKILL_CAST_STOPPED", "GET_ITEM_INFO_RECEIVED" }) do
        ns:On(event, "Professions.lua:2303", function() if window:IsShown() then Refresh() end end)
    end
    -- After combat the state driver shows the spell layer again - resync with the window
    ns:On("PLAYER_REGEN_ENABLED", "Professions.lua:2306", function()
        ns.After("Timer Professions.lua:2307", 0, SyncSpellLayer)
        if window:IsShown() then Refresh() end
    end)
end)
