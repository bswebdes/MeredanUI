-- Forever: "Edit weights" window. Picks this character's weight profile (or the mUI default) and
-- edits the profile's weights per talent tree. All reads and writes go through ns.WeightProfiles
-- (Upgrades/WeightProfiles.lua), which calls ns.WeightsChanged on every change.
--
--   +- mUI · Edit weights ------------------------------------------- [x] -+
--   |  [ Shadow                v ]   [New] [Duplicate] [Rename] [Delete]   |
--   |  [ Discipline ] [ Holy ] [ Shadow ]                                  |
--   |  Intellect                [ 0.26 ]   Spirit                [ 0.25 ] |
--   |  ...                                                                 |
--   |  Unsaved changes            [Discard] [Save] [ Reset tree to default ] |
--   +----------------------------------------------------------------------+
--
-- A typed weight waits in `pending` until Save writes it; Discard drops it. With the default picked
-- the fields are read-only and "Copy to edit" makes a profile from it.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end

local L = ns.L
local Profiles = ns.WeightProfiles

local W, PAD = 680, 16
local TOP_PROFILE, TOP_TABS, TOP_LIST, FOOT = 58, 98, 138, 56
local ROW_H, FIELD_W, COL_GAP = 26, 76, 24
local LIST_H = 13 * ROW_H
local H = TOP_LIST + LIST_H + 12 + FOOT
local AREA_W = W - 2 * PAD - 17 -- the scrollbar sits outside the area's right edge
local COL_W = math.floor((AREA_W - 2 - COL_GAP) / 2)
local DEFAULT = "default" -- dropdown value of the mUI default (profile ids are numbers)
local CONFIRM_SECONDS = 3 -- Delete and Reset wait this long for their second click
local DANGER = { 0.9, 0.31, 0.31 } -- the delete red of AuctionHouse.lua and Friends.lua

-- Blizzard's stat names where the client has them; mUI's own strings for the rest
local GLOBAL_LABELS = {
    str = "SPELL_STAT1_NAME", agi = "SPELL_STAT2_NAME", sta = "SPELL_STAT3_NAME",
    int = "SPELL_STAT4_NAME", spi = "SPELL_STAT5_NAME",
    ap = "ITEM_MOD_ATTACK_POWER_SHORT", rap = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
    sp = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", heal = "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
    hit = "ITEM_MOD_HIT_RATING_SHORT", crit = "ITEM_MOD_CRIT_RATING_SHORT",
    haste = "ITEM_MOD_HASTE_RATING_SHORT", exp = "ITEM_MOD_EXPERTISE_RATING_SHORT",
    arp = "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", spellpen = "ITEM_MOD_SPELL_PENETRATION_SHORT",
    def = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", dodge = "ITEM_MOD_DODGE_RATING_SHORT",
    parry = "ITEM_MOD_PARRY_RATING_SHORT", block = "ITEM_MOD_BLOCK_RATING_SHORT",
    blockvalue = "ITEM_MOD_BLOCK_VALUE_SHORT", armor = "RESISTANCE0_NAME",
    mp5 = "ITEM_MOD_MANA_REGENERATION_SHORT",
}
local MUI_LABELS = {
    feral = L["Feral attack power"], arcane = L["Arcane damage"], fire = L["Fire damage"],
    frost = L["Frost damage"], holy = L["Holy damage"], nature = L["Nature damage"],
    shadow = L["Shadow damage"], mhdps = L["Main hand DPS"], ohdps = L["Off hand DPS"],
    rangeddps = L["Ranged DPS"], wskill = L["Weapon skill"],
}

local function Label(key)
    local global = GLOBAL_LABELS[key]
    return (global and _G[global]) or MUI_LABELS[key] or key
end

-- At most 4 decimals, trailing zeros dropped, with the client's decimal mark
local function Format(value)
    if not value or value == 0 then return "0" end
    local text = ("%.4f"):format(value):gsub("0+$", ""):gsub("%.$", "")
    if text == "-0" then return "0" end
    return (text:gsub("%.", L["DECIMAL_SEPARATOR"]))
