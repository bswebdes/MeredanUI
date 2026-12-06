-- Shared features: single jobs that mUI and another addon both do (Leatrix Plus's quest automation,
-- Pawn's upgrade arrows, Auctionator's tooltip price ...). Unlike Core/OtherAddons.lua no addon is
-- disabled as a whole: only the one feature is switched off on the side the player didn't pick,
-- through that addon's own setting. Its previous value is kept (MeredanUIDB.sharedSaved) and given
-- back when the player picks the addon again.
--
--   +- mUI · Shared features ---------------------------------- [x] -+
--   |  These jobs are done by mUI and by another addon. ...          |
--   |  ◆ LEATRIX PLUS                                                |
--   |    Fast loot [?]                     [mUI] [Leatrix Plus] [Both]|
--   |    Minimap [?]                       [mUI] [Leatrix Plus] [Both]|  <- addon chip greyed out
--   |  ◆ PAWN                                                        |
--   |    Upgrade arrows [?]                [mUI] [Pawn] [Both]       |
--   +-[Later]------------------------------------ [Apply and reload]-+
--
-- [?] shows where mUI's own switch for the feature sits in the settings.
-- At login (after the setup) the window lists the features where both sides are on, with mUI
-- preselected; "Both" is remembered and not asked again (MeredanUIDB.sharedKept). Settings > Modules
-- > "Review shared features" (or /mui shared) opens it with the features whose option is on in the
-- other addon (or that mUI switched off there), each preselected as it is now.
--
-- Entry: id, addon (folder name), label, where (settings path of mUI's switch: page, section,
-- option), available() (optional: mUI can do the job right now),
-- mui = { get() -> on, set(on) } - nil when mUI's part is always on (the addon chip is greyed out) -
-- other = { ready() -> the addon's settings are readable, get() -> on, save() -> value, off(),
-- on(), restore(value) }. Settings of other addons are only touched on the player's pick.
local _, ns = ...
local L = ns.L

local function G(name) return _G[name] end

-- mUI side -----------------------------------------------------------------------------------------

-- Switches in ns.db; on while any of them is on. default = value of a key that is still unset.
local function MuiKeys(keys, default)
    return {
        get = function()
            for _, key in ipairs(keys) do
                local v = ns.db[key]
                if v == nil then v = default end
                if v == true then return true end
            end
            return false
        end,
        set = function(on)
            for _, key in ipairs(keys) do ns.db[key] = on and true or false end
        end,
    }
end

-- Upgrade rating: a mode ("damage", "item") or "off"; legacy false counts as off
local MUI_UPGRADES = {
    get = function() return ns.db.upgrades ~= "off" and ns.db.upgrades ~= false end,
    set = function(on) ns.db.upgrades = on and (ns.DEFAULTS.upgrades or "damage") or "off" end,
}

-- Other side ---------------------------------------------------------------------------------------

-- True/false flags in a table the addon reads live and saves itself (PawnCommon, CheapUpgradesDB).
-- default = what the addon does while a flag is unset.
local function Flags(tableName, keys, default)
    local function T() local t = G(tableName) return type(t) == "table" and t or nil end
    local function Set(value) local t = T() for _, key in ipairs(keys) do t[key] = value end end
    return {
        ready = function() return T() ~= nil end,
        get = function()
            local t = T()
            for _, key in ipairs(keys) do
                local v = t[key]
                if v == nil then v = default end
                if v then return true end
            end
            return false
        end,
        save = function()
            local t, copy = T(), {}
            for _, key in ipairs(keys) do
                local v = t[key]
                if v == nil then v = default end
                copy[key] = v and true or false
            end
            return copy
        end,
        restore = function(copy)
            local t = T()
            for key, v in pairs(copy) do t[key] = v end
        end,
        off = function() Set(false) end,
        on = function() Set(true) end,
    }
end

