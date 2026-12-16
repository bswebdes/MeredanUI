-- Transmogrify window (TransmogFrame, WoW Forever, #221) in the mUI look. Only looks change: size,
-- place and every function stay Blizzard's (the panel manager centres and scales the window).
--
--   +- Transmogrify --------------------------------------------------------------- [x] -+
--   | [icon] Show Currently Equipped Gear |  [ ] Hide Ignored Slots   [undo] | [Items] Custom Sets |
--   | OUTFITS                             |                                  | Head (Cloth) [search][Sources]
--   | [?] Outfit 1             (active)   |  [slot]               [slot]     | [Unassigned] [Equipped]
--   | [?] Outfit 2                        |  [slot]   character   [slot]     | [card][card][card] ...
--   | [+ Purchase Outfit Slot]            |  [slot]               [slot]     |
--   | [Save Outfit]        [   0 g]       |       [MH] [OH] [Ranged]         |        < Page 1/1 >
--   +-------------------------------------------------------------------------------------+
--
-- Slots and cards: bronze item frame instead of the purple art; selected = accent, a pending change
-- = gold. Blizzard re-sets that art on every update (slot Update, card UpdateItemBorder, outfit Init,
-- display buttons, tabs), so the states are read back after Blizzard's own update (hooksecurefunc
-- on the mixins before any of these frames exist, plus the paged grid's OnUpdate callback).
-- Taint rules as in all skins: art only faded or added on top, no SetScript on Blizzard frames, no
-- fields on Blizzard tables (weak tables below), no SetText on edit boxes, no ScrollBox view changes,
-- the outfit popup / static popups / spell button left alone (AddNewOutfit is restricted).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local WHITE = "Interface\\Buttons\\WHITE8X8"
local COLUMN = { 0.067, 0.059, 0.047 }  -- outfit + collection columns
local STAGE = { 0.08, 0.067, 0.05 }     -- behind the character
local GOLD = { 0.84, 0.7, 0.37 }        -- a pending change

local skinned = setmetatable({}, { __mode = "k" })
local own = setmetatable({}, { __mode = "k" })
local parts = setmetatable({}, { __mode = "k" }) -- frame -> our textures (edges, fills)
local applied = false

local function Enabled()
    return ns.IS_FOREVER and ns.db and ns.db.transmogSkin ~= false
end

local function Once(object, key)
    if type(object) ~= "table" then return false end
    if object.IsForbidden and object:IsForbidden() then return false end
    skinned[object] = skinned[object] or {}
    if skinned[object][key or 1] then return false end
    skinned[object][key or 1] = true
    return true
end

local function Fade(region)
    if type(region) == "table" and region.SetAlpha then region:SetAlpha(0) end
end

local function Tex(parent, layer, sublevel, color)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    tex:SetTexture(WHITE)
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    if color then tex:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
    own[tex] = true
    return tex
end

-- 1 px lines around `around` (textures on parent), inside or outside its edge
local function Edges(parent, around, color, layer, sublevel, thickness, outside)
    local px = ns.PixelSize() * (thickness or 1)
    local o = outside and px or 0
    local edges = {}
    for i = 1, 4 do edges[i] = Tex(parent, layer or "OVERLAY", sublevel or 6, color) end
    edges[1]:SetPoint("TOPLEFT", around, "TOPLEFT", -o, o)
    edges[1]:SetPoint("TOPRIGHT", around, "TOPRIGHT", o, o)
    edges[1]:SetHeight(px)
    edges[2]:SetPoint("BOTTOMLEFT", around, "BOTTOMLEFT", -o, -o)
    edges[2]:SetPoint("BOTTOMRIGHT", around, "BOTTOMRIGHT", o, -o)
    edges[2]:SetHeight(px)
    edges[3]:SetPoint("TOPLEFT", around, "TOPLEFT", -o, o)
    edges[3]:SetPoint("BOTTOMLEFT", around, "BOTTOMLEFT", -o, -o)
    edges[3]:SetWidth(px)
    edges[4]:SetPoint("TOPRIGHT", around, "TOPRIGHT", o, o)
    edges[4]:SetPoint("BOTTOMRIGHT", around, "BOTTOMRIGHT", o, -o)
    edges[4]:SetWidth(px)
    return edges
end

local function ShowEdges(edges, color, shown)
    for _, e in ipairs(edges or {}) do
        if color then e:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
        e:SetShown(shown and true or false)
    end
end

-- A column background (replaces Blizzard's dark art) with a material line on its right edge
local function Column(frame, color, rightLine)
    if not Once(frame, "column") then return end
    local bg = Tex(frame, "BACKGROUND", -8, color)
    bg:SetAllPoints()
    if rightLine then
        local m = ns.Material()
        local line = Tex(frame, "BORDER", 7, { m.item[1], m.item[2], m.item[3], 0.6 })
        line:SetPoint("TOPRIGHT")
        line:SetPoint("BOTTOMRIGHT")
        line:SetWidth(ns.PixelSize())
    end
end

-- Thin groove line (Blizzard's divider lines)
local function GrooveLine(divider)
    if type(divider) ~= "table" or not Once(divider, "groove") then return end
    Fade(divider)
    local parent = divider:GetParent()
    local m = ns.Material()
    local dark = Tex(parent, "BORDER", 6, { 0, 0, 0, 1 })
    dark:SetPoint("LEFT", divider, "LEFT")
    dark:SetPoint("RIGHT", divider, "RIGHT")
    dark:SetPoint("CENTER", divider, "CENTER", 0, ns.PixelSize() / 2)
    dark:SetHeight(ns.PixelSize())
    local lit = Tex(parent, "BORDER", 6, { m.item[1], m.item[2], m.item[3], 0.5 })
    lit:SetPoint("TOPLEFT", dark, "BOTTOMLEFT")
    lit:SetPoint("TOPRIGHT", dark, "BOTTOMRIGHT")
    lit:SetHeight(ns.PixelSize())
end

-- Checkbox (MinimalCheckboxArtTemplate): mUI box, filled when on
local function SkinCheck(check)
    if type(check) ~= "table" or not check.IsObjectType or not check:IsObjectType("CheckButton") then return end
    if not Once(check, "check") then return end
    local UI = ns.UI
    ns.SkinKit.FadeButtonArt(check)
    local box = CreateFrame("Frame", nil, check)
    box:SetSize(16, 16)
    box:SetPoint("CENTER")
    UI.CheckBg(box)
    local tick = UI.CheckFill(box)
    local function Update()
        tick:SetShown(check:GetChecked() and true or false)
        tick:SetVertexColor(unpack(check:IsEnabled() and UI.ACCENT or UI.MUTED))
    end
    ns.HookScript(check, "OnClick", "OnClick Transmog.lua:check", Update)
    ns.HookScript(check, "OnShow", "OnShow Transmog.lua:check", Update)
    ns.Hook("Hook Transmog.lua:SetChecked", check, "SetChecked", Update)
    ns.Hook("Hook Transmog.lua:SetEnabled", check, "SetEnabled", Update)
    Update()
end

-- Icon in a bronze item frame (outfit icons, the equipped-gear spell button): Blizzard's round /
-- purple frame faded, our frame around the icon region
local function IconFrame(button, icon)
    if type(icon) ~= "table" or not Once(button, "iconframe") then return end
    local ring = CreateFrame("Frame", nil, button)
    ring:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2)
    ring:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
    ring:SetFrameLevel(button:GetFrameLevel() + 1)
    ns.AddItemFrame(ring, nil, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hover = button:CreateTexture(nil, "HIGHLIGHT")
    own[hover] = true
    hover:SetAllPoints(icon)
    hover:SetColorTexture(1, 1, 1, 0.12)
    return ring
end

-- Window frame and title ----------------------------------------------------------------------------
local function SkinShell(f)
    Fade(f.NineSlice)
    Fade(f.Bg)
    Fade(f.TopTileStreaks)
    Fade(f.PortraitContainer)
    if _G.TransmogFramePortrait then _G.TransmogFramePortrait:SetAlpha(0) end
    local c = ns.STYLE.panelColor
    local bg = Tex(f, "BACKGROUND", -8, { c[1], c[2], c[3], ns.WindowAlpha(0.97) })
    bg:SetAllPoints()
    ns.RuneFrame(f)
    -- Title: left, in the display font, in the strip above the columns
    local title = f.TitleContainer and f.TitleContainer.TitleText or _G.TransmogFrameTitleText
    if title then
        ns.SetFont(title, 14, "", "display")
        title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        title:ClearAllPoints()
        title:SetPoint("LEFT", f.TitleContainer, "LEFT", -40, -1)
        title:SetJustifyH("LEFT")
    end
    if f.CloseButton then ns.SkinKit.IconButton(f.CloseButton, "Close", 16) end
    local line = Tex(f, "BORDER", 6, { 0, 0, 0, 1 })
    line:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -21)
    line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -21)
    line:SetHeight(ns.PixelSize())
end

-- Left column: outfits ---------------------------------------------------------------------------------
local function SkinOutfitEntry(entry)
    if type(entry) ~= "table" or not entry.OutfitButton then return end
    local button, icon = entry.OutfitButton, entry.OutfitIcon
    if Once(entry, "entry") then
        Fade(button.Selected)
        Fade(button.SelectedPurple)
        Fade(button.Glow)
        Fade(button.GlowPurple)
        Fade(button:GetHighlightTexture())
        local fill = Tex(button, "BACKGROUND", -6, { 0.09, 0.075, 0.051, 1 })
        fill:SetAllPoints()
        local hover = button:CreateTexture(nil, "HIGHLIGHT")
        own[hover] = true
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.05)
        local m = ns.Material()
        parts[entry] = {
            fill = fill,
            edges = Edges(button, button, { m.item[1], m.item[2], m.item[3], 0.6 }, "BORDER", 6),
            accent = Edges(button, button, ns.UI.ACCENT, "OVERLAY", 7),
        }
        if icon then
            Fade(icon.Border)
            Fade(icon:GetHighlightTexture())
            IconFrame(icon, icon.Icon)
        end
    end
    -- Init sets the card art again (normal or "tofs") every time: keep it faded
    Fade(button:GetNormalTexture())
    local p = parts[entry]
    local selected = button.Selected and button.Selected:IsShown()
    ShowEdges(p.accent, nil, selected)
    ShowEdges(p.edges, nil, not selected)
    p.fill:SetVertexColor(unpack(selected and { 0.122, 0.169, 0.149, 1 } or { 0.09, 0.075, 0.051, 1 }))
    local name = button.TextContent and button.TextContent.Name
    if name then name:SetTextColor(unpack(selected and { 0.81, 0.91, 0.87 } or ns.UI.TEXT)) end
