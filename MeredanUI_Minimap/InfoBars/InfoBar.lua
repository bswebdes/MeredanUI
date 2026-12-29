-- Info bar at the bottom center of the screen (intentionally ignores the 25 px screen margin).
-- Outlined text only, no background (Benny: the info bar never gets one). Fields are chosen in the settings; all fields share one
-- width and the bar grows with them (4 fields = width of the Shift bar).
--     [coins] 12.345    [bag] 42    [shield] 87 %    [gauge] 144
-- No labels: each field shows a small icon (spec field: the real spec icon).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local HEIGHT = 18

local bar
local cells = {}
-- Start of the session: at load the game may still report 0 gold, so it is taken once the world is
-- entered (otherwise the whole purse counted as earned, #114)
local sessionMoney
ns:On("PLAYER_ENTERING_WORLD", "InfoBar.lua:17", function()
    if not sessionMoney then sessionMoney = GetMoney() end
end)

-- Helpers ------------------------------------------------------------------------------------

-- Money as gold/silver/copper with colored suffixes ("1.234g 56s 78c"). Leading zero units are
-- dropped, inner ones kept (2g 0s 5c). Suffixes are the game's own, in the client's language (#129).
local COIN = { "|cffe6c35a" .. (GOLD_AMOUNT_SYMBOL or "g") .. "|r", "|cffc7cdd6" .. (SILVER_AMOUNT_SYMBOL or "s") .. "|r",
    "|cffd08a55" .. (COPPER_AMOUNT_SYMBOL or "c") .. "|r" }
local function Gold(copper)
    copper = math.max(math.floor(copper or 0), 0)
    local g, s, k = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return ("%s%s %d%s %d%s"):format(BreakUpLargeNumbers(g), COIN[1], s, COIN[2], k, COIN[3]) end
    if s > 0 then return ("%d%s %d%s"):format(s, COIN[2], k, COIN[3]) end
    return k .. COIN[3]
end

-- Shorter form for the bar: from 100 gold on, copper is omitted to keep the field narrow
local function GoldShort(copper)
    copper = math.max(math.floor(copper or 0), 0)
    if copper >= 1000000 then
        local g, s = math.floor(copper / 10000), math.floor(copper / 100) % 100
        return ("%s%s %d%s"):format(BreakUpLargeNumbers(g), COIN[1], s, COIN[2])
    end
    return Gold(copper)
end

-- Bag slots by type: only normal bags count for the field; quivers, ammo pouches and soul bags
-- are listed separately in the tooltip.
local SPECIAL_BAGS = { [1] = "Quiver", [2] = "Ammo pouch", [4] = "Soul bag" }
local function BagSlots()
    local normalFree, normalTotal, special = 0, 0, {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local total = C_Container.GetContainerNumSlots(bag) or 0
        if total > 0 then
            local free, family = C_Container.GetContainerNumFreeSlots(bag)
            free, family = free or 0, family or 0
            if family == 0 then
                normalFree, normalTotal = normalFree + free, normalTotal + total
            else
                local key = SPECIAL_BAGS[family] or "Special bag"
                special[key] = special[key] or { free = 0, total = 0 }
                special[key].free = special[key].free + free
                special[key].total = special[key].total + total
            end
        end
    end
    return normalFree, normalTotal, special
end

local function FreeColor(free)
    if free == 0 then return "|cffff4040" end
    if free <= 4 then return "|cffffc040" end
    return "|cffffffff"
end

local function DurabilityColor(percent)
    if percent < 25 then return "|cffff4040" end
    if percent < 60 then return "|cffffc040" end
    return "|cffffffff"
end

-- Icons use the character's class color
local function ClassColor()
    local _, class = UnitClass("player")
    local color = class and RAID_CLASS_COLORS[class]
    if color then return { color.r, color.g, color.b } end
    return { 0.6, 0.59, 0.56 }
end

local function Heading(text, second)
    if ns.TooltipHeading then ns.TooltipHeading(GameTooltip, text, second) else GameTooltip:AddLine(text, 1, 1, 1) end
end
local function Line(label, value) GameTooltip:AddDoubleLine(label, value, 0.8, 0.8, 0.8, 1, 1, 1) end

-- Ruleset name for display: the realm functions are empty on PvE, but our own Battle.net presence
-- reads "Forever - Normal - Tirisfal Glades" (Blizzard calls PvE "Normal", like the realm list)
local function Ruleset()
    local guid = UnitGUID("player")
    if not (guid and C_BattleNet and C_BattleNet.GetGameAccountInfoByGUID) then return nil end
    if issecretvalue and issecretvalue(guid) then return nil end
    local ok, info = pcall(C_BattleNet.GetGameAccountInfoByGUID, guid)
    local text = ok and info and info.richPresence
    if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return nil end
    local ruleset = text:match("^[^-]+ %- (.-) %- ")
    if ruleset == "Normal" then ruleset = "PvE" end
    return ruleset
end

-- Remember gold of all characters (for the tooltip), with faction and server
local function SaveMoney()
    ns.root.gold = ns.root.gold or {}
    local _, class = UnitClass("player")
    ns.root.gold[ns.charKey] = { money = GetMoney(), class = class, faction = UnitFactionGroup("player"),
        server = ns.ServerID() }
end

-- Gold tooltip: this session, every character, total. Shared with the bag and bank windows.
function ns.GoldTooltip()
    local faction, factionName = UnitFactionGroup("player")
    local color = PLAYER_FACTION_COLORS and PLAYER_FACTION_COLORS[faction == "Horde" and 0 or 1]
    local side = factionName and color and color:WrapTextInColorCode(factionName) or factionName
    local ruleset = Ruleset()
    if side and ruleset then side = side .. "|cff8c8c8c · " .. ruleset .. "|r" end
    Heading(L["Gold"])
    if side then GameTooltip:AddLine(side, 0.55, 0.55, 0.55) end
    local diff = GetMoney() - (sessionMoney or GetMoney())
    Line(L["This session"], (diff < 0 and "|cffff6060-" or "|cff60ff60+") .. Gold(math.abs(diff)) .. "|r")
    GameTooltip:AddLine(" ")
    local list, total = {}, 0
    for name, info in pairs(ns.root.gold or {}) do
        if ns.SameSide(name, info) then
            list[#list + 1] = { name = name, info = info }
            total = total + info.money
        end
    end
    table.sort(list, function(a, b) return a.info.money > b.info.money end)
    for _, entry in ipairs(list) do
        local color = entry.info.class and RAID_CLASS_COLORS[entry.info.class]
        local label = entry.name:match("^(.-) %- ") or entry.name -- all on one server: no realm suffix
        local name = color and color:WrapTextInColorCode(label) or label
        Line(name, Gold(entry.info.money))
    end
    GameTooltip:AddLine(" ")
    Line(L["Total"], Gold(total))
    if #list > 1 then GameTooltip:AddLine(L["Right-click: forget a character"], 0.55, 0.55, 0.55) end
end

-- Forget a character (deleted or no longer played): its gold, items for tooltips and mUI settings.
-- Logging in with it again brings it back with fresh data. The current character is not offered.
local function Forget(key)
    local root = ns.root
    for _, store in ipairs({ root.gold, root.items, root.chars, root.lfgListedAt }) do
        if type(store) == "table" then store[key] = nil end
    end
end
StaticPopupDialogs["MEREDANUI_FORGET_CHARACTER"] = {
    text = L["Forget %s?"],
    button1 = ACCEPT, button2 = CANCEL,
    OnAccept = function(_, key) if key then Forget(key) end end,
    showAlert = 1, timeout = 0, hideOnEscape = 1, whileDead = 1,
}
function ns.ForgetCharacterMenu(owner)
    local keys = {}
    for key in pairs(ns.root.gold or {}) do
        if key ~= ns.charKey then keys[#keys + 1] = key end
    end
    if #keys == 0 then return end
    table.sort(keys, function(a, b) return ns.CharDisplayName(a) < ns.CharDisplayName(b) end)
    GameTooltip:Hide()
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L["Forget character"])
        for _, key in ipairs(keys) do
            local info = ns.root.gold[key]
            local color = info and info.class and RAID_CLASS_COLORS[info.class]
            local label = ns.CharDisplayName(key)
            root:CreateButton(color and color:WrapTextInColorCode(label) or label, function()
                StaticPopup_Show("MEREDANUI_FORGET_CHARACTER", label, nil, key)
            end)
        end
    end)
end

-- Who's online (#65): guild and friends tooltips ---------------------------------------------

local MAX_ONLINE = 30 -- longer lists end in "+N more"
local classTokens -- localized class name -> class token (friend lists only give the localized name)
local function ClassToken(localized)
    if not classTokens then
        classTokens = {}
        for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
            for token, name in pairs(names) do classTokens[name] = token end
        end
    end
    return localized and classTokens[localized]
end

-- One line per player: "60 Name" in class colour on the left, zone on the right
local function OnlineLine(name, level, token, zone)
    local color = token and RAID_CLASS_COLORS[token]
    local left = color and color:WrapTextInColorCode(name) or name
    if level and level > 0 then left = ("|cff999999%d|r %s"):format(level, left) end
    GameTooltip:AddDoubleLine(left, zone or "", 1, 1, 1, 0.8, 0.8, 0.8)
end

-- Highest level first, then by name: the cut-off end of a long list is the low levels
local function ByLevel(a, b)
    local la, lb = a.level or 0, b.level or 0
    if la ~= lb then return la > lb end
    return a.name < b.name
end

local function OnlineList(title, entries, second)
    Heading(title, second)
    if #entries == 0 then
        GameTooltip:AddLine(L["Nobody online."], 0.6, 0.6, 0.6)
        return
    end
    local readable = true
    for _, e in ipairs(entries) do
        if issecretvalue(e.name) or issecretvalue(e.level) then readable = false break end
    end
    if readable then table.sort(entries, ByLevel) end
    for i = 1, math.min(#entries, MAX_ONLINE) do
        local e = entries[i]
        OnlineLine(e.name, e.level, e.token, e.zone)
    end
    if #entries > MAX_ONLINE then GameTooltip:AddLine(L["+%d more"]:format(#entries - MAX_ONLINE), 0.6, 0.6, 0.6) end
end

local function GuildTooltip()
    if not IsInGuild() then
        Heading(L["Guild"])
        GameTooltip:AddLine(L["Not in a guild."], 0.6, 0.6, 0.6)
        return
    end
    local entries = {}
    for i = 1, GetNumGuildMembers() do
        local name, _, _, level, _, zone, _, _, isOnline, _, class = GetGuildRosterInfo(i)
        if isOnline and name then
            entries[#entries + 1] = { name = Ambiguate(name, "guild"), level = level, token = class, zone = zone }
        end
    end
    OnlineList(GetGuildInfo("player") or L["Guild"], entries)
end

local BattleNetInWoW

-- WoW friends, below them Battle.net friends playing WoW (#65)
local function FriendsTooltip()
    local entries = {}
    for i = 1, C_FriendList.GetNumFriends() or 0 do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.connected and info.name then
            entries[#entries + 1] = { name = Ambiguate(info.name, "none"), level = info.level,
                token = ClassToken(info.className), zone = info.area }
        end
    end
    OnlineList(L["Friends"], entries)
    GameTooltip:AddLine(" ")
    OnlineList(L["Battle.net friends"], BattleNetInWoW(), true)
end

-- Battle.net friends only while they play WoW: character name, Battle.net name behind it
function BattleNetInWoW()
    local bnet = {}
    for i = 1, BNGetNumFriends() or 0 do
        local account = C_BattleNet.GetFriendAccountInfo(i)
        local game = account and account.gameAccountInfo
        if game and game.isOnline and game.clientProgram == BNET_CLIENT_WOW and game.characterName then
            local name = game.characterName
            if account.accountName then name = ("%s |cff82c5ff(%s)|r"):format(name, account.accountName) end
            bnet[#bnet + 1] = { name = name, level = game.characterLevel, token = ClassToken(game.className),
                zone = game.areaName }
        end
    end
    return bnet
end

-- Talents (Forever) ---------------------------------------------------------------------------

local function MainTree(trees)
    local main
    for _, tree in ipairs(trees or {}) do
        if tree.points > 0 and (not main or tree.points > main.points) then main = tree end
    end
    return main
end

-- "Arms  31 / 20 / 0" per spec group; the second group only once Forever has dual specs
local function TalentTooltip()
    local groups = GetNumSpecGroups and GetNumSpecGroups() or 1
    local active = C_SpecializationInfo.GetActiveSpecGroup and C_SpecializationInfo.GetActiveSpecGroup() or 1
    Heading(L["Talents"])
    for group = 1, groups do
        local trees = ns.TalentTrees and ns.TalentTrees(group)
        if trees then
            if groups > 1 then
                local label = group == 1 and L["Primary"] or L["Secondary"]
                if group == active then label = label .. " |cff8ecbb4(" .. L["active"] .. ")|r" end
                GameTooltip:AddLine(label, 0.8, 0.8, 0.8)
            end
            for _, tree in ipairs(trees) do
                local icon = tree.icon and ("|T%s:14:14:0:0:64:64:5:59:5:59|t "):format(tree.icon) or ""
                local r = tree.points > 0 and 1 or 0.6
                GameTooltip:AddDoubleLine(icon .. tree.name, tostring(tree.points), r, r, r, r, r, r)
            end
            local points = {}
            for i, tree in ipairs(trees) do points[i] = tree.points end
            GameTooltip:AddDoubleLine(" ", table.concat(points, " / "), 1, 1, 1, 0.6, 0.6, 0.6)
        end
    end
end

-- Click on the spec field (IDEA-017): Forever switches to the other talent spec (dual spec),
-- Retail opens a menu with the class's specs. Switching is a cast: not in combat.
local function OtherSpecGroup()
    local groups = GetNumSpecGroups and GetNumSpecGroups() or 1
    if groups < 2 or not C_SpecializationInfo.GetActiveSpecGroup then return end
    return C_SpecializationInfo.GetActiveSpecGroup() == 1 and 2 or 1
end

local function SwitchSpec(cell)
    if ns.IS_FOREVER and not OtherSpecGroup() then return end -- no dual spec: nothing to switch
    if InCombatLockdown() then
        UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT or L["Not in combat"], 1, 0.1, 0.1)
        return
    end
    if ns.IS_FOREVER then
        local other = OtherSpecGroup()
        if other then C_SpecializationInfo.SetActiveSpecGroup(other) end
        return
    end
    local count = GetNumSpecializations and GetNumSpecializations() or 0
    if count == 0 then return end
    GameTooltip:Hide()
    MenuUtil.CreateContextMenu(cell, function(_, root)
        root:CreateTitle(L["Spec"])
        for i = 1, count do
            local _, name, _, icon = C_SpecializationInfo.GetSpecializationInfo(i)
            if name then
                local label = icon and ("|T%s:14:14:0:0:64:64:5:59:5:59|t %s"):format(icon, name) or name
                root:CreateRadio(label, function(index) return C_SpecializationInfo.GetSpecialization() == index end,
                    function(index)
                        if C_SpecializationInfo.GetSpecialization() ~= index then C_SpecializationInfo.SetSpecialization(index) end
                    end, i)
            end
        end
    end)
end

local function SpecClickHint()
    if ns.IS_FOREVER then
        local other = OtherSpecGroup()
        if not other then return end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click: switch to %s"]:format(other == 1 and L["Primary"] or L["Secondary"]), 0.56, 0.8, 0.71)
    else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click: change specialization"], 0.56, 0.8, 0.71)
    end
end

-- Fields: text() returns the content, tooltip/click optional -------------------------------

local FIELDS = {
    {
        key = "gold", label = L["Gold"], icon = "Gold",
        text = function() return GoldShort(GetMoney()) end,
        click = function() if ns.ToggleBagWindow then ns.ToggleBagWindow() else ToggleAllBags() end end,
        rightClick = function(cell) ns.ForgetCharacterMenu(cell) end,
        tooltip = function() ns.GoldTooltip() end,
    },
    {
        key = "bags", label = L["Bags"], icon = "Bag",
        text = function()
            local free = BagSlots()
            return FreeColor(free) .. free .. "|r"
        end,
        click = function() if ns.ToggleBagWindow then ns.ToggleBagWindow() else ToggleAllBags() end end,
        tooltip = function()
            local free, total, special = BagSlots()
            Heading(L["Bags"])
            Line(L["Free slots"], ("%d/%d"):format(free, total))
            for _, key in ipairs({ "Quiver", "Ammo pouch", "Soul bag", "Special bag" }) do
                local info = special[key]
                if info then Line(L[key], ("%d/%d"):format(info.free, info.total)) end
            end
            local ammo = INVSLOT_AMMO and GetInventoryItemID("player", INVSLOT_AMMO)
            if ammo then
                Line(L["Ammo"], tostring(GetInventoryItemCount("player", INVSLOT_AMMO) or 0))
            end
        end,
    },
    {
        key = "durability", label = L["Durability"], icon = "Durability",
        text = function()
            local lowest = 100
            for slot = 1, 18 do
                local cur, max = GetInventoryItemDurability(slot)
                if cur and max and max > 0 then lowest = math.min(lowest, cur / max * 100) end
            end
            return DurabilityColor(lowest) .. math.floor(lowest) .. " %|r"
        end,
        click = function() ToggleCharacter("PaperDollFrame") end,
        tooltip = function()
            Heading(L["Durability"])
            local any = false
            for slot = 1, 18 do
                local cur, max = GetInventoryItemDurability(slot)
                if cur and max and max > 0 and cur < max then
                    local link = GetInventoryItemLink("player", slot)
                    local percent = cur / max * 100
                    Line(link or "?", DurabilityColor(percent) .. math.floor(percent) .. " %|r")
                    any = true
                end
            end
            if not any then GameTooltip:AddLine(L["Everything is fully repaired."], 0.8, 0.8, 0.8) end
        end,
    },
    {
        -- Frame rate and latency in one field: "101 | 23 ms" (world latency, else home)
        key = "fps", label = "FPS · ms", icon = "FPS", sample = "999 · 999 ms",
        text = function()
            local _, _, home, world = GetNetStats()
            local latency = world or home
            local fps = tostring(math.floor(GetFramerate() + 0.5))
            if type(latency) ~= "number" then return fps end
            return ("%s |cff999999·|r %d ms"):format(fps, latency)
        end,
        tooltip = function()
            local _, _, home, world = GetNetStats()
            Heading(L["Latency"])
            if type(home) == "number" then Line(L["Home"], home .. " ms") end
            if type(world) == "number" then Line(L["World"], world .. " ms") end
        end,
    },
    {
        key = "spec", label = L["Spec"], specIcon = true,
        text = function()
            if ns.IS_FOREVER then -- no specs in Forever: the talent tree with the most points (#74)
                local main = MainTree(ns.TalentTrees and ns.TalentTrees())
                return main and main.name or "–"
            end
            local index = C_SpecializationInfo.GetSpecialization()
            local name = index and select(2, C_SpecializationInfo.GetSpecializationInfo(index))
            return name or "–"
        end,
        tooltip = function()
            if ns.IS_FOREVER then
                TalentTooltip()
            else
                local loot = GetLootSpecialization and GetLootSpecialization() or 0
                local lootName = loot > 0 and select(2, GetSpecializationInfoByID(loot)) or L["Current specialization"]
                Heading(L["Spec"])
                Line(L["Loot specialization"], lootName or "–")
            end
            SpecClickHint()
        end,
        click = SwitchSpec,
    },
    {
        key = "guild", label = L["Guild"], icon = "Guild",
        text = function()
            if not IsInGuild() then return "–" end
            local _, online = GetNumGuildMembers()
            return tostring(online or 0)
        end,
        click = function() if ToggleGuildFrame then ToggleGuildFrame() end end,
        tooltip = GuildTooltip,
    },
    {
        key = "friends", label = L["Friends"], icon = "Friends",
        text = function()
            return tostring((C_FriendList.GetNumOnlineFriends() or 0) + #BattleNetInWoW())
        end,
        click = function() ToggleFriendsFrame(1) end,
        tooltip = FriendsTooltip,
    },
    {
        -- Forever only: skill of the primary weapon ("212/300"); tooltip lists all, primary first.
        -- Retail has no weapon skills, so the field is hidden there.
        key = "weaponskill", label = L["Weapon skill"], icon = "Combat", foreverOnly = true,
        text = function()
            local skill = ns.WeaponSkillFocus and ns.WeaponSkillFocus()
            if not skill then return "–" end
            local color = skill.rank >= skill.maxRank and "|cff999999" or "|cffffffff"
            return ("%s%d/%d|r"):format(color, skill.rank, skill.maxRank)
        end,
        click = function() ToggleCharacter("PaperDollFrame") end,
        tooltip = function()
            Heading(L["Weapon skills"])
            for _, skill in ipairs(ns.WeaponSkills and ns.WeaponSkills() or {}) do
                local done = skill.rank >= skill.maxRank
                local name = skill.equipped and (skill.name .. " |cff8ecbb4•|r") or skill.name
                GameTooltip:AddDoubleLine(name, ("%d/%d"):format(skill.rank, skill.maxRank),
                    0.8, 0.8, 0.8, done and 0.5 or 1, done and 0.5 or 1, done and 0.5 or 1)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["• = equipped weapon"], 0.6, 0.6, 0.6)
        end,
    },
    {
        -- Master volume (IDEA-029): wheel = louder/quieter in 5 % steps, click = all sound on/off.
        -- Sound CVars are not protected, so this works in combat too.
        key = "volume", label = L["Volume"], icon = "Volume", sample = "100 %", live = true,
        iconName = function() return GetCVar("Sound_EnableAllSound") == "0" and "VolumeOff" or "Volume" end,
        text = function()
            if GetCVar("Sound_EnableAllSound") == "0" then return "|cff7a776f" .. L["Muted"] .. "|r" end
            return ("%d %%"):format(math.floor((tonumber(GetCVar("Sound_MasterVolume")) or 0) * 100 + 0.5))
        end,
        click = function()
            SetCVar("Sound_EnableAllSound", GetCVar("Sound_EnableAllSound") == "0" and "1" or "0")
        end,
        wheel = function(delta)
            local volume = (tonumber(GetCVar("Sound_MasterVolume")) or 0) + delta * 0.05
            volume = math.max(0, math.min(1, math.floor(volume * 20 + 0.5) / 20))
            SetCVar("Sound_MasterVolume", volume)
            if GetCVar("Sound_EnableAllSound") == "0" then SetCVar("Sound_EnableAllSound", "1") end
        end,
        tooltip = function()
            Heading(L["Volume"])
            local muted = GetCVar("Sound_EnableAllSound") == "0"
            Line(L["Master"], muted and L["Muted"] or ("%d %%"):format(math.floor((tonumber(GetCVar("Sound_MasterVolume")) or 0) * 100 + 0.5)))
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Mouse wheel: louder / quieter"], 0.6, 0.6, 0.6)
            GameTooltip:AddLine(L["Click: sound on / off"], 0.6, 0.6, 0.6)
        end,
    },
    {
        key = "time", label = L["Time"], icon = "Clock", sample = ns.ClockSample,
        text = function() return ns.ClockText() end,
        click = function() ToggleCalendar() end,
        rightClick = function() ToggleTimeManager() end,
        tooltip = function()
            Heading(L["Time"])
            GameTooltip:AddLine(L["Click: calendar"], 0.6, 0.6, 0.6)
            GameTooltip:AddLine(L["Right-click: clock and alarm"], 0.6, 0.6, 0.6)
        end,
    },
}

-- Weapon skills (Forever) ---------------------------------------------------------------------
-- Weapon subclass -> skill line ID (Classic values)
local WEAPON_SKILL = {
    [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54, [5] = 160, [6] = 229, [7] = 43, [8] = 55,
    [10] = 136, [13] = 473, [15] = 173, [16] = 176, [18] = 226, [19] = 228,
}
local WEAPON_SLOTS = { 16, 17, 18 } -- main hand, off hand, ranged

-- Equipped weapon skills and the primary one: ranged for hunters, main hand for everyone else
-- (otherwise rogues would see their thrown weapon); falls back to the other slot.
local function EquippedSkillIDs()
    local ids = {}
    local primary = select(2, UnitClass("player")) == "HUNTER" and 18 or 16
    local fallback = primary == 18 and 16 or 18
    local bySlot = {}
    for _, slot in ipairs(WEAPON_SLOTS) do
        local itemID = GetInventoryItemID("player", slot)
        if itemID then
            local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
            local id = classID == Enum.ItemClass.Weapon and WEAPON_SKILL[subClassID]
            if id then
                ids[id] = true
                bySlot[slot] = id
            end
        end
    end
    return ids, bySlot[primary] or bySlot[fallback]
end

-- All weapon skills the character has (equipped first)
function ns.WeaponSkills()
    if not (C_SkillInfo and C_SkillInfo.GetNumSkillLines) then return {} end
    local weapon = {}
    for _, id in pairs(WEAPON_SKILL) do weapon[id] = true end
    local equipped, main = EquippedSkillIDs()
    local list = {}
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local info = C_SkillInfo.GetSkillLineInfo(i)
        if info and not info.isHeader and weapon[info.skillID] and info.maxRank and info.maxRank > 0 then
            list[#list + 1] = { name = info.name, rank = info.rank, maxRank = info.maxRank,
                equipped = equipped[info.skillID] or false, main = info.skillID == main }
        end
    end
    table.sort(list, function(a, b)
        if a.main ~= b.main then return a.main end
        if a.equipped ~= b.equipped then return a.equipped end
        return a.name < b.name
    end)
    return list
end

-- Skill of the primary weapon
function ns.WeaponSkillFocus()
    for _, skill in ipairs(ns.WeaponSkills()) do
        if skill.main then return skill end
    end
end

-- Display ------------------------------------------------------------------------------------

-- live: only the fields that change by the second (FPS, clock); everything else is event-driven
local LIVE = { fps = true, time = true }

-- Fields sit side by side with the same gap between their contents (fixed slots left wild gaps
-- next to short values). Fields that tick every second reserve the width of a sample text, so
-- their neighbours do not jump.
local GAP = 40
local MIN_TEXT = 60 -- a shortened field of another addon keeps at least this much text

-- Widest text a field of another addon may have so the bar fits the screen (nil = no limit).
-- Only those fields get shorter (with "..."), the longest first; mUI's own fields stay whole.
local function TextCap(shown, natural)
    local total, extra = 0, {}
    for i, cell in ipairs(shown) do
        total = total + natural[i] + (cell.icon and 17 or 0) + (i > 1 and ns.Snap(GAP) or 0)
        if cell.field.extra then extra[#extra + 1] = natural[i] end
    end
    local room = ns.Screen:GetWidth() - 2 * ns.Snap(ns.SCREEN_MARGIN)
    if total <= room or #extra == 0 then return end
    -- largest cap that saves enough: sum of min(width, cap) over the extra fields
    local need = total - room
    local low, high = MIN_TEXT, math.max(unpack(extra))
    for _ = 1, 20 do
        local mid = (low + high) / 2
        local saved = 0
        for _, w in ipairs(extra) do saved = saved + math.max(w - mid, 0) end
        if saved >= need then low = mid else high = mid end
    end
    return math.floor(low)
end

local dragging, dragX -- field being dragged and its left edge in the bar (see "Order" below)

local function Layout()
    local shown = bar.muiShown or {}
    local natural = {}
    for i, cell in ipairs(shown) do natural[i] = cell.text:GetUnboundedStringWidth() end
    local cap = TextCap(shown, natural)
    local x = 0
    for i, cell in ipairs(shown) do
        local width = natural[i]
        cell.muiCut = nil
        if cap and cell.field.extra and width > cap then
            width = cap
            cell.muiCut = true
        end
        cell.text:SetWidth(cell.muiCut and width or 0) -- fixed width + no wrap = "..." at the end
        if cell.field.sample then
            local sample = cell.field.sample
            cell.sizer:SetText(type(sample) == "function" and sample() or sample)
            width = math.max(width, cell.sizer:GetUnboundedStringWidth())
        end
        width = ns.Snap(width + (cell.icon and 17 or 0))
        local left = cell == dragging and dragX or x
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", bar, "TOPLEFT", left, 0)
        cell:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", left, 0)
        cell:SetWidth(width)
        cell.muiX, cell.muiWidth = x, width -- its slot, also while it is dragged
        x = x + width + ns.Snap(GAP)
    end
    bar:SetWidth(math.max(x - ns.Snap(GAP), 1))
end

local function Refresh(live)
    if not bar or not bar:IsShown() then return end
    live = live == true
    for _, cell in ipairs(cells) do
        if cell:IsShown() and (not live or LIVE[cell.field.key] or cell.field.live) then
            cell.text:SetText(cell.field.text())
            if cell.field.iconName and cell.icon then ns.SetIcon(cell.icon, cell.field.iconName()) end
            if cell.field.specIcon then
                local icon
                if ns.IS_FOREVER then
                    local main = MainTree(ns.TalentTrees and ns.TalentTrees())
                    icon = main and main.icon
                else
                    local index = C_SpecializationInfo.GetSpecialization()
                    icon = index and select(4, C_SpecializationInfo.GetSpecializationInfo(index))
                end
                cell.icon:SetTexture(icon)
                cell.icon:SetShown(icon ~= nil)
            end
        end
    end
    if not live then Layout() end
end

-- Is a field switched on? Plugin and broker fields are off until the player picks them (a plugin
-- can ask for on with enabled = true).
local fieldByKey = {}
function ns.InfoBarFieldOn(key)
    local value = ns.db.infoBar.fields[key]
    if value == nil then
        local field = fieldByKey[key]
        return field and field.defaultOn or false
    end
    return value and true or false
end

-- Bottom or top centre (setting infoBar.position), intentionally without the 25 px margin: the bar
-- has the strip at the screen edge to itself
local function AtTop() return ns.db.infoBar.position == "top" end
function ns.PlaceInfoBar()
    if not bar then return end
    local edge = UIParent:GetHeight() / 2 - 4 * ns.PixelSize()
    bar:ClearAllPoints()
    if AtTop() then
        ns.PlaceFromCenter(bar, "TOP", 0, edge)
    else
        ns.PlaceFromCenter(bar, "BOTTOM", 0, -edge)
    end
end

-- Space the info bar takes at the top of the screen (0 at the bottom or hidden): the XP bar starts
-- below it
function ns.InfoBarTopReserve()
    if not (bar and AtTop() and bar:IsShown()) then return 0 end
    return 4 * ns.PixelSize() + bar:GetHeight() + ns.Snap(4)
end

-- Tooltips open away from the screen edge
function ns.InfoBarTooltipOwner(cell)
    if AtTop() then
        GameTooltip:SetOwner(cell, "ANCHOR_BOTTOM", 0, -4)
    else
        GameTooltip:SetOwner(cell, "ANCHOR_TOP", 0, 4)
    end
end

-- Order: Shift+drag moves a field (infoBar.order = list of keys). Keys of fields that are off or whose
-- addon isn't loaded keep their place in the list; fields not in it come last.
local function OrderedKeys()
    local keys, seen = {}, {}
    for _, key in ipairs(ns.db.infoBar.order or {}) do
        if not seen[key] then
            seen[key] = true
            keys[#keys + 1] = key
        end
    end
    for _, field in ipairs(FIELDS) do
        if not seen[field.key] then
            seen[field.key] = true
            keys[#keys + 1] = field.key
        end
    end
    return keys
end

local function SortCells(list)
    if not ns.db.infoBar.order then return end
    local rank = {}
    for i, key in ipairs(OrderedKeys()) do rank[key] = i end
    table.sort(list, function(a, b) return rank[a.field.key] < rank[b.field.key] end)
end

-- Put a field directly before or after another one
local function MoveField(key, target, after)
    local keys = {}
    for _, k in ipairs(OrderedKeys()) do
        if k == target and not after then keys[#keys + 1] = key end
        if k ~= key then keys[#keys + 1] = k end
        if k == target and after then keys[#keys + 1] = key end
    end
    ns.db.infoBar.order = keys
    SortCells(bar.muiShown)
end

local function StopDrag()
    local cell = dragging
    if not cell then return end
    dragging, dragX = nil, nil
    bar:SetScript("OnUpdate", nil)
    cell:SetFrameLevel(bar:GetFrameLevel() + 1)
    cell:SetAlpha(cell:IsMouseOver() and 0.75 or 1)
    ns.After("Timer InfoBar.lua:drag", 0, function() cell.muiDragged = nil end) -- the release is no click
    Layout()
end

local function DragStep(grab)
    if not IsMouseButtonDown("LeftButton") then return StopDrag() end
    local cell, shown = dragging, bar.muiShown
    local index = tIndexOf(shown, cell)
    if not index then return StopDrag() end -- switched off meanwhile
    local x = GetCursorPosition() / bar:GetEffectiveScale() - bar:GetLeft() - grab
    dragX = math.min(math.max(x, 0), math.max(bar:GetWidth() - cell.muiWidth, 0))
    -- swap once the leading edge passes the middle of a neighbour; a fast move passes several
    local target, after
    for i = index + 1, #shown do
        local other = shown[i]
        if dragX + cell.muiWidth > other.muiX + other.muiWidth / 2 then target, after = other, true end
    end
    for i = index - 1, 1, -1 do
        local other = shown[i]
        if dragX < other.muiX + other.muiWidth / 2 then target, after = other, false end
    end
    if target then MoveField(cell.field.key, target.field.key, after) end
    Layout()
end

local function StartDrag(cell)
    if dragging or not IsShiftKeyDown() or not cell.muiX then return end
    dragging, dragX = cell, cell.muiX
    cell.muiDragged = true
    cell:SetFrameLevel(bar:GetFrameLevel() + 5)
    cell:SetAlpha(1)
    GameTooltip:Hide()
    local grab = GetCursorPosition() / bar:GetEffectiveScale() - bar:GetLeft() - cell.muiX
    ns.SetOnUpdate(bar, "OnUpdate InfoBar.lua:drag", function() DragStep(grab) end)
end

-- Lay out visible fields evenly across the bar
function ns.UpdateInfoBar()
    if not bar then return end
    local mode = ns.VisibilityMode(ns.db.infoBar.mode)
    -- shown/hidden at the top changes the top strip everything else stays below (ns.TopMargin)
    local wasShown = bar:IsShown()
    bar:SetShown(mode ~= "hidden")
    bar.muiMouseover = mode == "mouseover"
    -- at the bottom the bars above it take its room or give it back (ns.BottomMargin)
    local bottom = ns.BottomMargin()
    local bottomChanged = bar.muiBottom and bar.muiBottom ~= bottom
    bar.muiBottom = bottom
    if ((AtTop() and wasShown ~= bar:IsShown()) or bottomChanged) and ns.Relayout then ns.Relayout() end
    local shown = {}
    for _, cell in ipairs(cells) do
        local on = ns.InfoBarFieldOn(cell.field.key)
        if cell.field.foreverOnly and not ns.IS_FOREVER then on = false end
        cell:SetShown(on)
        if on then shown[#shown + 1] = cell end
    end
    SortCells(shown)
    bar.muiShown = shown
    Refresh()
end

local function CreateCell(field)
    local cell = CreateFrame("Button", nil, bar)
    cell.field = field
    cell.text = ns.CreateText(cell, 12, "CENTER", "OUTLINE")
    cell.text:SetWordWrap(false)
    -- Icon left of the value; both centered together in the cell
    if field.icon then
        cell.icon = ns.UI.Icon(cell, field.icon, 12, ClassColor())
    elseif field.specIcon or field.texture then
        cell.icon = cell:CreateTexture(nil, "OVERLAY")
        cell.icon:SetSize(13, 13)
        cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if field.texture then cell.icon:SetTexture(field.texture) end
    end
    if cell.icon then
        cell.icon:SetPoint("LEFT")
        cell.text:SetPoint("LEFT", cell.icon, "RIGHT", 4, 0)
    else
        cell.text:SetPoint("LEFT")
    end
    if field.sample then -- hidden twin text that measures the reserved width (Layout)
        cell.sizer = ns.CreateText(cell, 12, "LEFT", "OUTLINE")
        cell.sizer:Hide()
    end
    ns.SetScript(cell, "OnEnter", "OnEnter InfoBar.lua:860", function(self)
        if dragging then return end
        cell:SetAlpha(0.75) -- subtle hover feedback
        if field.onEnter then -- broker: draws its own tooltip
            field.onEnter(self)
            if self.muiCut and GameTooltip:IsOwned(self) then -- shortened: full text on top
                GameTooltip:AddLine(self.text:GetText(), 1, 1, 1, true)
                GameTooltip:Show()
            elseif self.muiCut then
                ns.InfoBarTooltipOwner(self)
                GameTooltip:SetText(self.text:GetText(), 1, 1, 1, 1, true)
                GameTooltip:Show()
            end
            return
        end
        if field.tooltip then
            ns.InfoBarTooltipOwner(self)
            field.tooltip(GameTooltip)
            GameTooltip:Show()
        end
    end)
    ns.SetScript(cell, "OnLeave", "OnLeave InfoBar.lua:881", function(self)
        cell:SetAlpha(1)
        if field.onLeave then field.onLeave(self) end
        GameTooltip:Hide()
    end)
    cell:RegisterForDrag("LeftButton")
    ns.SetScript(cell, "OnDragStart", "OnDragStart InfoBar.lua:drag", StartDrag)
    ns.SetScript(cell, "OnDragStop", "OnDragStop InfoBar.lua:drag", StopDrag)
    if field.wheel then
        cell:EnableMouseWheel(true)
        ns.SetScript(cell, "OnMouseWheel", "OnMouseWheel InfoBar.lua:891", function(self, delta)
            field.wheel(delta)
            Refresh(true)
            if GameTooltip:IsOwned(self) and field.tooltip then -- the value in the tooltip follows
                GameTooltip:ClearLines()
                field.tooltip(GameTooltip)
                GameTooltip:Show()
            end
        end)
    end
    if field.click then
        if field.rightClick or field.anyButton then cell:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        ns.SetScript(cell, "OnClick", "OnClick InfoBar.lua:903", function(self, button)
            if self.muiDragged then return end
            if button == "RightButton" and field.rightClick then field.rightClick(self) else field.click(self, button) end
            if field.wheel then -- volume: show the new state at once
                Refresh(true)
                if GameTooltip:IsOwned(self) and field.tooltip then
                    GameTooltip:ClearLines(); field.tooltip(GameTooltip); GameTooltip:Show()
                end
            end
        end)
    end
    return cell
end

-- Gold exactly as in the info bar (icon, short value, tooltip on hover) for other windows
local goldDisplays = {}
function ns.GoldDisplay(parent)
    local cell = CreateFrame("Button", nil, parent)
    cell.text = ns.CreateText(cell, 12, "LEFT", "OUTLINE")
    cell.icon = ns.UI.Icon(cell, "Gold", 12, ClassColor())
    cell.icon:SetPoint("LEFT")
    cell.text:SetPoint("LEFT", cell.icon, "RIGHT", 4, 0)
    function cell:Update()
        self.text:SetText(GoldShort(GetMoney()))
        self:SetSize(16 + self.text:GetUnboundedStringWidth(), 16)
    end
    ns.SetScript(cell, "OnEnter", "OnEnter InfoBar.lua:929", function(self)
        self:SetAlpha(0.75)
        GameTooltip:SetOwner(self, "ANCHOR_TOP", 0, 4)
        ns.GoldTooltip()
        GameTooltip:Show()
    end)
    ns.SetScript(cell, "OnLeave", "OnLeave InfoBar.lua:935", function(self)
        self:SetAlpha(1)
        GameTooltip:Hide()
    end)
    cell:RegisterForClicks("RightButtonUp")
    ns.SetScript(cell, "OnClick", "OnClick InfoBar.lua:940", function(self) ns.ForgetCharacterMenu(self) end)
    cell:Update()
    goldDisplays[#goldDisplays + 1] = cell
    return cell
end

-- Fields of plugins and LibDataBroker data sources ------------------------------------------------
-- They come after mUI's own fields. A field registered again (same key) keeps its cell and takes
-- the new functions.

local function AddField(field)
    local old = fieldByKey[field.key]
    fieldByKey[field.key] = field
    if old then
        for i, f in ipairs(FIELDS) do if f == old then FIELDS[i] = field end end
        for _, cell in ipairs(cells) do
            if cell.field == old then
                cell.field = field
                if field.texture and cell.icon and cell.icon.SetTexture then cell.icon:SetTexture(field.texture) end
            end
        end
    else
        FIELDS[#FIELDS + 1] = field
        if bar then cells[#cells + 1] = CreateCell(field) end
    end
    if bar then ns.UpdateInfoBar() end
end
ns.AddInfoBarField = AddField

-- A refresh on the next frame: brokers can change their text many times a second
local refreshPending = false
function ns.RefreshInfoBar()
    if refreshPending then return end
    refreshPending = true
    ns.After("Timer InfoBar.lua:refresh", 0, function()
        refreshPending = false
        Refresh()
    end)
end

-- LibDataBroker "data source" objects (Titan Panel and ChocolateBar show the same ones). Launchers
-- are minimap buttons: they belong to the addon bar (Minimap/AddonBar.lua).
local function BrokerText(object)
    local text = object.text
    if text == nil and object.value ~= nil then text = tostring(object.value) .. (object.suffix or "") end
    return text ~= nil and tostring(text) or ""
end

local function AddBroker(name, object)
    if type(name) ~= "string" or type(object) ~= "table" or object.type ~= "data source" then return end
    local key = "broker:" .. name
    if fieldByKey[key] then return end
    AddField({
        key = key, label = object.label or name, texture = object.icon, extra = true, anyButton = true,
        text = function()
            local ok, text = pcall(BrokerText, object)
            return ok and text or ""
        end,
        onEnter = function(cell)
            if object.OnEnter then
                pcall(object.OnEnter, cell)
            elseif object.OnTooltipShow then
                ns.InfoBarTooltipOwner(cell)
                pcall(object.OnTooltipShow, GameTooltip)
                GameTooltip:Show()
            end
        end,
        onLeave = function(cell) if object.OnLeave then pcall(object.OnLeave, cell) end end,
        click = function(cell, button) if object.OnClick then pcall(object.OnClick, cell, button) end end,
    })
end

local brokersWatched = false
local function ScanBrokers()
    local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
    if not ldb then return end
    for name, object in ldb:DataObjectIterator() do AddBroker(name, object) end
    if brokersWatched then return end
    brokersWatched = true
    local watcher = {}
    ldb.RegisterCallback(watcher, "LibDataBroker_DataObjectCreated", function(_, name, object) AddBroker(name, object) end)
    ldb.RegisterCallback(watcher, "LibDataBroker_AttributeChanged", function(_, name, attribute, value)
        local field = fieldByKey["broker:" .. name]
        if not field then return end
        if attribute == "icon" then
            for _, cell in ipairs(cells) do
                if cell.field == field and cell.icon and cell.icon.SetTexture then cell.icon:SetTexture(value) end
            end
            field.texture = value
        elseif (attribute == "text" or attribute == "value" or attribute == "suffix") and ns.InfoBarFieldOn(field.key) then
            ns.RefreshInfoBar()
        end
    end)
end

-- Plugin and broker fields for the settings: { key, label }, plugins first
function ns.InfoBarExtraFields()
    ScanBrokers() -- a broker addon loaded on demand shows up here too
    local list = {}
    for _, field in ipairs(FIELDS) do
        if field.extra then list[#list + 1] = { key = field.key, label = field.label, broker = field.key:find("^broker:") ~= nil } end
    end
    table.sort(list, function(a, b)
        if a.broker ~= b.broker then return not a.broker end
        return tostring(a.label):lower() < tostring(b.label):lower()
    end)
    return list
end

ns:On("PLAYER_LOGIN", "InfoBar.lua:1049", function()
    SaveMoney()
    -- collect plugin and broker fields before the bar exists: AddField builds a cell itself once
    -- there is a bar, the loop below would then add a second one (BUG-008)
    for _, field in ipairs(ns.pluginInfoFields or {}) do
        if not fieldByKey[field.key] then AddField(field) end
    end
    ScanBrokers()
    bar = CreateFrame("Frame", "MeredanUIInfoBar", UIParent)
    bar:SetSize(ns.ExtraBarWidth(), ns.Snap(HEIGHT))
    bar:SetFrameStrata("LOW")
    for _, field in ipairs(FIELDS) do cells[#cells + 1] = CreateCell(field) end

    -- Bottom center, intentionally without the 25 px margin
    ns.OnLayout(ns.PlaceInfoBar)
    ns.layoutFrames.infobar = bar
    ns.RegisterMouseover(bar)

    ns.UpdateInfoBar()
    ns.NewTicker("Timer InfoBar.lua:1068", 1, function() Refresh(true) end) -- FPS and clock
    if IsInGuild() then C_GuildInfo.GuildRoster() end
end)

ns:On("PLAYER_MONEY", "InfoBar.lua:1072", function()
    SaveMoney()
    Refresh()
    for _, cell in ipairs(goldDisplays) do cell:Update() end
end)
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "UPDATE_INVENTORY_DURABILITY", "PLAYER_SPECIALIZATION_CHANGED",
    "PLAYER_LOOT_SPEC_UPDATED", "GUILD_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED",
    "SKILL_LINES_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "CHAT_MSG_SKILL", "TRAIT_CONFIG_UPDATED",
    "ACTIVE_TALENT_GROUP_CHANGED" }) do
    ns:On(event, "InfoBar.lua:1081", function() Refresh() end)
end