-- Leatrix Plus reads LeaPlusDB into a local copy at load and writes that copy back into LeaPlusDB at
-- logout, so a plain write would be undone by the very reload that applies it. Hold: the key is
-- taken out of LeaPlusDB, and a metatable answers reads with our value and turns Leatrix's logout
-- write into our value. Works whichever of the two logout handlers runs first. The metatable is not
-- saved: after the reload LeaPlusDB is a plain table again.
local held = {}
local HOLD_META = {
    __index = function(_, key) return held[key] end,
    __newindex = function(t, key, value)
        if held[key] ~= nil then value = held[key] end
        rawset(t, key, value)
    end,
}
local function Hold(t, key, value)
    local meta = getmetatable(t)
    if meta ~= nil and meta ~= HOLD_META then -- someone else's metatable: plain write, best effort
        t[key] = value
        return
    end
    held[key] = value
    rawset(t, key, nil)
    if meta == nil then setmetatable(t, HOLD_META) end
end

local function Leatrix(keys)
    local function T() local t = G("LeaPlusDB") return type(t) == "table" and t or nil end
    local function Set(value) local t = T() for _, key in ipairs(keys) do Hold(t, key, value) end end
    return {
        ready = function() return T() ~= nil end,
        get = function()
            local t = T()
            for _, key in ipairs(keys) do
                if t[key] == "On" then return true end
            end
            return false
        end,
        save = function()
            local t, copy = T(), {}
            for _, key in ipairs(keys) do copy[key] = t[key] == "On" and "On" or "Off" end
            return copy
        end,
        restore = function(copy)
            local t = T()
            for key, v in pairs(copy) do Hold(t, key, v) end
        end,
        off = function() Set("Off") end,
        on = function() Set("On") end,
    }
end

-- Auctionator: its own config API (account or character settings, whichever is active)
local function AuctionatorOption(optionName)
    local function Config()
        local a = G("Auctionator")
        local c = type(a) == "table" and a.Config
        if type(c) ~= "table" or type(c.Get) ~= "function" or type(c.Set) ~= "function" then return nil end
        if type(c.Options) ~= "table" or c.Options[optionName] == nil then return nil end
        return c
    end
    local function Get()
        local c = Config()
        local ok, value = pcall(c.Get, c.Options[optionName])
        return ok and value == true
    end
    local function Set(value)
        local c = Config()
        pcall(c.Set, c.Options[optionName], value)
    end
    return {
        ready = function() return Config() ~= nil end,
        get = Get,
        save = Get,
        restore = Set,
        off = function() Set(false) end,
        on = function() Set(true) end,
    }
end

-- The list -----------------------------------------------------------------------------------------

local function BagsOn() return ns.ModuleOn("bags") end
-- summons, resurrections, duels and error messages are done by the Extras module (Core/Comfort.lua, Quiet.lua)
local function ExtrasOn() return ns.ModuleLoaded("Extras") end

-- Settings paths (Config/Options.lua: page, section, option)
local function InGroup(option) return { L["Group & raid"], L["Helpers"], option } end
local UPGRADE_RATING = { L["Tooltip"], L["Items"], L["Upgrade rating"] }