end

local function SkinOutfits(collection)
    if type(collection) ~= "table" then return end
    Fade(collection.Background)
    Fade(collection.GradientTop)
    Fade(collection.GradientBottom)
    Fade(collection.DividerBar)
    Column(collection, COLUMN, true)
    local spell = collection.ShowEquippedGearSpellFrame
    if spell and spell.Button and not InCombatLockdown() then
        -- protected button: only its own textures are touched, it never moves
        Fade(spell.Button.Border)
        Fade(spell.Button:GetHighlightTexture())
        IconFrame(spell.Button, spell.Button.Icon)
        if spell.OverlayFX then Fade(spell.OverlayFX.OverlayActive) end
    end
    local list = collection.OutfitList
    if list then
        GrooveLine(list.DividerTop)
        GrooveLine(list.DividerBottom)
        if list.ScrollBar then ns.SkinKit.ScrollBar(list.ScrollBar) end
        if list.ScrollBox and list.ScrollBox.ForEachFrame then list.ScrollBox:ForEachFrame(SkinOutfitEntry) end
    end
    if collection.PurchaseOutfitButton then ns.SkinKit.Button(collection.PurchaseOutfitButton) end
    if collection.SaveOutfitButton then ns.SkinKit.Button(collection.SaveOutfitButton) end
    local money = collection.MoneyFrame
    if money and Once(money, "money") then
        Fade(money.Background)
        local groove = CreateFrame("Frame", nil, money)
        groove:SetAllPoints(money.Background or money)
        groove:SetFrameLevel(math.max(money:GetFrameLevel() - 1, 0))
        ns.UI.Groove(groove)
    end
