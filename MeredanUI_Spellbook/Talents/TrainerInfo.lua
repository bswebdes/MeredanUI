-- Trainer knowledge for the player's class (WoW Forever), from Data/TrainerData.lua: which trainer
-- spells are waiting, leveling advice per spell rank (recommended / optional / skip) and the class
-- quest chains still open. Used by the spellbook's trainer tab, the level-up display and the
-- trainer window. Advice marks follow the setting "trainerAdvice".
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
local L = ns.L

local T = {}
ns.TrainerInfo = T

local data, byID

local function Allowed(entry, race, faction)
    if entry.fa and entry.fa ~= faction then return false end
    if entry.ra then
        for _, id in ipairs(entry.ra) do
            if id == race then return true end
        end
        return false
    end
    return true
end

-- Class quests other than ability chains: quest givers in the other faction's zones aren't for us
-- (race lists there often just name every race; the starting-zone quests are open to every race of
-- the faction)
local FACTION_ZONES = {
    ["Stormwind City"] = "Alliance", ["Ironforge"] = "Alliance", ["Darnassus"] = "Alliance", ["Elwynn Forest"] = "Alliance",
    ["Dun Morogh"] = "Alliance", ["Teldrassil"] = "Alliance", ["Darkshore"] = "Alliance", ["Loch Modan"] = "Alliance",
    ["Redridge Mountains"] = "Alliance", ["Orgrimmar"] = "Horde", ["Thunder Bluff"] = "Horde", ["Undercity"] = "Horde",
    ["Durotar"] = "Horde", ["Mulgore"] = "Horde", ["Tirisfal Glades"] = "Horde", ["The Barrens"] = "Horde",
}
local function QuestFits(chain, _, faction)
    if chain.cat == "ability" then return true end
    local home = chain.st and FACTION_ZONES[chain.st.z]
    return not home or home == faction
end