ns.SHARED_FEATURES = {
    -- Leatrix Plus (Core/Comfort.lua and NPC/AutoQuest.lua are modelled on it)
    { id = "leatrix-quests", addon = "Leatrix_Plus", label = L["Accept and hand in quests"],
        where = { L["Quests"], L["Helpers"], L["Accept quests automatically"] .. " / " .. L["Hand in quests automatically"] },
        mui = MuiKeys({ "questAutoAccept", "questAutoTurnIn" }, false), other = Leatrix({ "AutomateQuests" }) },
    { id = "leatrix-loot", addon = "Leatrix_Plus", label = L["Fast loot"],
        where = { L["Bags"], L["Loot"], L["Fast loot"] },
        mui = MuiKeys({ "fastLoot" }, true), other = Leatrix({ "FasterLooting" }) },
    { id = "leatrix-summon", addon = "Leatrix_Plus", available = ExtrasOn, label = L["Accept summons"], where = InGroup(L["Accept summons"]),
        mui = MuiKeys({ "autoSummon" }, false), other = Leatrix({ "AutoAcceptSummon" }) },
    { id = "leatrix-resurrect", addon = "Leatrix_Plus", available = ExtrasOn, label = L["Accept resurrections"],
        where = InGroup(L["Accept resurrections"]),
        mui = MuiKeys({ "autoResurrect" }, false), other = Leatrix({ "AutoAcceptRes" }) },
    { id = "leatrix-duels", addon = "Leatrix_Plus", available = ExtrasOn, label = L["Decline duels"], where = InGroup(L["Decline duels"]),
        mui = MuiKeys({ "declineDuels" }, false), other = Leatrix({ "NoDuelRequests" }) },
    { id = "leatrix-invites", addon = "Leatrix_Plus", label = L["Accept invites from friends and guild"],
        where = InGroup(L["Accept invites from friends and guild"]),
        mui = MuiKeys({ "autoInvite" }, false), other = Leatrix({ "AcceptPartyFriends" }) },
    { id = "leatrix-errors", addon = "Leatrix_Plus", available = ExtrasOn, label = L["Hide combat error messages"],
        where = { L["Alerts"], L["Blizzard noise"], L["Hide combat error messages"] },
        mui = MuiKeys({ "hideErrors" }, true), other = Leatrix({ "HideErrorMessages" }) },
    { id = "leatrix-chat-arrows", addon = "Leatrix_Plus", label = L["Arrow keys in the input line"],
        where = { L["Chat"], L["Chat controls"], L["Arrow keys in the input line"] },
        mui = MuiKeys({ "chatArrowKeys" }, true), other = Leatrix({ "UseArrowKeysInChat" }) },
    { id = "leatrix-flight", addon = "Leatrix_Plus", label = L["Show flight time"],
        where = { L["Minimap & info bar"], L["Progress bars"], L["Show flight time"] },
        mui = MuiKeys({ "flightTimer" }, true), other = Leatrix({ "ShowFlightTimes" }) },
    -- mUI sells junk and repairs only with its own bags (Bags/Bags.lua)
    { id = "leatrix-junk", addon = "Leatrix_Plus", label = L["Sell junk and repair at merchants"], available = BagsOn,
        where = { L["Bags"], L["Sell junk and repair at merchants"] },
        mui = MuiKeys({ "bagsAutoJunk" }, true), other = Leatrix({ "AutoSellJunk", "AutoRepairGear" }) },
    -- mUI's minimap and tooltips have no off switch: the choice is mUI alone or both
    { id = "leatrix-minimap", addon = "Leatrix_Plus", label = L["Minimap"], where = { L["Minimap & info bar"] },
        other = Leatrix({ "MinimapModder" }) },
    { id = "leatrix-tooltip", addon = "Leatrix_Plus", label = L["Tooltip"], where = { L["Tooltip"] },
        other = Leatrix({ "TipModEnable" }) },
    -- Upgrade arrows in bags, loot and quest rewards and the upgrade line in tooltips
    { id = "pawn-upgrades", addon = "Pawn", label = L["Upgrade arrows"], where = UPGRADE_RATING, mui = MUI_UPGRADES,
        other = Flags("PawnCommon", { "ShowBagUpgradeAdvisor", "ShowLootUpgradeAdvisor", "ShowQuestUpgradeAdvisor",
            "ShowUpgradesOnTooltips" }, false) },
    -- Forever Leveling BiS: its tooltip block and the arrows on bag items (unset = on)
    { id = "flbis-upgrades", addon = "ForeverLevelingBiS", label = L["Upgrade rating"], where = UPGRADE_RATING,
        mui = MUI_UPGRADES, other = Flags("ForeverLevelingBiSDB", { "tooltip", "bagMarks" }, true) },
    -- CheapUpgrades: "Upgrade size per spec" in item tooltips and the upgrade size on bag slots (unset =
    -- on). The id stays from when the entry only held the bag slots, so earlier picks still apply.
    { id = "cheapupgrades-bags", addon = "CheapUpgrades", label = L["Upgrade rating"], where = UPGRADE_RATING,
        mui = MUI_UPGRADES, other = Flags("CheapUpgradesDB", { "bagBadges", "tooltipUpgrades" }, true) },
    { id = "auctionator-tooltip", addon = "Auctionator", label = L["Auction house price"],
        where = { L["Tooltip"], L["Content"], L["Auction house price"] },
        mui = MuiKeys({ "ahTooltipPrice" }, true), other = AuctionatorOption("AUCTION_TOOLTIPS") },
}

-- State ---------------------------------------------------------------------------------------------