end

-- Spell button label: white like the rest (Blizzard switches gold/white with its state)
local function UpdateSpellLabel(collection)
    local spell = collection and collection.ShowEquippedGearSpellFrame
    if spell and spell.Label then spell.Label:SetTextColor(unpack(ns.UI.TEXT)) end
    if spell and spell.OverlayFX then Fade(spell.OverlayFX.OverlayActive) end
end

-- Middle: character and slots --------------------------------------------------------------------------
local function UpdateSlot(slot)
    if type(slot) ~= "table" or not slot.Icon then return end
    if Once(slot, "slot") then
        local ring = CreateFrame("Frame", nil, slot)
        ring:SetPoint("TOPLEFT", slot.Icon, "TOPLEFT", -2, 2)
        ring:SetPoint("BOTTOMRIGHT", slot.Icon, "BOTTOMRIGHT", 2, -2)
        ring:SetFrameLevel(slot:GetFrameLevel() + 1)
        ns.AddItemFrame(ring, nil, 0)
        local hover = slot:CreateTexture(nil, "HIGHLIGHT", nil, 7)
        own[hover] = true
        hover:SetAllPoints(slot.Icon)
        hover:SetColorTexture(1, 1, 1, 0.12)
        parts[slot] = {
            selected = Edges(ring, ring, ns.UI.ACCENT, "OVERLAY", 7, 2, true),
            pending = Edges(ring, ring, GOLD, "OVERLAY", 7, 2, true),
        }
    end
    -- Update sets the border atlas and the highlight atlas again each time
    Fade(slot.Border)
    Fade(slot:GetHighlightTexture())
    if slot.SelectedFrame then slot.SelectedFrame:SetAlpha(0) end
    if slot.PendingFrame then slot.PendingFrame:SetAlpha(0) end
    if slot.SavedFrame then slot.SavedFrame:SetAlpha(0) end
    local p = parts[slot]
    local selected = slot.SelectedFrame and slot.SelectedFrame:IsShown()
    local pending = slot.PendingFrame and slot.PendingFrame:IsShown()
    ShowEdges(p.selected, nil, selected)
    ShowEdges(p.pending, nil, pending and not selected)
