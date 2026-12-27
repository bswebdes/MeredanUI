-- Buff helper (Forever, Comfort: buffHelper, #45): one button at the top of the toasts (below the
-- queue entry, if any) shows the next
-- friendly player nearby (nameplates) or in your group who lacks your class buff. Click or key
-- binding ("Buff nearby player") casts it on them, then the next one comes up.
--
--   [AI]  Thalor          +4
--         Arcane Intellect
--
-- The button is a secure spell button aimed at the unit token (no /target, the target stays).
-- Attributes only change out of combat; in combat the button hides (state driver).
-- Auras of other players can be secret (instances, battlegrounds): those players are skipped.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end

local SCAN_EVERY = 1
local MAX_GROUP = 40
local MAX_PLATES = 40

-- class -> buff spell (rank 1 ID; the name casts the highest rank). Paladins: Wisdom for mana
-- users, Might for the rest; any blessing counts as buffed.
local BUFF_OF_CLASS = { MAGE = 1459, PRIEST = 1243, DRUID = 1126 }
local BLESSING_WISDOM, BLESSING_MIGHT = 19742, 19740
local BLESSINGS = { 19740, 19742, 20217, 1038, 19977, 20911 }
local MANA_CLASSES = { PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true, SHAMAN = true, PALADIN = true, HUNTER = true }

local button, current, waiting, shownState, demo
local justBuffed = {} -- name -> time: skipped for a moment after a click (the aura arrives later)
local SKIP_AFTER_CLICK = 3

-- own frame colour per buff (border, soft glow from the left, icon frame)
local BUFF_COLOR = {
    [1459] = { 0.45, 0.75, 1 },      -- Arcane Intellect: arcane blue
    [1243] = { 0.95, 0.92, 0.75 },   -- Fortitude: holy white
    [1126] = { 0.95, 0.5, 0.9 },     -- Mark of the Wild: druid violet
    [19742] = { 0.55, 0.7, 1 },      -- Blessing of Wisdom: light blue
    [19740] = { 1, 0.65, 0.25 },     -- Blessing of Might: warm orange
}
local playerClass = select(2, UnitClass("player"))

local function Enabled() return ns.db.buffHelper ~= false and (BUFF_OF_CLASS[playerClass] or playerClass == "PALADIN") end

local function Name(id) return C_Spell.GetSpellName(id) end

local function Known(id) return IsPlayerSpell(id) end

-- the buff this player should get from us (spellID), or nil
local function BuffFor(unit)
    if playerClass == "PALADIN" then
        local _, class = UnitClass(unit)
        local want = MANA_CLASSES[class] and BLESSING_WISDOM or BLESSING_MIGHT
        if not Known(want) then want = Known(BLESSING_MIGHT) and BLESSING_MIGHT or nil end
        return want
    end
    local id = BUFF_OF_CLASS[playerClass]
    return id and Known(id) and id or nil
end

local function Readable(v) return v ~= nil and not issecretvalue(v) end

-- All ranks, weakest first (Classic data). A weaker rank on the player gets overwritten with ours.
local RANKS = {
    [1459] = { 1459, 1460, 1461, 10156, 10157 },                 -- Arcane Intellect
    [1243] = { 1243, 1244, 1245, 2791, 10937, 10938 },           -- Power Word: Fortitude
    [1126] = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 },       -- Mark of the Wild
    [19742] = { 19742, 19850, 19852, 19853, 19854, 25290 },      -- Blessing of Wisdom
    [19740] = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 }, -- Blessing of Might
}

local function RankIndex(baseID, spellID)
    for i, id in ipairs(RANKS[baseID] or {}) do
        if id == spellID then return i end
    end
end

-- strongest known rank the unit can take: buffs need the target within 10 levels of the rank
local function BestRank(baseID, unit)
    local level = UnitLevel(unit)
    local cap = Readable(level) and level > 0 and level + 10 or nil
    local best, bestIndex
    for i, id in ipairs(RANKS[baseID] or { baseID }) do
        local learned = C_Spell.GetSpellLevelLearned(id) or 0
        if Known(id) and (not cap or learned <= cap) then best, bestIndex = id, i end
    end
    return best, bestIndex