end

local function Class()
    return (select(2, UnitClass("player")))
end

local window
local tabs, fields = {}, {}
local tree = 1 -- tree on screen: 1-3, or "bear"
local prompt   -- "new" or "rename" while the name box is open
local armedFor, armTimer -- { button, id, tree }: the button waiting for its second click, and for what
-- Typed weights not saved yet: pending[profile id][tree][key] = value. Memory only, gone on /reload.
-- Empty tables are removed, so a profile has an entry exactly when it has something to save.
local pending = {}
local RATINGS_NOTE = L["Weights per point. Ratings: 1 % hit = 10, 1 % crit = 14."]

-- Trees with weights for the class: 1-3, plus the druid's bear
local function TreeKeys()
    local keys = { 1, 2, 3 }
    local defaults = ns.FOREVER_WEIGHTS and ns.FOREVER_WEIGHTS[Class()]
    if defaults and defaults.bear then keys[#keys + 1] = "bear" end
    return keys
end

-- Tab name: the talent tree's name, a plain number until the talent data has loaded
local function TreeLabel(key, trees)
    if key == "bear" then return L["Bear"] end
    local info = trees and trees[key]
    return ns.ForeverTreeName(Class(), key, info and info.name) or tostring(key)
end

-- name when no other profile has it, else name with the first free number ("Shadow 2"), a number
-- already on name replaced. ignoreId: the profile being renamed, whose own name does not count.
local function UniqueName(name, ignoreId)
    local taken = {}
    for _, profile in ipairs(Profiles.List(Class())) do
        if profile.id ~= ignoreId then taken[profile.name] = true end
    end
    if not taken[name] then return name end
    local base = (name:gsub(" %d+$", ""))
    if not taken[base] then return base end
    local n = 2
    while taken[base .. " " .. n] do n = n + 1 end
    return base .. " " .. n
end

-- Name for a new profile: the tree on screen ("Shadow"), the class name before talent data loads
local function NewName()
    local trees = ns.TalentTrees and ns.TalentTrees()
    local info = trees and trees[tree]
    local base = (tree == "bear" and L["Bear"]) or ns.ForeverTreeName(Class(), tree, info and info.name) or UnitClass("player")
    return UniqueName(base)
end

-- The selected profile, or nil for the mUI default
local function Current()
    local id = Profiles.Selected()
    return id and Profiles.Get(Class(), id)
end

-- Weights shown for the current tree: the profile's, or the defaults (read-only)
local function ShownWeights(profile)
    if profile then return profile.trees[tree] end
    local defaults = ns.FOREVER_WEIGHTS and ns.FOREVER_WEIGHTS[Class()]
    return defaults and defaults[tree]
end

local function PendingValue(id, at, key)
    local trees = pending[id]
    local weights = trees and trees[at]
    return weights and weights[key]
end

-- value nil takes the key out; trees and profiles left empty go with it
local function SetPending(id, at, key, value)
    if value ~= nil then
        pending[id] = pending[id] or {}
        pending[id][at] = pending[id][at] or {}
        pending[id][at][key] = value
        return
    end
    local trees = pending[id]
    local weights = trees and trees[at]
    if not weights then return end
    weights[key] = nil
    if next(weights) == nil then trees[at] = nil end
    if next(trees) == nil then pending[id] = nil end
end

local function PendingTree(id, at)
    return pending[id] and pending[id][at]
end

local function TintTab(tab)
    if tab.unsaved then tab.text:SetTextColor(unpack(ns.UI.ACCENT)) end
end

-- What a field shows: the pending value when there is one, else the saved one
local function Shown(id, at, key, weights)
    local value = PendingValue(id, at, key)
    if value == nil then value = weights[key] end
    return value
end

-- Button labels are accent while enabled, muted while disabled and red while Delete or Reset waits
-- for its second click, after hover and clicks too: UI.Button puts UI.TEXT back on leave.
local function Paint(button)
    local color = ns.UI.ACCENT
    if not button:IsEnabled() then color = ns.UI.MUTED elseif button.danger then color = DANGER end
    button.Text:SetTextColor(unpack(color))
end

-- Hover and press: a disabled button shows neither, the waiting button keeps its red label
local function Quiet(button)
    if not button:IsEnabled() then
        button.muiBevel("normal")
        Paint(button)
    elseif button.danger then
        Paint(button)
    end
end

local function ActionButton(parent, label, onClick, width)
    local button = ns.UI.Button(parent, label, onClick, width)
    button:SetMotionScriptsWhileDisabled(true) -- so OnLeave still runs after a disable under the cursor
    ns.HookScript(button, "OnEnter", "OnEnter WeightsEditor.lua:190", Quiet)
    ns.HookScript(button, "OnMouseDown", "OnMouseDown WeightsEditor.lua:191", Quiet)
    ns.HookScript(button, "OnMouseUp", "OnMouseUp WeightsEditor.lua:192", Quiet)
    ns.HookScript(button, "OnLeave", "OnLeave WeightsEditor.lua:193", Paint)
    -- Copy to edit and Reset swap places on a click: a hidden button may miss its OnLeave
    ns.HookScript(button, "OnShow", "OnShow WeightsEditor.lua:195", function(self)
        self.muiBevel("normal")
        Paint(self)
    end)
    Paint(button)
    return button
end

-- Only on a change, so a refresh leaves the hover look of the button under the cursor alone
local function SetButtonEnabled(button, on)
    if (button:IsEnabled() and true or false) == on then return end
    button:SetEnabled(on)
    button.muiBevel("normal")
    Paint(button)
end

-- The armed button (Delete or Reset) back to its normal look. Runs on the timeout and before every
-- change of what the window shows (Settle, Refresh), so the confirm look never stays behind.
local function Disarm()
    if armTimer then armTimer:Cancel() end
    local button = armedFor and armedFor.button
    armTimer, armedFor = nil, nil
    if not (button and button.danger) then return end
    button.danger = nil
    button.Text:SetText(button == window.delete and L["Delete"] or L["Reset tree to default"])
    Paint(button)
end

-- First click on Delete or Reset: the button asks for a second click within CONFIRM_SECONDS. Only
-- one button waits at a time. tree is nil for Delete.
local function Arm(button, id, at)
    Disarm()
    armedFor = { button = button, id = id, tree = at }
    button.danger = true
    button.Text:SetText(button == window.delete and L["Confirm delete"] or L["Confirm reset"])
    Paint(button)
    armTimer = ns.NewTimer("Timer WeightsEditor.lua:231", CONFIRM_SECONDS, Disarm)
end

local function Refresh()
    if not window then return end
    if armedFor and armedFor.id ~= Profiles.Selected() then Disarm() end
    for id in pairs(pending) do -- a profile deleted elsewhere takes its pending values along
        if not Profiles.Get(Class(), id) then pending[id] = nil end
    end
    local profile = Current()
    window.current:SetText(profile and profile.name or L["mUI default"])
    for _, button in ipairs({ window.duplicate, window.rename, window.delete }) do
        SetButtonEnabled(button, profile ~= nil)
    end
    window.copy:SetShown(not profile)
    window.reset:SetShown(profile ~= nil)
    local unsaved = profile ~= nil and pending[profile.id] ~= nil
    window.save:SetShown(profile ~= nil)
    window.discard:SetShown(profile ~= nil)
    SetButtonEnabled(window.save, unsaved)
    SetButtonEnabled(window.discard, unsaved)
    window.note:SetText(unsaved and L["Unsaved changes"] or RATINGS_NOTE)
    window.note:SetTextColor(unpack(unsaved and ns.UI.ACCENT or ns.UI.MUTED))
    -- the note keeps clear of the leftmost footer button
    window.note:ClearAllPoints()
    window.note:SetPoint("LEFT", window, "BOTTOMLEFT", PAD, 28)
    window.note:SetPoint("RIGHT", profile and window.discard or window.copy, "LEFT", -12, 0)
    -- a tab with pending values has an accent label, so changes on a hidden tree can be found
    for key, tab in pairs(tabs) do
        tab:SetActive(key == tree)
        tab.unsaved = profile ~= nil and PendingTree(profile.id, key) ~= nil
        TintTab(tab)
    end

    local weights = ShownWeights(profile) or {}
    local editable = profile ~= nil and profile.trees[tree] ~= nil
    for _, box in ipairs(fields) do
        if not editable and box:HasFocus() then
            box.editProfile = nil -- the profile went away under the cursor: drop the typed text
            box:ClearFocus()
        end
        local shown = profile and Shown(profile.id, tree, box.key, weights) or weights[box.key]
        if not box:HasFocus() then box:SetText(Format(shown)) end
        local waiting = profile ~= nil and PendingValue(profile.id, tree, box.key) ~= nil
        box:SetTextColor(unpack(waiting and ns.UI.ACCENT or ns.UI.TEXT))
        box:SetAlpha(editable and 1 or 0.5)
        box:EnableMouse(editable)
    end
end

-- Puts a field's text into the pending values of the profile and tree it was typed for. Invalid
-- text keeps the value shown before. An unchanged value changes nothing, nor does the text the field
-- showed: Format keeps 4 decimals, so taking it back would round a longer weight. A value equal to
-- the saved one is not pending.
local function Commit(box)
    local id, at = box.editProfile, box.editTree
    if not id then return end
    box.editProfile, box.editTree = nil, nil
    local class = Class()
    local profile = Profiles.Get(class, id)
    local weights = profile and profile.trees[at]
    if not weights then return end
    local key = box.key
    local saved = weights[key] or 0
    local text = box:GetText()
    local value = ns.ParseWeight(text)
    local shown = Shown(id, at, key, weights)
    if value ~= nil and text ~= Format(shown) and value ~= (shown or 0) then
        SetPending(id, at, key, value ~= saved and value or nil)
    end
    if at == tree and id == Profiles.Selected() then box:SetText(Format(Shown(id, at, key, weights))) end
    Refresh() -- nothing is written, so WeightsChanged will not: Save, the note and the colour follow here
end

local function ClosePrompt()
    if not prompt then return end
    prompt = nil
    window.name:ClearFocus()
    window.name:Hide()
    window.pick:Show()
end

-- Before anything changes what the window shows: save the field being typed in, close the name box,
-- put the armed button back to normal
local function Settle()
    for _, box in ipairs(fields) do
        if box:HasFocus() then
            Commit(box)
            box:ClearFocus()
        end
    end
    ClosePrompt()
    Disarm()
end

-- Name box in place of the dropdown, for New and Rename. Enter confirms; Esc or any other loss of
-- focus cancels. An empty name does nothing; a name another profile has gets a number.
local function OpenPrompt(kind, text)
    Settle()
    prompt = kind
    window.pick:Hide()
    window.name:SetText(text)
    window.name:Show()
    window.name:SetFocus()
    window.name:HighlightText()
end

local function ConfirmPrompt()
    local kind = prompt
    local name = strtrim(window.name:GetText() or "")
    ClosePrompt()
    if name == "" then return end
    local class = Class()
    if kind == "new" then
        local id = Profiles.Create(class, UniqueName(name))
        if id then Profiles.Select(id) end
    elseif kind == "rename" then
        local id = Profiles.Selected()
        if id then Profiles.Rename(class, id, UniqueName(name, id)) end
    end
    Refresh()
end

local function SelectTree(key)
    Settle()
    tree = key
    Refresh()
end

local function OpenProfileList(owner)
    Settle()
    local items = { { value = DEFAULT, label = L["mUI default"] } }
    for _, profile in ipairs(Profiles.List(Class())) do
        items[#items + 1] = { value = profile.id, label = profile.name }
    end
    ns.UI.OpenList(owner, items, Profiles.Selected() or DEFAULT, function(value)
        Profiles.Select(value ~= DEFAULT and value or nil)
        Refresh()
    end)
end

-- A new profile from the defaults, named after the tree on screen, and picked
local function CopyDefault()
    Settle()
    local id = Profiles.Create(Class(), NewName())
    if id then Profiles.Select(id) end
    Refresh()
end

local function DuplicateCurrent()
    Settle()
    local profile = Current()
    if not profile then return end
    local id = Profiles.Duplicate(Class(), profile.id, UniqueName(profile.name))
    if id then Profiles.Select(id) end
    Refresh()
end

-- Two clicks: the first arms the button, the second within CONFIRM_SECONDS deletes (no undo)
local function DeleteCurrent()
    local profile = Current()
    local confirmed = profile ~= nil and armedFor ~= nil and armedFor.button == window.delete
        and armedFor.id == profile.id
    Settle() -- disarms too
    if not profile then return end
    if confirmed then
        pending[profile.id] = nil
        Profiles.Delete(Class(), profile.id)
        Refresh()
    else
        Arm(window.delete, profile.id)
    end
end

-- Two clicks, like Delete: the second within CONFIRM_SECONDS, on the same tree, resets it and
-- drops its pending values
local function ResetCurrentTree()
    local profile = Current()
    local confirmed = profile ~= nil and armedFor ~= nil and armedFor.button == window.reset
        and armedFor.id == profile.id and armedFor.tree == tree
    Settle() -- disarms too
    if not profile then return end
    if confirmed then
        local trees = pending[profile.id]
        if trees then
            trees[tree] = nil
            if next(trees) == nil then pending[profile.id] = nil end
        end
        Profiles.ResetTree(Class(), profile.id, tree)
        Refresh()
    else
        Arm(window.reset, profile.id, tree)
    end
end

-- Writes the selected profile's pending values in one go, then clears them
local function SaveCurrent()
    Settle()
    local id = Profiles.Selected()
    if id then
        local changes = pending[id]
        pending[id] = nil
        if changes then Profiles.SetWeights(Class(), id, changes) end
    end
    Refresh()
end

local function DiscardCurrent()
    Settle()
    local id = Profiles.Selected()
    if id then pending[id] = nil end
    Refresh()
end

local function CreateField(parent, key, index)
    local UI = ns.UI
    local column, line = (index - 1) % 2, math.floor((index - 1) / 2)
    local x, y = column * (COL_W + COL_GAP), -line * ROW_H
    local label = UI.Text(parent, 12, "LEFT")
    label:SetPoint("LEFT", parent, "TOPLEFT", x + 4, y - ROW_H / 2)
    label:SetWidth(COL_W - FIELD_W - 12)
    label:SetWordWrap(false)
    label:SetText(Label(key))

    local box = UI.EditBox(parent, 22)
    box:SetWidth(FIELD_W)
    box:SetPoint("RIGHT", parent, "TOPLEFT", x + COL_W, y - ROW_H / 2)
    box:SetJustifyH("RIGHT")
    box:SetMaxLetters(10)
    box.key = key
    ns.HookScript(box, "OnEditFocusGained", "OnEditFocusGained WeightsEditor.lua:461", function(self)
        Disarm() -- typing a weight is another action: Delete and Reset must not stay armed through it
        self.editProfile, self.editTree = Profiles.Selected(), tree
        self:HighlightText()
    end)
    ns.HookScript(box, "OnEditFocusLost", "OnEditFocusLost WeightsEditor.lua:466", Commit)
    -- Save and Discard must take the click that ends the typing, before Enter or focus loss
    -- has made the text pending
    ns.HookScript(box, "OnTextChanged", "OnTextChanged WeightsEditor.lua:469", function(_, userInput)
        if not userInput then return end
        SetButtonEnabled(window.save, true)
        SetButtonEnabled(window.discard, true)
    end)
    ns.SetScript(box, "OnEnterPressed", "OnEnterPressed WeightsEditor.lua:474", box.ClearFocus)
    ns.SetScript(box, "OnEscapePressed", "OnEscapePressed WeightsEditor.lua:475", function(self)
        self.editProfile = nil -- Esc drops the typed text
        self:ClearFocus()
        Refresh()
    end)
    return box
end

local function CreateWindow()
    local UI = ns.UI
    window = CreateFrame("Frame", "MeredanUIWeightsEditor", UIParent)
    if ns.Motion then ns.Motion.Window(window) end -- opens with a short rise and fade (Core/Motion.lua)
    window:SetSize(W, H)
    window:SetPoint("CENTER", 0, 40)
    window:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window it is opened from
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    ns.SetScript(window, "OnDragStart", "OnDragStart WeightsEditor.lua:495", window.StartMoving)
    ns.SetScript(window, "OnDragStop", "OnDragStop WeightsEditor.lua:496", window.StopMovingOrSizing)
    UI.Box(window, ns.RuneBackground(0.98), true)
    tinsert(UISpecialFrames, "MeredanUIWeightsEditor")
    ns.RuneFrame(window)
    ns.SetScript(window, "OnHide", "OnHide WeightsEditor.lua:500", function()
        Settle()
        UI.CloseList()
    end)

    local head = UI.Text(window, 15, "LEFT")
    head:SetPoint("TOPLEFT", 16, -16)
    head:SetText("m" .. UI.ACCENT_HEX .. "UI|r  ·  " .. L["Edit weights"])
    local close = UI.IconButton(window, "Close", function() window:Hide() end, 26)
    close:SetPoint("TOPRIGHT", -10, -10)
    local headLine = window:CreateTexture(nil, "ARTWORK")
    headLine:SetColorTexture(1, 1, 1, 0.08)
    headLine:SetPoint("TOPLEFT", 0, -44)
    headLine:SetPoint("TOPRIGHT", 0, -44)
    headLine:SetHeight(1)

    -- profile line: buttons from the right, the dropdown takes the rest
    -- sized for the longer confirm label, so the line does not shift when Delete asks again
    window.delete = ActionButton(window, L["Confirm delete"], DeleteCurrent, 88)
    window.delete.Text:SetText(L["Delete"])
    window.delete:SetPoint("TOPRIGHT", -PAD, -TOP_PROFILE)
    window.rename = ActionButton(window, L["Rename"], function()
        local profile = Current()
        if profile then OpenPrompt("rename", profile.name) end
    end, 88)
    window.rename:SetPoint("RIGHT", window.delete, "LEFT", -6, 0)
    window.duplicate = ActionButton(window, L["Duplicate"], DuplicateCurrent, 88)
    window.duplicate:SetPoint("RIGHT", window.rename, "LEFT", -6, 0)
    window.new = ActionButton(window, L["New"], function() OpenPrompt("new", NewName()) end, 88)
    window.new:SetPoint("RIGHT", window.duplicate, "LEFT", -6, 0)

    local pick = CreateFrame("Button", nil, window)
    pick:SetHeight(26)
    pick:SetPoint("TOPLEFT", PAD, -TOP_PROFILE)
    pick:SetPoint("RIGHT", window.new, "LEFT", -10, 0)
    local pickBg = UI.Box(pick)
    window.current = UI.Text(pick, 12, "LEFT")
    window.current:SetPoint("LEFT", 8, 0)
    window.current:SetPoint("RIGHT", -24, 0)
    window.current:SetWordWrap(false)
    local arrow = UI.Icon(pick, "ChevronDown", 16, UI.ACCENT)
    arrow:SetPoint("RIGHT", -6, 0)
    ns.SetScript(pick, "OnEnter", "OnEnter WeightsEditor.lua:542", function() pickBg:SetColorTexture(unpack(ns.UI.HOVER)) end)
    ns.SetScript(pick, "OnLeave", "OnLeave WeightsEditor.lua:543", function() pickBg:SetColorTexture(unpack(ns.UI.FIELD)) end)
    ns.SetScript(pick, "OnClick", "OnClick WeightsEditor.lua:544", OpenProfileList)
    window.pick = pick

    local name = UI.EditBox(window, 26)
    name:SetPoint("TOPLEFT", pick, "TOPLEFT")
    name:SetPoint("BOTTOMRIGHT", pick, "BOTTOMRIGHT")
    name:SetMaxLetters(32)
    ns.SetScript(name, "OnEnterPressed", "OnEnterPressed WeightsEditor.lua:551", ConfirmPrompt)
    ns.SetScript(name, "OnEscapePressed", "OnEscapePressed WeightsEditor.lua:552", ClosePrompt)
    ns.HookScript(name, "OnEditFocusLost", "OnEditFocusLost WeightsEditor.lua:553", ClosePrompt)
    name:Hide()
    window.name = name

    -- one tab per talent tree (labels are set on every open)
    local previous
    for _, key in ipairs(TreeKeys()) do
        local tab = UI.Tab(window, "", function() SelectTree(key) end)
        if previous then
            tab:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", 4, 0)
        else
            tab:SetPoint("TOPLEFT", PAD, -TOP_TABS)
            UI.TabBaseline(window, tab, PAD)
        end
        ns.HookScript(tab, "OnLeave", "OnLeave WeightsEditor.lua:567", TintTab) -- SetActive on leave puts the plain colour back
        tabs[key] = tab
        previous = tab
    end

    -- two columns of fields, left to right
    local list = UI.ScrollArea(window)
    list:SetPoint("TOPLEFT", PAD, -TOP_LIST)
    list:SetSize(AREA_W, LIST_H)
    for index, key in ipairs(ns.WEIGHT_KEYS) do
        fields[index] = CreateField(list.child, key, index)
    end
    list:SetContentHeight(math.ceil(#ns.WEIGHT_KEYS / 2) * ROW_H)

    local footLine = window:CreateTexture(nil, "ARTWORK")
    footLine:SetColorTexture(1, 1, 1, 0.08)
    footLine:SetPoint("BOTTOMLEFT", 0, FOOT)
    footLine:SetPoint("BOTTOMRIGHT", 0, FOOT)
    footLine:SetHeight(1)
    window.reset = ActionButton(window, L["Reset tree to default"], ResetCurrentTree, 180)
    window.reset:SetPoint("BOTTOMRIGHT", -12, 15)
    window.save = ActionButton(window, L["Save"], SaveCurrent, 88)
    window.save:SetPoint("RIGHT", window.reset, "LEFT", -6, 0)
    window.discard = ActionButton(window, L["Discard"], DiscardCurrent, 88)
    window.discard:SetPoint("RIGHT", window.save, "LEFT", -6, 0)
    window.copy = ActionButton(window, L["Copy to edit"], CopyDefault, 180)
    window.copy:SetPoint("BOTTOMRIGHT", -12, 15)
    window.note = UI.Text(window, 12, "LEFT", UI.MUTED)
    window.note:SetPoint("LEFT", window, "BOTTOMLEFT", PAD, 28)
    window.note:SetWordWrap(true)
    window.note:SetText(RATINGS_NOTE)
end

local function Show()
    if not window then CreateWindow() end
    -- open on the tree the scoring uses; tree names can arrive after the window was built
    local active, bear = 1, false
    if ns.ForeverActiveTree then active, bear = ns.ForeverActiveTree() end
    tree = (bear and tabs.bear and "bear") or (tabs[active] and active) or 1
    local trees = ns.TalentTrees and ns.TalentTrees()
    for key, tab in pairs(tabs) do tab.text:SetText(TreeLabel(key, trees)) end
    window:Show()
    Refresh() -- after Show: the tabs measure their labels, and hidden text can measure 0
    window:Raise()
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
end

-- Opens the window, or closes it when it is open (the settings button)
function ns.ShowWeightsEditor()
    if window and window:IsShown() then
        window:Hide()
        return
    end
    Show()
end

-- Changes made elsewhere (the profile choice in the settings) show while the window is open
ns.Hook("Hook WeightsEditor.lua:624", ns, "WeightsChanged", function()
    if window and window:IsShown() then Refresh() end
end)