local function Saved()
    MeredanUIDB.sharedSaved = MeredanUIDB.sharedSaved or {}
    return MeredanUIDB.sharedSaved
end
local function Kept()
    MeredanUIDB.sharedKept = MeredanUIDB.sharedKept or {}
    return MeredanUIDB.sharedKept
end

-- Entry usable right now: addon loaded, its settings readable, mUI able to do the job
local function Usable(entry)
    if not C_AddOns.IsAddOnLoaded(entry.addon) then return false end
    if not entry.other.ready() then return false end
    return entry.available == nil or entry.available()
end

-- Who does the job now: "mui", "addon", "both" or nil (neither)
local function State(entry)
    local mui = entry.mui == nil or entry.mui.get()
    local other = entry.other.get()
    if mui and other then return "both" end
    if mui then return "mui" end
    if other then return "addon" end
end

-- Worth a pick: the addon's option is on, or mUI switched it off there (saved) and the player may
-- want it back. With the addon's option off nothing is shared, and picking mUI would only switch
-- mUI's own option on.
local function Shared(entry) return entry.other.get() or Saved()[entry.id] ~= nil end

-- Shared features of the installed addons worth a pick, in list order
function ns.SharedFeaturesFound()
    local list = {}
    if not ns.db then return list end
    for _, entry in ipairs(ns.SHARED_FEATURES) do
        if Usable(entry) and Shared(entry) then list[#list + 1] = entry end
    end
    return list
end

-- Shared features both sides do right now that the player hasn't kept as "Both"
local function Open()
    local list, kept = {}, Kept()
    for _, entry in ipairs(ns.SharedFeaturesFound()) do
        if not kept[entry.id] and State(entry) == "both" then list[#list + 1] = entry end
    end
    return list
end

-- Applies a pick; true when a setting changed (reload needed)
local function Pick(entry, choice)
    local saved, kept = Saved(), Kept()
    local changed = false
    if choice == "mui" then
        if entry.other.get() then
            -- An entry that gained a key (cheapupgrades-bags) is on again while mUI still holds the
            -- older keys off: their saved values from before stay, the new key's value is added
            local copy, before = entry.other.save(), saved[entry.id]
            if type(copy) == "table" and type(before) == "table" then
                for key, value in pairs(before) do copy[key] = value end
            end
            saved[entry.id] = copy
            entry.other.off()
            changed = true
        end
        if entry.mui and not entry.mui.get() then entry.mui.set(true) changed = true end
        kept[entry.id] = nil
    else -- "addon" or "both": the addon's feature back on, with the value it had
        if not entry.other.get() then
            if saved[entry.id] ~= nil then entry.other.restore(saved[entry.id]) else entry.other.on() end
            changed = true
        end
        saved[entry.id] = nil
        if entry.mui then
            local want = choice == "both"
            if entry.mui.get() ~= want then entry.mui.set(want) changed = true end
        end
        kept[entry.id] = choice == "both" or nil
    end
    return changed
end

-- A row of the window. Review: starts as things are (neither side on = nothing picked, and Apply
-- leaves it alone). Login question: mUI picked.
local function NewRow(entry, review)
    local row = { entry = entry }
    if review then
        row.initial = State(entry)
        row.pick = row.initial
    else
        row.pick = "mui"
    end
    return row
end

-- Applies the rows whose pick differs from how things were; true when a setting changed
local function ApplyRows(list)
    local changed = false
    for _, row in ipairs(list) do
        if row.pick and row.pick ~= row.initial then
            if Pick(row.entry, row.pick) then changed = true end
        end
    end
    return changed
end

-- Window -------------------------------------------------------------------------------------------

local W, ROW_H, HEAD_H, PAD, LIST_MAX_H = 580, 30, 28, 18, 340
local LIST_W = W - 2 * PAD - 14 - 2 -- scroll child: room for the scrollbar, 2 px for borders (UI.ScrollArea)
local window
local rows = {}      -- current rows: { entry, pick, initial, line }
local linePool, headPool = {}, {}

-- "/mui → page → section → option": where mUI's own switch for a feature sits
local function Where(entry)
    local arrow = "  " .. ns.UI.ArrowMarkup(10) .. "  "
    return "/mui" .. arrow .. table.concat(entry.where, arrow)
end

-- Selectable plate like the setup wizard's choices: accent edge when picked. Locked (tip set): greyed
-- out, not selectable, the tip says why.
local function Chip(parent)
    local UI = ns.UI
    local chip = CreateFrame("Button", nil, parent)
    chip:SetHeight(24)
    UI.Card(chip)
    chip.edges = ns.AddBorder(chip, true)
    chip.hover = chip:CreateTexture(nil, "BACKGROUND", nil, 2)
    chip.hover:SetAllPoints()
    chip.hover:SetColorTexture(1, 1, 1, 0.04)
    chip.hover:Hide()
    chip.text = UI.Text(chip, 12, "CENTER")
    chip.text:SetPoint("CENTER")
    ns.SetScript(chip, "OnEnter", "OnEnter SharedFeatures.lua:369", function(self)
        if self.tip then UI.ShowHelp(self, self.tip) else self.hover:SetShown(not self.selected) end
    end)
    ns.SetScript(chip, "OnLeave", "OnLeave SharedFeatures.lua:372", function(self)
        self.hover:Hide()
        if self.tip then UI.HideHelp() end
    end)
    function chip:SetLabel(text)
        self.text:SetText(text)
        self:SetWidth(math.max(56, math.ceil(self.text:GetStringWidth()) + 22))
    end
    function chip:SetLocked(tip)
        self.tip = tip
        self.text:SetAlpha(tip and 0.4 or 1)
    end
    function chip:SetSelected(selected)
        self.selected = selected
        -- accent edge (Settings > Appearance > Accent colour) shown or hidden; never tinted to alpha 0,
        -- which stayed after a later pick (no edge on the picked chip at all)
        for _, edge in ipairs(self.edges) do
            edge:SetVertexColor(UI.ACCENT[1], UI.ACCENT[2], UI.ACCENT[3], 1)
            edge:SetShown(selected)
        end
        self.text:SetTextColor(unpack(selected and UI.TEXT or UI.MUTED))
    end
    return chip
end

local function PaintRow(row)
    for _, chip in ipairs(row.line.chips) do
        if chip:IsShown() then chip:SetSelected(chip.choice == row.pick) end
    end
end

-- "Apply and reload" is only clickable while a pick differs from how things are
local function UpdateApply()
    local active = false
    for _, row in ipairs(rows) do
        if row.pick and row.pick ~= row.initial then active = true end
    end
    window.apply:SetEnabled(active)
    window.apply.Text:SetAlpha(active and 1 or 0.4)
end

local function Line(index, parent)
    local UI = ns.UI
    local line = linePool[index]
    if line then return line end
    line = CreateFrame("Frame", nil, parent)
    line:SetHeight(ROW_H)
    line.label = UI.Text(line, 12, "LEFT")
    line.label:SetPoint("LEFT", 14, 0)
    line.label:SetWordWrap(false)
    -- "?" right after the name, styled like the "i" next to a setting (Widgets.lua)
    local help = CreateFrame("Frame", nil, line)
    help:SetSize(14, 14)
    help:SetPoint("LEFT", line.label, "RIGHT", 6, 0)
    UI.Box(help)
    local mark = UI.Text(help, 10, "CENTER", UI.MUTED)
    mark:SetPoint("CENTER", 0, 0)
    mark:SetText("?")
    help:EnableMouse(true)
    ns.SetScript(help, "OnEnter", "OnEnter SharedFeatures.lua:431", function(self)
        mark:SetTextColor(unpack(UI.ACCENT))
        UI.ShowHelp(self, Where(line.row.entry))
    end)
    ns.SetScript(help, "OnLeave", "OnLeave SharedFeatures.lua:435", function()
        mark:SetTextColor(unpack(UI.MUTED))
        UI.HideHelp()
    end)
    line.help = help
    line.chips = {}
    for i = 1, 3 do
        local chip = Chip(line)
        ns.SetScript(chip, "OnClick", "OnClick SharedFeatures.lua:443", function(self)
            if self.tip then return end -- locked
            line.row.pick = self.choice
            PaintRow(line.row)
            UpdateApply()
        end)
        line.chips[i] = chip
    end
    linePool[index] = line
    return line
end

local function Head(index, parent)
    local UI = ns.UI
    local head = headPool[index]
    if head then return head end
    head = CreateFrame("Frame", nil, parent)
    head:SetHeight(HEAD_H)
    head.label = UI.Heading(head, 12, "LEFT")
    head.label:SetPoint("BOTTOMLEFT", 14, 4)
    local diamond = UI.Diamond(head, 5)
    diamond:SetPoint("RIGHT", head.label, "LEFT", -4, 0)
    headPool[index] = head
    return head
end

local function Fill(entries, review)
    local child = window.list.child
    for _, line in ipairs(linePool) do line:Hide() end
    for _, head in ipairs(headPool) do head:Hide() end
    wipe(rows)
    local y, lines, heads, lastAddon = 0, 0, 0, nil
    for _, entry in ipairs(entries) do
        if entry.addon ~= lastAddon then
            lastAddon = entry.addon
            heads = heads + 1
            local head = Head(heads, child)
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
            head:SetPoint("RIGHT", child, "RIGHT")
            head.label:SetText(ns.OtherAddonTitle(entry.addon):upper())
            head:Show()
            y = y + HEAD_H
        end
        lines = lines + 1
        local line = Line(lines, child)
        local row = NewRow(entry, review)
        row.line = line
        rows[#rows + 1] = row
        line.row = row
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        line:SetPoint("RIGHT", child, "RIGHT")
        -- right-aligned, mUI first; without an mUI switch the addon chip is locked
        local title = ns.OtherAddonTitle(entry.addon)
        local choices = { { "mui", "mUI" }, { "addon", title }, { "both", L["Both"] } }
        local prev, chipsWidth = nil, 6
        for i = #line.chips, 1, -1 do
            local chip, choice = line.chips[i], choices[i]
            chip.choice = choice[1]
            chip:SetLabel(choice[2])
            chip:SetLocked(choice[1] == "addon" and not entry.mui
                and L["mUI's part can't be switched off, so %s can only run alongside it. Pick Both."]:format(title) or nil)
            chip:ClearAllPoints()
            if prev then chip:SetPoint("RIGHT", prev, "LEFT", -6, 0) else chip:SetPoint("RIGHT", line, "RIGHT", -6, 0) end
            chip:Show()
            chipsWidth = chipsWidth + chip:GetWidth() + (prev and 6 or 0)
            prev = chip
        end
        -- the name as wide as its text (the "?" follows it), cut short before the chips
        line.label:SetWidth(0)
        line.label:SetText(entry.label)
        local room = LIST_W - 14 - chipsWidth - 10 - 20
        line.label:SetWidth(math.max(math.min(math.ceil(line.label:GetStringWidth()) + 1, room), 1))
        PaintRow(row)
        line:Show()
        y = y + ROW_H
    end
    window.list:SetHeight(math.min(y, LIST_MAX_H))
    window.list:SetContentHeight(y)
    window.list:ScrollToTop()
    return y
end

-- Apply button: applies the picks, then asks for the reload in a dialog of its own. Calling
-- ReloadUI right here was blocked in game (ADDON_ACTION_BLOCKED Reload): the dialog's button is a
-- fresh click, like the other-addon question (Core/OtherAddons.lua).
StaticPopupDialogs["MEREDANUI_SHARED_RELOAD"] = {
    text = L["Takes effect after a reload. Reload now?"],
    button1 = L["Reload UI"],
    button2 = LATER or "Later",
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}
local function Apply()
    local changed = ApplyRows(rows)
    window:Hide()
    if changed then StaticPopup_Show("MEREDANUI_SHARED_RELOAD") end
end

local function CreateWindow()
    local UI = ns.UI
    window = CreateFrame("Frame", "MeredanUISharedFeatures", UIParent)
    window:SetWidth(W)
    window:SetPoint("CENTER", 0, 60)
    window:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window it can be opened from
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    ns.SetScript(window, "OnDragStart", "OnDragStart SharedFeatures.lua:556", window.StartMoving)
    ns.SetScript(window, "OnDragStop", "OnDragStop SharedFeatures.lua:557", window.StopMovingOrSizing)
    UI.Box(window, ns.RuneBackground(0.98), true)
    tinsert(UISpecialFrames, "MeredanUISharedFeatures")
    ns.RuneFrame(window)

    local head = UI.Text(window, 15, "LEFT")
    head:SetPoint("TOPLEFT", 16, -16)
    head:SetText("m|cff8ecbb4UI|r  ·  " .. L["Shared features"])
    local close = UI.IconButton(window, "Close", function() window:Hide() end, 26)
    close:SetPoint("TOPRIGHT", -10, -10)
    local headLine = window:CreateTexture(nil, "ARTWORK")
    headLine:SetColorTexture(1, 1, 1, 0.08)
    headLine:SetPoint("TOPLEFT", 0, -44)
    headLine:SetPoint("TOPRIGHT", 0, -44)
    headLine:SetHeight(1)

    window.intro = UI.Text(window, 12, "LEFT", UI.MUTED)
    window.intro:SetPoint("TOPLEFT", PAD, -58)
    window.intro:SetWidth(W - 2 * PAD)
    window.intro:SetWordWrap(true)

    window.list = UI.ScrollArea(window)
    window.list:SetPoint("TOPLEFT", window.intro, "BOTTOMLEFT", 0, -10)
    window.list:SetPoint("RIGHT", window, "RIGHT", -PAD - 14, 0) -- room for the scrollbar

    local footLine = window:CreateTexture(nil, "ARTWORK")
    footLine:SetColorTexture(1, 1, 1, 0.08)
    footLine:SetPoint("BOTTOMLEFT", 0, 48)
    footLine:SetPoint("BOTTOMRIGHT", 0, 48)
    footLine:SetHeight(1)
    window.later = UI.Button(window, L["Later"], function() window:Hide() end, 110)
    window.later:SetPoint("BOTTOMLEFT", 12, 12)
    window.apply = UI.Button(window, L["Apply and reload"], Apply, 180)
    window.apply:SetPoint("BOTTOMRIGHT", -12, 12)
    window.apply.Text:SetTextColor(unpack(UI.ACCENT))
end

-- review = true: every shared feature, preselected as it is now (settings button, /mui shared)
local function Show(entries, review)
    if InCombatLockdown() then return ns.AfterCombat(function() Show(entries, review) end) end
    if not window then CreateWindow() end
    window.intro:SetText(review
        and L["Who does each job that mUI shares with your other addons. The side you don't pick switches off just this feature; the addon itself stays on. Takes effect after a reload."]
        or L["These jobs are done by mUI and by another addon at the same time. Pick who does each one: the other side switches off just this feature, the addon itself stays on. Both keeps it as it is."])
    window.later.Text:SetText(review and L["Done"] or L["Later"])
    local listHeight = Fill(entries, review)
    UpdateApply()
    window:SetHeight(58 + math.max(window.intro:GetStringHeight(), 12) + 10 + math.min(listHeight, LIST_MAX_H) + 16 + 48)
    window:Show()
    window:Raise()
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
end

function ns.ShowSharedFeatures()
    local found = ns.SharedFeaturesFound()
    if #found == 0 then
        ns.Print(L["None of your addons shares a feature with mUI."])
        return
    end
    Show(found, true)
end

ns.AddCommand("shared", L["Review shared features"], ns.ShowSharedFeatures)

-- After login: ask about features both sides do. Waits for the setup wizard, "What's new" and the
-- other-addon question (Core/OtherAddons.lua) so only one window asks at a time.
local WAIT, TRIES = 5, 24
local tries = 0
local function Busy()
    local setup, news = G("MeredanUISetup"), G("MeredanUIWhatsNew")
    if InCombatLockdown() then return true end
    if (setup and setup:IsShown()) or (news and news:IsShown()) then return true end
    return StaticPopup_Visible and StaticPopup_Visible("MEREDANUI_OTHER_ADDON") and true or false
end
local function AtLogin()
    if not (ns.char and ns.char.setupDone) then return end
    if Busy() then
        tries = tries + 1
        if tries < TRIES then ns.After("Timer SharedFeatures.lua:635", WAIT, AtLogin) end
        return
    end
    local open = Open()
    if #open > 0 then Show(open, false) end
end

ns:On("PLAYER_LOGIN", "SharedFeatures.lua:642", function() ns.After("Timer SharedFeatures.lua:642", 6, AtLogin) end)