end

local function SkinPreview(preview)
    if type(preview) ~= "table" then return end
    Fade(preview.Background)
    if preview.Gradients then
        Fade(preview.Gradients.GradientLeft)
        Fade(preview.Gradients.GradientRight)
    end
    if Once(preview, "stage") then
        local bg = Tex(preview, "BACKGROUND", -8, STAGE)
        bg:SetAllPoints()
        -- warm light behind the character: brightest at its middle, fading up and down
        local warm, clear = CreateColor(0.2, 0.15, 0.09, 0.55), CreateColor(0.2, 0.15, 0.09, 0)
        local upper = Tex(preview, "BACKGROUND", -7)
        upper:SetPoint("TOPLEFT", preview, "TOPLEFT", 0, -60)
        upper:SetPoint("BOTTOMRIGHT", preview, "RIGHT", 0, 0)
        upper:SetGradient("VERTICAL", warm, clear)
        local lower = Tex(preview, "BACKGROUND", -7)
        lower:SetPoint("TOPLEFT", preview, "LEFT", 0, 0)
        lower:SetPoint("BOTTOMRIGHT", preview, "BOTTOMRIGHT", 0, 40)
        lower:SetGradient("VERTICAL", clear, warm)
        local m = ns.Material()
        local line = Tex(preview, "BORDER", 7, { m.item[1], m.item[2], m.item[3], 0.6 })
        line:SetPoint("TOPRIGHT")
        line:SetPoint("BOTTOMRIGHT")
        line:SetWidth(ns.PixelSize())
    end
    if preview.ClearAllPendingButton then ns.SkinKit.Button(preview.ClearAllPendingButton) end
    local toggles = preview.ToggleOptions
    if toggles then
        for _, key in ipairs({ "HideIgnoredToggle", "SheatheWeaponToggle", "PreviewedWeaponToggle" }) do
            local toggle = toggles[key]
            if toggle then
                SkinCheck(toggle.Checkbox)
                if toggle.Text then toggle.Text:SetTextColor(unpack(ns.UI.TEXT)) end
            end
        end
    end
    for _, holder in ipairs({ preview.LeftSlots, preview.RightSlots, preview.BottomSlots }) do
        if holder then
            for _, child in ipairs({ holder:GetChildren() }) do UpdateSlot(child) end
        end
    end