end

-- rank (index) of our buff on the unit: 0 = none, nil = can't tell (secret) or another blessing
local function CurrentRank(unit, baseID)
    local others = playerClass == "PALADIN" and BLESSINGS or {}
    for _, id in ipairs(others) do
        if id ~= baseID then
            local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, Name(id) or "", "HELPFUL")
            if not ok or (aura ~= nil and issecretvalue(aura)) then return nil end
            if aura then return nil end -- another paladin's blessing: leave it
        end
    end
    local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, Name(baseID) or "", "HELPFUL")
    if not ok then return nil end
    if aura == nil then return 0 end
    if issecretvalue(aura) or not Readable(aura.spellId) then return nil end
    return RankIndex(baseID, aura.spellId) or #(RANKS[baseID] or { 1 }) -- unknown ID: count as strongest
end

-- returns base buff ID (colour, icon) and the rank ID to cast, or nil
local function Candidate(unit)
    if not UnitExists(unit) or UnitIsUnit(unit, "player") then return end
    local isPlayer, friend, dead, connected = UnitIsPlayer(unit), UnitIsFriend("player", unit), UnitIsDeadOrGhost(unit), UnitIsConnected(unit)
    if not (Readable(isPlayer) and isPlayer and Readable(friend) and friend) then return end
    if not Readable(dead) or dead or (Readable(connected) and not connected) then return end
    local baseID = BuffFor(unit)
    if not baseID then return end
    local inRange = C_Spell.IsSpellInRange(baseID, unit)
    if not Readable(inRange) or not inRange then return end
    local castID, castIndex = BestRank(baseID, unit)
    local have = CurrentRank(unit, baseID)
    if not castID or not have or have >= castIndex then return end
    return baseID, castID
end