-- the player's class table, filtered to what this character can learn (built once)
local function Data()
    if data ~= nil then return data or nil end
    local _, class = UnitClass("player")
    local make = ns.IS_FOREVER and ns.TrainerData and ns.TrainerData[class]
    data = make and make() or false
    ns.TrainerData = nil -- the other classes' functions can go
    if not data then return nil end
    local _, _, race = UnitRace("player")
    local faction = UnitFactionGroup("player")
    local spells = {}
    byID = {}
    for _, spell in ipairs(data.spells) do
        if Allowed(spell, race, faction) then
            spells[#spells + 1] = spell
            byID[spell.id] = spell
        end
    end
    data.spells = spells
    local quests = {}
    for _, chain in ipairs(data.quests) do
        if Allowed(chain, race, faction) then
            -- race-specific start: the one for this race
            for _, s in ipairs(chain.sts or {}) do
                if Allowed(s, race, faction) then
                    chain.st, chain.lv = s.st or chain.st, s.lv or chain.lv
                    break
                end
            end
            if QuestFits(chain, race, faction) then quests[#quests + 1] = chain end
        end
    end
    data.quests = quests
    return data
end

function T.Has() return Data() ~= nil end

function T.AdviceOn() return ns.db and ns.db.trainerAdvice ~= false end

-- Learned, or replaced by a higher rank: Forever reports a lower rank as not known once a higher one
-- is learned, so walk each known rank's chain (req = previous rank) down. Rebuilt per Waiting() call.
local superseded = {}
local function Known(id) return superseded[id] or C_SpellBook.IsSpellKnown(id) end

local function MarkSuperseded()
    wipe(superseded)
    for _, spell in ipairs(data.spells) do
        if C_SpellBook.IsSpellKnown(spell.id) then
            local todo = { spell }
            while #todo > 0 do
                local current = table.remove(todo)
                for _, id in ipairs(current.req or {}) do
                    if not superseded[id] then
                        superseded[id] = true
                        if byID[id] then todo[#todo + 1] = byID[id] end
                    end
                end
            end
        end
    end
end

local function AnyKnown(list)
    for _, id in ipairs(list) do
        if Known(id) then return true end
    end
    return false
end

local GERMAN = ns.LOCALE == "deDE"

-- advice for a spell rank: code ("r" recommended, "o" optional, "s" skip), reason in the client language
-- A rank can have its own advice for the player's talent spec (ps = { fire/bear/... = { a, en, de } })
-- or role (ro = { tank/heal/dps = ... }), e.g. resurrection: skip solo, recommended for healers. Spec
-- wins over role. Both from the talents (Core/Shared.lua).
local function AdviceOf(spell)
    local own = spell.ps and spell.ps[ns.TalentSpec()] or spell.ro and spell.ro[ns.TalentRole()]
    if own and own.a then return own.a, GERMAN and own.de or own.en end
    return spell.a, GERMAN and spell.de or spell.en
end

function T.Advice(spellID)
    if not (T.AdviceOn() and spellID and Data()) then return end
    local spell = byID[spellID]
    if not (spell and spell.a) then return end
    return AdviceOf(spell)
end

-- Advice for every spec of the class: { r = { spec, ... }, o = { ... }, s = { ... } } with the entries
-- of ns.SpecList (Core/Shared.lua), in tree order. nil without advice or before the talent data loads.
function T.AdviceBySpec(spellID)
    if not (T.AdviceOn() and spellID and Data()) then return end
    local spell = byID[spellID]
    if not (spell and spell.a) then return end
    local specs = ns.SpecList and ns.SpecList()
    if not specs then return end
    local out = { r = {}, o = {}, s = {} }
    for _, spec in ipairs(specs) do
        local own = spell.ps and spell.ps[spec.key] or spell.ro and spell.ro[spec.role]
        local list = out[own and own.a or spell.a]
        if list then list[#list + 1] = spec end
    end
    return out
end

local LABELS = {
    r = { "Recommended", { 0.557, 0.796, 0.706 } },
    o = { "Optional", { 0.788, 0.671, 0.447 } },
    s = { "You can skip it", { 0.64, 0.6, 0.53 } },
}
function T.AdviceLabel(code)
    local label = LABELS[code]
    if label then return L[label[1]], label[2] end
end

-- Spells waiting at the trainer: not known yet, previous rank known (or waiting too), talent known
-- for talent ranks. ready = level reached. Upcoming ones up to `ahead` levels above the current.
function T.Waiting(level, ahead)
    local d = Data()
    if not d then return {} end
    local list, waiting = {}, {}
    MarkSuperseded()
    for _, spell in ipairs(d.spells) do
        if spell.f ~= "pettrainer" and spell.lv <= level + (ahead or 0) and not Known(spell.id) then
            local ok = true
            if spell.req and not AnyKnown(spell.req) then
                ok = false
                for _, id in ipairs(spell.req) do
                    if waiting[id] then ok = true break end
                end
            end
            if ok and spell.t and not AnyKnown(spell.t) then ok = false end
            if ok then
                waiting[spell.id] = true
                local name = C_Spell.GetSpellName(spell.id)
                if name then
                    list[#list + 1] = {
                        id = spell.id, name = name, icon = C_Spell.GetSpellTexture(spell.id),
                        rank = spell.rk and ((RANK or "Rank") .. " " .. spell.rk) or nil,
                        level = spell.lv, cost = spell.c or 0, quest = spell.f == "quest",
                        ready = spell.lv <= level, advice = T.AdviceOn() and (AdviceOf(spell)) or nil,
                    }
                end
            end
        end
    end
    return list
end

local function Done(chain)
    for _, id in ipairs(chain.fin or chain.qs) do
        if C_QuestLog.IsQuestFlaggedCompleted(id) then return true end
    end
    return false
end

local function InLog(chain)
    for _, id in ipairs(chain.qs) do
        if C_QuestLog.GetLogIndexForQuestID(id) then return true end
    end
    return false
end

local function Where(st)
    if not st then return end
    local npc = GERMAN and st.de or st.en
    local zone = st.m and C_Map.GetMapInfo(st.m)
    zone = zone and zone.name or st.z
    if npc and zone then return npc .. ", " .. zone end
    return npc or zone
end

-- Map pin with the on-screen arrow on the quest giver, and the map opened there
function T.SetPin(entry)
    local st = entry and entry.start
    if not (st and st.m and C_Map.CanSetUserWaypointOnMap(st.m)) then return end
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(st.m, st.x / 100, st.y / 100))
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    ns.Print(L["Map pin set: %s"], entry.where or entry.name)
    if ns.OpenWorldMap and not InCombatLockdown() then ns.OpenWorldMap(st.m) end
end

-- the starting zone of each race: which of several alternative starts to show first
local HOME_ZONES = {
    [1] = "Elwynn Forest", [3] = "Dun Morogh", [7] = "Dun Morogh", [4] = "Teldrassil", [2] = "Durotar",
    [8] = "Durotar", [5] = "Tirisfal Glades", [6] = "Mulgore", [95] = "Zephras Isle", [96] = "Zephras Isle",
}

local function AllDone(list)
    for _, id in ipairs(list) do
        if not C_QuestLog.IsQuestFlaggedCompleted(id) then return false end
    end
    return true
end

local function AnyDone(list)
    for _, id in ipairs(list) do
        if C_QuestLog.IsQuestFlaggedCompleted(id) then return true end
    end
    return false
end

-- One entry per chain: state "done", "active" (in the quest log), "open" (level reached) or "later".
-- Alternative starts (Questie's exclusiveTo: only one of them can be done) form one entry: the one
-- done or started, else the one from the race's starting zone; the others go to entry.alternatives.
-- Chains behind a pre-quest that can't be done anymore (its alternative was taken) drop out.
local STATE_ORDER = { done = 4, active = 3, open = 2, later = 1 }
function T.ClassQuests(level)
    local d = Data()
    if not d then return {} end
    local _, _, race = UnitRace("player")
    local home = HOME_ZONES[race]
    local entries, byFirst = {}, {}
    for _, chain in ipairs(d.quests) do
        local state = Done(chain) and "done" or InLog(chain) and "active" or chain.lv <= level and "open" or "later"
        local reward = chain.sp and chain.sp[1]
        local entry = {
            id = chain.id, level = chain.lv, ability = chain.cat == "ability", state = state, chain = chain,
            name = GERMAN and chain.nde or chain.n, reward = reward,
            rewardName = reward and C_Spell.GetSpellName(reward), icon = reward and C_Spell.GetSpellTexture(reward),
            start = chain.st, where = Where(chain.st),
        }
        entries[#entries + 1] = entry
        byFirst[chain.id] = entry
    end
    -- groups of alternative starts
    local group = {}
    for _, entry in ipairs(entries) do
        if not group[entry] then
            local members, queue = {}, { entry }
            group[entry] = members
            while #queue > 0 do
                local e = table.remove(queue)
                members[#members + 1] = e
                for _, id in ipairs(e.chain.ex or {}) do
                    local other = byFirst[id]
                    if other and not group[other] then
                        group[other] = members
                        queue[#queue + 1] = other
                    end
                end
            end
        end
    end
    -- quests that can't be done anymore: the other alternatives of a taken one
    local closed = {}
    for _, entry in ipairs(entries) do
        local members = group[entry]
        if #members > 1 and not members.picked then
            local pick
            for _, e in ipairs(members) do
                if not pick or STATE_ORDER[e.state] > STATE_ORDER[pick.state]
                    or (e.state == pick.state and home and e.chain.st and e.chain.st.z == home and not (pick.chain.st and pick.chain.st.z == home)) then
                    pick = e
                end
            end
            members.picked = pick
            pick.alternatives = {}
            for _, e in ipairs(members) do
                if e ~= pick then
                    pick.alternatives[#pick.alternatives + 1] = e
                    e.hidden = true
                    if pick.state == "done" or pick.state == "active" then
                        for _, id in ipairs(e.chain.qs) do closed[id] = true end
                    end
                end
            end
        end
    end
    local function AllClosed(list)
        for _, id in ipairs(list) do
            if not closed[id] then return false end
        end
        return true
    end
    -- pre-quests: one of `pre`, all of `preg`
    for _, entry in ipairs(entries) do
        local chain = entry.chain
        if not entry.hidden and entry.state ~= "done" and entry.state ~= "active" then
            if chain.pre and not AnyDone(chain.pre) then
                if AllClosed(chain.pre) then entry.hidden = true else entry.state = "later" end
            end
            if chain.preg and not AllDone(chain.preg) then
                local blocked = false
                for _, id in ipairs(chain.preg) do if closed[id] then blocked = true end end
                if blocked then entry.hidden = true else entry.state = "later" end
            end
        end
    end
    -- variants without exclusiveTo (several starts of one ability, same quest for both factions) count once
    local list, seen = {}, {}
    for _, entry in ipairs(entries) do
        if not entry.hidden then
            local key = entry.ability and (entry.reward or entry.name) or (entry.name .. "|" .. entry.level)
            if key and seen[key] then
                if STATE_ORDER[entry.state] > STATE_ORDER[seen[key].state] then
                    seen[key].hidden = true
                    seen[key] = entry
                    list[#list + 1] = entry
                end
            else
                if key then seen[key] = entry end
                list[#list + 1] = entry
            end
        end
    end
    local out = {}
    for _, entry in ipairs(list) do if not entry.hidden then out[#out + 1] = entry end end
    table.sort(out, function(a, b)
        if a.ability ~= b.ability then return a.ability end
        if a.level ~= b.level then return a.level < b.level end
        return (a.rewardName or a.name) < (b.rewardName or b.name)
    end)
    return out
end

-- Class quests to mention on level-up: ability chains open by now (not done, not in the quest log),
-- other class quests only when they start exactly at this level
function T.OpenQuests(level)
    local list = {}
    for _, entry in ipairs(T.ClassQuests(level)) do
        if entry.state == "open" and (entry.ability or entry.level == level) then list[#list + 1] = entry end
    end
    table.sort(list, function(a, b) return a.level > b.level end)
    return list
end

-- Advice lines below the tooltip of a spellbook card / trainer row (the owner carries muiAdviceID),
-- under the gem divider. As a tooltip postcall: the game rebuilds spell tooltips once their data has
-- loaded, lines added after SetSpellByID would be lost.
-- Air in the advice lines: a transparent inline texture (same file as the tooltip skin's spacers);
-- ROW makes a line 20 px high, GAP(n) is n px of horizontal space
local ROW = "|T1319037:20:1|t"
local function GAP(px) return ("|T1319037:1:%d|t"):format(px) end

local function AddAdviceLines(tooltip)
    if tooltip ~= GameTooltip then return end
    local owner = tooltip:GetOwner()
    local spellID = owner and owner.muiAdviceID
    if not spellID then return end
    local code, reason = T.Advice(spellID)
    if not code then return end
    tooltip = ns.TooltipSection(tooltip)
    local by = T.AdviceBySpec(spellID)
    if by and (#by.r > 0 or #by.o > 0) then
        -- "Recommended for: [icon] Fire, [icon] Arcane" - own spec bright, the others greyed
        local own = ns.TalentSpec()
        for _, key in ipairs({ "r", "o" }) do
            if #by[key] > 0 then
                local names = {}
                for _, spec in ipairs(by[key]) do
                    local mine = spec.key == own
                    local tint = mine and "255:255:255" or "130:130:130"
                    -- 14 px icon next to 12 px text: 1 px up sits in the middle of the line
                    local icon = ("|T%s:14:14:0:1:64:64:5:59:5:59:%s|t"):format(tostring(spec.icon), tint)
                    names[#names + 1] = icon .. GAP(5) .. (mine and "|cffffffff" or "|cff9a968c") .. spec.name .. "|r"
                end
                local _, color = T.AdviceLabel(key)
                tooltip:AddLine(ROW .. L[key == "r" and "Recommended for:" or "Optional for:"] .. GAP(8)
                    .. table.concat(names, GAP(14)), color[1], color[2], color[3])
            end
        end
    else
        local label, color = T.AdviceLabel(code)
        tooltip:AddLine(label, color[1], color[2], color[3])
    end
    if reason and reason ~= "" then tooltip:AddLine(ROW .. reason, 0.64, 0.6, 0.53, true) end
end

ns:On("PLAYER_LOGIN", "TrainerInfo.lua:410", function()
    if ns.IS_FOREVER and ns.AddTooltipLines then ns.AddTooltipLines(TooltipDataProcessor.AllTypes, AddAdviceLines) end
end)

-- Trainer toast (setting "Class trainer reminder"): "Recommended spells to learn: 3" after a level-up
-- and once per level at login while some are open. Stays until hovered; hovering lists them with
-- cost and the total. Goes away by itself once all are learned. Only what is recommended for the
-- player's own spec and level, trainer spells only (no class quest spells).
local TOAST_KEY = "trainer:recommended"
local TRAINER_ICON = 136243

local function OpenRecommended()
    local list = {}
    for _, spell in ipairs(T.Waiting(UnitLevel("player"), 0)) do
        if spell.ready and not spell.quest and spell.advice == "r" then list[#list + 1] = spell end
    end
    return list
end

local function OwnSpec()
    local own = ns.TalentSpec()
    for _, spec in ipairs(ns.SpecList() or {}) do
        if spec.key == own then return spec end
    end
end

local function TrainerTooltip(tooltip, list)
    list = list or OpenRecommended()
    tooltip:AddLine(L["Class trainer"], 1, 1, 1)
    local spec = OwnSpec()
    if spec then
        local _, color = T.AdviceLabel("r")
        tooltip:AddLine(ROW .. L["Recommended for:"] .. GAP(8) .. ("|T%s:14:14:0:1:64:64:5:59:5:59|t"):format(tostring(spec.icon))
            .. GAP(5) .. "|cffffffff" .. spec.name .. "|r", color[1], color[2], color[3])
    end
    -- plain lines: ns.TooltipSection only flushes on Blizzard's data tooltips, not on a free one like this
    tooltip:AddLine(" ")
    local total = 0
    for _, spell in ipairs(list) do
        local left = ROW .. ("|T%s:16:16:0:0:64:64:5:59:5:59|t"):format(tostring(spell.icon)) .. GAP(6) .. spell.name
            .. (spell.rank and ("  |cff9a968c" .. spell.rank .. "|r") or "")
        tooltip:AddDoubleLine(left, spell.cost > 0 and GetMoneyString(spell.cost, true) or "", 1, 1, 1, 1, 1, 1)
        total = total + spell.cost
    end
    if #list > 1 and total > 0 then
        local short = total > GetMoney()
        tooltip:AddDoubleLine(ROW .. L["Total"], GetMoneyString(total, true), 0.64, 0.6, 0.53,
            1, short and 0.3 or 1, short and 0.3 or 1)
    end
end

-- Preview (/mui t, Toasts/Toasts.lua): three recommended ranks of the player's class as an example
function T.DemoTooltip(tooltip)
    local list = {}
    for _, spell in ipairs(Data() and Data().spells or {}) do
        local name = spell.f ~= "quest" and spell.a == "r" and spell.c and C_Spell.GetSpellName(spell.id)
        if name then
            list[#list + 1] = { name = name, icon = C_Spell.GetSpellTexture(spell.id), cost = spell.c,
                rank = spell.rk and ((RANK or "Rank") .. " " .. spell.rk) or nil }
            if #list == 3 then break end
        end
    end
    TrainerTooltip(tooltip, list)
end

local function ReminderOn()
    return ns.IS_FOREVER and ns.AddToast and ns.db.trainerReminder ~= false and T.AdviceOn()
end

-- show = put up a new toast; otherwise only update or remove the one that is up
local function Remind(show)
    if not (ns.AddToast and ReminderOn()) then return end
    local list = OpenRecommended()
    if #list == 0 then
        if ns.RemoveToast then ns.RemoveToast(TOAST_KEY) end
        return
    end
    if not show and not (ns.ToastShown and ns.ToastShown(TOAST_KEY)) then return end
    ns.AddToast({
        key = TOAST_KEY, title = L["Class trainer"], text = L["Recommended spells to learn: %d"]:format(#list),
        icon = TRAINER_ICON, color = { 1, 0.82, 0 }, hold = 5, closable = true, tooltip = function(tt) TrainerTooltip(tt) end,
        merge = function(old, new) old.text = new.text end,
    })
    if ns.char then ns.char.trainerToastLevel = UnitLevel("player") end
end

ns:On("PLAYER_LOGIN", "TrainerInfo.lua:495", function()
    if not ns.IS_FOREVER then return end
    -- spellbook and talents are only complete a moment after login; once per level
    ns.After("Timer TrainerInfo.lua:498", 6, function()
        if ns.char and ns.char.trainerToastLevel == UnitLevel("player") then return end
        Remind(true)
    end)
    ns:On("PLAYER_LEVEL_UP", "TrainerInfo.lua:502", function()
        ns.After("Timer TrainerInfo.lua:503", 2, function() Remind(true) end) -- spellbook updates a moment later
    end)
    -- learned at the trainer: count down, gone when all are learned
    local pending
    local function Learned()
        if pending then return end
        pending = true
        ns.After("Timer TrainerInfo.lua:510", 0.5, function() pending = false; Remind(false) end)
    end
    ns:On("LEARNED_SPELL_IN_SKILL_LINE", "TrainerInfo.lua:512", Learned)
    ns:On("SPELLS_CHANGED", "TrainerInfo.lua:513", Learned)
end)