end

-- Right: tabs, items, sets, situations ------------------------------------------------------------------
local TAB_FILL = {
    on = { { 0.227, 0.18, 0.125 }, { 0.11, 0.086, 0.063 } },
    off = { { 0.133, 0.102, 0.071 }, { 0.082, 0.067, 0.047 } },
}
local function UpdateTab(tab)
    local p = parts[tab]
    if not p then return end
    for _, key in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
        "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do Fade(tab[key]) end
    if tab.SelectedHighlight then tab.SelectedHighlight:SetAlpha(0) end
    -- Blizzard disables the selected tab (SetTabSelected -> SetEnabled(not selected))
    local on = not tab:IsEnabled()
    local c = TAB_FILL[on and "on" or "off"]
    p.fill:SetGradient("VERTICAL", CreateColor(c[2][1], c[2][2], c[2][3], 1), CreateColor(c[1][1], c[1][2], c[1][3], 1))
    local text = tab.Text or (tab.GetFontString and tab:GetFontString())
    if text then
        text:SetTextColor(unpack(on and { 0.953, 0.902, 0.769 } or { 0.522, 0.478, 0.4 }))
    end
end

local function SkinTab(tab)
    if type(tab) ~= "table" or not tab.IsObjectType or not tab:IsObjectType("Button") then return end
    if not Once(tab, "tab") then return end
    local px = ns.PixelSize()
    local m = ns.Material()
    local fill = Tex(tab, "BACKGROUND", 2)
    fill:SetPoint("TOPLEFT", px, -px)
    fill:SetPoint("BOTTOMRIGHT", -px, 0)
    local top = Tex(tab, "BORDER", 2, m.item)
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(px)
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local e = Tex(tab, "BORDER", 2)
        e:SetPoint("TOP" .. side)
        e:SetPoint("BOTTOM" .. side)
        e:SetWidth(px)
        e:SetGradient("VERTICAL", CreateColor(unpack(m.dark)), CreateColor(unpack(m.item)))
    end
    local hover = tab:CreateTexture(nil, "HIGHLIGHT")
    own[hover] = true
    hover:SetAllPoints(fill)
    hover:SetColorTexture(1, 1, 1, 0.05)
    parts[tab] = { fill = fill }
    if tab.SetTabSelected then ns.Hook("Hook Transmog.lua:SetTabSelected", tab, "SetTabSelected", UpdateTab) end
    ns.HookScript(tab, "OnShow", "OnShow Transmog.lua:tab", UpdateTab)
    UpdateTab(tab)
end

-- Appearance / set cards in the paged grid
local function UpdateCard(card)
    if type(card) ~= "table" or not card.GetObjectType then return end
    if Once(card, "card") then
        local bronze = { 0.627, 0.447, 0.267, 1 }
        parts[card] = {
            frame = Edges(card, card, bronze, "OVERLAY", 5),
            shade = Edges(card, card, { 0, 0, 0, 1 }, "OVERLAY", 4, 1, true),
            current = Edges(card, card, ns.UI.ACCENT, "OVERLAY", 7, 2),
            pending = Edges(card, card, GOLD, "OVERLAY", 7, 2),
        }
        local hover = card:CreateTexture(nil, "HIGHLIGHT")
        own[hover] = true
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
    end
    -- item cards: Border + StateTexture + BorderHighlight; set cards: Border + TransmogStateTexture + Highlight
    local state = card.StateTexture or card.TransmogStateTexture
    local atlas = state and state:IsShown() and state.GetAtlas and state:GetAtlas() or ""
    Fade(card.Border)
    Fade(card.BorderHighlight)
    Fade(card.Highlight)
    Fade(state)
    if card.PendingFrame then card.PendingFrame:SetAlpha(0) end
    if card.SavedFrame then card.SavedFrame:SetAlpha(0) end
    atlas = type(atlas) == "string" and atlas:lower() or ""
    local pending = atlas:find("pending") ~= nil
    local current = not pending and atlas:find("transmogrified") ~= nil
    local p = parts[card]
    ShowEdges(p.current, nil, current)
    ShowEdges(p.pending, nil, pending)
    ShowEdges(p.frame, nil, not (current or pending))