local function Units()
    local list = {}
    if IsInRaid() then
        for i = 1, MAX_GROUP do list[#list + 1] = "raid" .. i end
    else
        for i = 1, 4 do list[#list + 1] = "party" .. i end
    end
    -- nameplate tokens directly (Forever's plates keep the token in .unitToken, not the classic
    -- .namePlateUnitToken); Candidate() skips the ones that don't exist
    for i = 1, MAX_PLATES do list[#list + 1] = "nameplate" .. i end
    return list
end

-- first player in need (group first, then nearby) + how many more
local function Scan()
    local first, count, seen = nil, 0, {}
    for _, unit in ipairs(Units()) do
        local guid = UnitGUID(unit)
        local key = Readable(guid) and guid or unit
        if not seen[key] then
            seen[key] = true
            local spellID, castID = Candidate(unit)
            local name = UnitName(unit)
            local recent = Readable(name) and justBuffed[name] and GetTime() - justBuffed[name] < SKIP_AFTER_CLICK
            if spellID and not recent then
                count = count + 1
                if not first then first = { unit = unit, spellID = spellID, castID = castID } end
            end
        end
    end
    return first, count
end

local function ShowButton(on)
    if InCombatLockdown() or on == shownState then return end
    shownState = on
    if on then
        RegisterStateDriver(button, "visibility", "[combat] hide; show")
    else
        UnregisterStateDriver(button, "visibility")
        button:Hide()
    end
    -- toasts move below the button while it shows
    if ns.SetToastReserve then ns.SetToastReserve("buff", on and (button:GetHeight() + ns.Snap(ns.TOAST_GAP)) or 0) end
end

local function Paint(spellID)
    local c = BUFF_COLOR[spellID] or ns.UI.ACCENT
    for _, edge in ipairs(button.edges) do edge:SetVertexColor(c[1], c[2], c[3], 1) end
    for _, edge in ipairs(button.iconEdges) do edge:SetVertexColor(c[1], c[2], c[3], 1) end
    button.glow:SetGradient("HORIZONTAL", CreateColor(c[1], c[2], c[3], 0.28), CreateColor(c[1], c[2], c[3], 0))
end

-- fill the button (real or preview)
local function Fill(spellID, name, class, more)
    button.icon:SetTexture(C_Spell.GetSpellTexture(spellID))
    local color = class and RAID_CLASS_COLORS[class]
    button.name:SetText(name or "")
    if color then button.name:SetTextColor(color.r, color.g, color.b) end
    button.spell:SetText(Name(spellID) or "")
    button.more:SetText(more > 0 and ("+" .. more) or "")
    Paint(spellID)
end

local function Update()
    if not button or demo or InCombatLockdown() then return end
    local first, count = nil, 0
    if Enabled() and not UnitIsDeadOrGhost("player") and not UnitOnTaxi("player") then first, count = Scan() end
    if first and first.unit:find("^nameplate") and not Readable(UnitName(first.unit)) then first = nil end
    current = first
    if not first then return ShowButton(false) end
    local name = UnitName(first.unit)
    -- the exact rank: "Mark of the Wild(Rank 5)" in the macro, the rank's ID for group members
    local rank = C_Spell.GetSpellSubtext(first.castID)
    local spell = Name(first.castID) .. ((rank and rank ~= "") and ("(" .. rank .. ")") or "")
    if first.unit:find("^nameplate") then
        -- casting at a nameplate token does nothing in Forever (no cast, no error): target the
        -- player by name, cast, then go back to the previous target (like BuffYou)
        button:SetAttribute("type", "macro"); button:SetAttribute("unit", nil) -- a group member who left would block the click
        button:SetAttribute("macrotext", ("/target %s\n/cast %s\n/targetlasttarget"):format(name, spell))
    else
        button:SetAttribute("type", "spell")
        button:SetAttribute("unit", first.unit)
        button:SetAttribute("spell", first.castID)
    end
    local _, class = UnitClass(first.unit)
    Fill(first.spellID, Readable(name) and name or "", Readable(class) and class or nil, count - 1)
    ShowButton(true)
end

local function Request()
    if waiting then return end
    waiting = true
    ns.After("Timer BuffHelper.lua:214", 0.2, function() waiting = false; Update() end)
end

local function Create()
    local UI = ns.UI
    local size = ns.Snap(ns.TOAST_HEIGHT - 8)
    button = CreateFrame("Button", "MeredanUIBuffButton", UIParent, "SecureActionButtonTemplate")
    button:SetSize(ns.Snap(ns.TOAST_WIDTH), ns.Snap(ns.TOAST_HEIGHT))
    button:SetFrameStrata("HIGH")
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetAttribute("type", "spell")
    button:Hide()
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(ns.STYLE.panelColor))
    ns.RuneFrame(button, { small = true })
    -- own frame in the buff's colour: 2px border and a glow fading out from the left
    button.glow = button:CreateTexture(nil, "BORDER")
    button.glow:SetAllPoints()
    button.glow:SetColorTexture(1, 1, 1, 1)
    button.edges = ns.AddBorder(button, true, 2)
    local box = CreateFrame("Frame", nil, button)
    box:SetSize(size, size)
    box:SetPoint("LEFT", ns.Snap(4), 0)
    ns.AddSlotBackground(box)
    button.iconEdges = ns.AddItemFrame(box, nil, 2)
    button.icon = box:CreateTexture(nil, "ARTWORK")
    ns.InsetItemIcon(box, button.icon, nil, 2)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.06)
    button.more = UI.Text(button, 12, "RIGHT", UI.MUTED)
    button.more:SetPoint("RIGHT", -8, 0)
    button.name = UI.Text(button, 12, "LEFT")
    button.name:SetPoint("TOPLEFT", box, "TOPRIGHT", 8, -1)
    button.name:SetPoint("RIGHT", button.more, "LEFT", -6, 0)
    button.name:SetWordWrap(false)
    button.spell = UI.Text(button, 11, "LEFT", UI.MUTED)
    button.spell:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 8, 1)
    button.spell:SetPoint("RIGHT", button.more, "LEFT", -6, 0)
    button.spell:SetWordWrap(false)
    -- after the cast the next player comes up
    -- (the clicked player is skipped briefly, so a second click doesn't hit them again)
    ns.SetScript(button, "PostClick", "PostClick BuffHelper.lua:258", function()
        local name = current and UnitName(current.unit)
        if Readable(name) then justBuffed[name] = GetTime() end
        ns.After("Timer BuffHelper.lua:261", 0.3, Update)
    end)
end

-- Below the queue entry at the top of the toast column. Anchored to UIParent with the toast
-- holder's position (not to the holder itself: a secure button anchored to a frame that moves in
-- combat would block it), re-placed out of combat.
local function Place()
    if not button or InCombatLockdown() then return end
    local holder = ns.ToastHolder
    button:ClearAllPoints()
    if holder and holder:GetLeft() then
        local scale = holder:GetEffectiveScale() / UIParent:GetEffectiveScale()
        button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", holder:GetLeft() * scale,
            holder:GetTop() * scale - (ns.ToastReserveOf and ns.ToastReserveOf("queue") or 0))
    else
        button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 20, -20)
    end