end

local function SkinPaged(paged)
    if type(paged) ~= "table" then return end
    local controls = paged.PagingControls
    if controls and Once(controls, "paging") then
        for button, rotation in pairs({ [controls.PrevPageButton or false] = -math.pi / 2,
            [controls.NextPageButton or false] = math.pi / 2 }) do
            if button then
                local icon = ns.SkinKit.IconButton(button, "ChevronDown", 14)
                if icon then icon:SetRotation(rotation) end
            end
        end
    end
    -- cards that exist already; new ones come through the card mixin hooks (no callback of ours in
    -- Blizzard's paged-content registry: it would run inside Blizzard's own update)
    if paged.View and paged.View.GetChildren then
        for _, child in ipairs({ paged.View:GetChildren() }) do UpdateCard(child) end
    end
end

local function SkinSearch(box)
    if type(box) ~= "table" then return end
    ns.SkinKit.EditField(box, -4, 0, 0, 0)
end

-- "Unassigned" / "Show Equipped Gear": bevel buttons, the chosen one (disabled by Blizzard) in accent
local function UpdateDisplayTypes(items)
    local types = items and items.DisplayTypes
    if not types then return end
    for _, key in ipairs({ "DisplayTypeUnassignedButton", "DisplayTypeEquippedButton" }) do
        local button = types[key]
        if button then
            if Once(button, "display") then
                ns.SkinKit.Button(button)
                parts[button] = { accent = Edges(button, button, ns.UI.ACCENT, "OVERLAY", 7) }
            end
            Fade(button:GetNormalTexture())
            Fade(button.StateTexture)
            if button.IconFrame then Fade(button.IconFrame.Border) end
            if button.PendingFrame then button.PendingFrame:SetAlpha(0) end
            if button.SavedFrame then button.SavedFrame:SetAlpha(0) end
            local chosen = not button:IsEnabled()
            ShowEdges(parts[button].accent, nil, chosen)
            if button.Text then button.Text:SetTextColor(unpack(chosen and { 0.81, 0.91, 0.87 } or ns.UI.TEXT)) end
        end
    end
end

local function SkinSituation(situation)
    if type(situation) ~= "table" then return end
    if situation.Dropdown then ns.SkinKit.Dropdown(situation.Dropdown) end
    if situation.Title then situation.Title:SetTextColor(unpack(ns.UI.TEXT)) end
end

local function SkinWardrobe(wardrobe)
    if type(wardrobe) ~= "table" then return end
    Fade(wardrobe.Background)
    Column(wardrobe, COLUMN, false)
    if wardrobe.TabHeaders then
        for _, tab in ipairs({ wardrobe.TabHeaders:GetChildren() }) do SkinTab(tab) end
    end
    local content = wardrobe.TabContent
    if not content then return end
    Fade(content.Background)
    Fade(content.Border)
    if Once(content, "inset") then ns.SkinKit.Inset(content, { 0.051, 0.043, 0.035, 1 }) end

    local items = content.ItemsFrame
    if items then
        if items.ActiveSlotTitle then ns.SetFont(items.ActiveSlotTitle, 20, "", "display") end
        GrooveLine(items.Divider)
        if items.FilterButton then ns.SkinKit.Dropdown(items.FilterButton) end
        if items.WeaponDropdown then ns.SkinKit.Dropdown(items.WeaponDropdown) end
        if items.WeaponSheatheDropdown then ns.SkinKit.Dropdown(items.WeaponSheatheDropdown) end
        SkinCheck(items.SecondaryAppearanceToggle and items.SecondaryAppearanceToggle.Checkbox)
        SkinSearch(items.SearchBox)
        UpdateDisplayTypes(items)
        SkinPaged(items.PagedContent)
    end
    for _, key in ipairs({ "SetsFrame", "CustomSetsFrame" }) do
        local page = content[key]
        if page then
            if page.FilterButton then ns.SkinKit.Dropdown(page.FilterButton) end
            if page.NewCustomSetButton then ns.SkinKit.Button(page.NewCustomSetButton) end
            SkinSearch(page.SearchBox)
            SkinPaged(page.PagedContent)
        end
    end
    local situations = content.SituationsFrame
    if situations then
        if situations.DefaultsButton then ns.SkinKit.Button(situations.DefaultsButton) end
        if situations.ApplyButton then ns.SkinKit.Button(situations.ApplyButton) end
        if situations.UndoButton then ns.SkinKit.Button(situations.UndoButton) end
        if situations.EnabledToggle then SkinCheck(situations.EnabledToggle.Checkbox) end
        local list = situations.Situations
        if list then
            if Once(list, "situations") then
                Fade(list.Background)
                ns.SkinKit.Inset(list, { 0.067, 0.059, 0.047, 1 })
            end
            for _, child in ipairs({ list:GetChildren() }) do SkinSituation(child) end
        end
    end
end

-- Apply ----------------------------------------------------------------------------------------------
local function Try(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
end

local function SkinAll()
    local f = _G.TransmogFrame
    if not f then return end
    Try(SkinOutfits, f.OutfitCollection)
    Try(UpdateSpellLabel, f.OutfitCollection)
    Try(SkinPreview, f.CharacterPreview)
    Try(SkinWardrobe, f.WardrobeCollection)
end

-- Mixin hooks: the slots, outfit rows and cards are created later from these mixins, so they carry
-- the hook; frames that already exist are caught by SkinAll on show.
local function HookMixins()
    local function After(mixin, method, fn)
        if type(mixin) == "table" and type(mixin[method]) == "function" then
            hooksecurefunc(mixin, method, function(self) Try(fn, self) end)
        end
    end
    After(_G.TransmogAppearanceSlotMixin, "Update", UpdateSlot)
    After(_G.TransmogAppearanceSlotMixin, "SetSelected", UpdateSlot)
    After(_G.TransmogIllusionSlotMixin, "Update", UpdateSlot)
    After(_G.TransmogIllusionSlotMixin, "SetSelected", UpdateSlot)
    After(_G.TransmogOutfitEntryMixin, "Init", SkinOutfitEntry)
    After(_G.TransmogOutfitEntryMixin, "SetSelected", function(button)
        -- SetSelected runs on the entry itself
        SkinOutfitEntry(button)
    end)
    After(_G.TransmogItemModelMixin, "UpdateItemBorder", UpdateCard)
    After(_G.TransmogSetModelMixin, "UpdateSet", UpdateCard)
    After(_G.TransmogCustomSetModelMixin, "UpdateSet", UpdateCard)
    After(_G.TransmogSituationMixin, "Init", SkinSituation)
end

local function Apply()
    if applied or not Enabled() or type(_G.TransmogFrame) ~= "table" then return end
    applied = true
    local f = _G.TransmogFrame
    HookMixins()
    Try(SkinShell, f)
    Try(SkinAll)
    local collection, wardrobe = f.OutfitCollection, f.WardrobeCollection
    if collection and collection.UpdateShowEquippedGearButton then
        ns.Hook("Hook Transmog.lua:UpdateShowEquippedGearButton", collection, "UpdateShowEquippedGearButton",
            function() Try(UpdateSpellLabel, collection) end)
    end
    local items = wardrobe and wardrobe.TabContent and wardrobe.TabContent.ItemsFrame
    if items and items.RefreshDisplayTypeButtons then
        ns.Hook("Hook Transmog.lua:RefreshDisplayTypeButtons", items, "RefreshDisplayTypeButtons",
            function() Try(UpdateDisplayTypes, items) end)
    end
    ns.HookScript(f, "OnShow", "OnShow Transmog.lua", function()
        Try(SkinAll)
        ns.After("Timer Transmog.lua:show", 0, function() Try(SkinAll) end)
    end)
end

ns:On("ADDON_LOADED", "Transmog.lua", function(_, name)
    if name == "Blizzard_Transmog" then Apply() end
end)
ns:On("PLAYER_LOGIN", "Transmog.lua:login", function()
    if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_Transmog") then Apply() end
end)