end

function ns.UpdateBuffHelper()
    if not button then return end
    Place()
    Update()
end

ns:On("PLAYER_LOGIN", "BuffHelper.lua:287", function()
    if not (BUFF_OF_CLASS[playerClass] or playerClass == "PALADIN") then return end
    Create()
    Place()
    if ns.OnLayout then ns.OnLayout(Place) end
    ns.OnToastReserveChanged = Place
    if ns.ToastHolder then ns.Hook("Hook BuffHelper.lua:293", ns.ToastHolder, "SetPoint", Place) end
    ns.NewTicker("Timer BuffHelper.lua:294", SCAN_EVERY, Update) -- range changes as people move
    ns:On("NAME_PLATE_UNIT_ADDED", "BuffHelper.lua:295", Request)
    ns:On("NAME_PLATE_UNIT_REMOVED", "BuffHelper.lua:296", Request)
    ns:On("GROUP_ROSTER_UPDATE", "BuffHelper.lua:297", Request)
    ns:On("PLAYER_REGEN_ENABLED", "BuffHelper.lua:298", Update)
    ns:On("UNIT_AURA", "BuffHelper.lua:299", function(_, unit) if current and unit == current.unit then Request() end end)
end)

-- Preview (/mui t): loops through all buffs with sample players, the click does nothing
local DEMO = {
    { 1459, "Thalor", "WARRIOR", 4 }, { 1243, "Felyra", "ROGUE", 2 }, { 1126, "Brakk", "HUNTER", 0 },
    { 19742, "Lunara", "PRIEST", 3 }, { 19740, "Gorim", "WARRIOR", 1 },
}
local demoTicker, demoIndex = nil, 0
local function DemoStep()
    demoIndex = demoIndex % #DEMO + 1
    local d = DEMO[demoIndex]
    Fill(d[1], d[2], d[3], d[4])
end

ns.BuffHelperDemo = {
    Start = function()
        if not button or InCombatLockdown() then return end
        demo = true
        button:SetAttribute("type", nil)
        demoIndex = 0
        DemoStep()
        demoTicker = ns.NewTicker("Timer BuffHelper.lua:321", 2, DemoStep)
        shownState = nil
        ShowButton(true)
    end,
    Stop = function()
        if not demo or InCombatLockdown() then return end
        demo = false
        if demoTicker then demoTicker:Cancel() end
        demoTicker = nil
        button:SetAttribute("type", "spell")
        shownState = nil
        ShowButton(false)
        Update()
    end,
    IsActive = function() return demo end,
}

