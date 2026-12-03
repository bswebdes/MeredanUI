-- Forever item tooltip block, below mUI's divider (ns.AddUpgradeLine in Upgrades.lua calls it):
--   [tree icon] Shadow · <weight source>      20.0    talent tree and the item's score
--   ▲ +10.0 (+100.0 %)                vs Old Hat      gain against the item it replaces
--   [bar]  80 % of best                  #2 Head      rank among what the character can get now
-- The bar is 60 x 6 px, filled to the percent in the quality colour; "#2 Head" has that colour too.
-- An equipped item says "Equipped" instead of the gain. An item for a higher level adds "Usable at
-- level N" and gets no rank: the rank list holds only items usable now (BisRank.lua). A weapon the
-- class still has to learn keeps its grey comparison and gets no rank either. With the upgrade
-- rating off only the "Fills empty slot" line stays, as it has its own option.
local _, ns = ...
if not ns.IS_FOREVER then return end

local L = ns.L
local floor, abs = math.floor, math.abs

local COLORS = ns.UPGRADE_COLORS
local FormatPercent = ns.FormatUpgradePercent
local HINT = { 0.56, 0.8, 0.71 }
local LEVEL = { 1, 0.5, 0 }
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t "
local TREE_ICON = ":14:14:0:0:64:64:5:59:5:59|t" -- crops the icon's border
local BAR_WIDTH, BAR_HEIGHT = 60, 6
local BAR_EMPTY = { 0.25, 0.25, 0.25 }

-- One decimal with the client's separator
local function Decimal(value)
    return (("%.1f"):format(value):gsub("%.", L["DECIMAL_SEPARATOR"]))
end

-- Same signs as the percent: "+10.0", "−2.5"
local function FormatGain(value)
    return (value >= 0 and "+" or "−") .. Decimal(abs(value))
end

-- Flat triangle prefix: up for better, down for worse
local function Arrow(value, color)
    return ns.UI.IconMarkup(value > 0 and "Upgrade" or "Downgrade", 11, color, 2)
end

-- "▲ +2.4 %", or with a label as a double line ("▲ Main Hand   +2.4 %"). grey: learnable weapons
local function Line(tooltip, percent, label, grey)
    local color = grey or (percent > 0 and COLORS.green or COLORS.red)
    local icon = Arrow(percent, color)
    if label then
        tooltip:AddDoubleLine(icon .. " " .. label, FormatPercent(percent), color[1], color[2], color[3], color[1], color[2], color[3])
    else
        tooltip:AddLine(icon .. " " .. FormatPercent(percent), unpack(color))
    end
end

local function EmptySlotLine(tooltip, slot)
    tooltip:AddLine(L["Fills empty slot: %s"]:format(slot), unpack(HINT))
end

-- Only the "Fills empty slot" line, when the item fills one: with the rating off (the line has its
-- own option, emptySlots), or when the item has no report
local function EmptySlotOnly(tooltip, link)
    local slot = ns.FillsEmptySlot(link)
    if not slot then return end
    tooltip = ns.TooltipSection(tooltip)
    EmptySlotLine(tooltip, slot)
end

-- Weapon the class can learn at a weapon master: grey comparison, no bag arrow. true when shown.
local function AddLearnable(tooltip, link)
    local skill, first, second = ns.ForeverLearnable(link)
    if not skill then return false end
    tooltip = ns.TooltipSection(tooltip)
    tooltip:AddLine(L["Learnable at a weapon master: %s"]:format(skill), unpack(HINT))
    -- the nearest weapon master who teaches it (#51, Map/WeaponMasters.lua)
    local subclass = select(7, C_Item.GetItemInfoInstant(link))
    local master, city
    if ns.WeaponMasterFor then master, city = ns.WeaponMasterFor(subclass) end
    if master then
        tooltip:AddLine(ns.UI.IconMarkup("Combat", 12, { 0.85, 0.7, 0.36 }, 1) .. " " .. master
            .. "|cff99978f · " .. city .. "|r", 0.91, 0.9, 0.87)
    end
    if second then
        Line(tooltip, first, INVTYPE_WEAPONMAINHAND or "Main Hand", COLORS.grey)
        Line(tooltip, second, INVTYPE_WEAPONOFFHAND or "Off Hand", COLORS.grey)
    else
        Line(tooltip, first, nil, COLORS.grey)
    end
    return true
end

-- Icon and name of the talent tree the weights follow, the weight source unless it is the mUI
-- default, and the item's score (empty while FLBiS still loads it). Before the talent data loads the
-- tree part stays empty.
local function AddSpecLine(tooltip, score)
    local trees = ns.ForeverTalentTrees()
    local tree = trees and trees[(ns.ForeverActiveTree())]
    local parts = {}
    if tree and tree.icon then parts[#parts + 1] = "|T" .. tree.icon .. TREE_ICON end
    if tree and tree.name then parts[#parts + 1] = tree.name end
    local tag = ns.WeightSourceTag()
    if tag then parts[#parts + 1] = "|cff99978f· " .. tag .. "|r" end
    local text, accent = ns.UI.TEXT, ns.UI.ACCENT
    tooltip:AddDoubleLine(table.concat(parts, " "), score and Decimal(score) or "", text[1], text[2], text[3],
        accent[1], accent[2], accent[3])
end

-- Gain against the replaced item in score and percent. No line for the same score; a tiny percent
-- (only stamina or armor more) reads "Slightly better/worse".
local function AddGain(tooltip, report)
    local pct = report.pct
    if pct == 0 then return end
    local color = pct > 0 and COLORS.green or COLORS.red
    local icon = Arrow(pct, color)
    if abs(pct) < 0.05 then
        tooltip:AddLine(icon .. " " .. (pct > 0 and L["Slightly better"] or L["Slightly worse"]), unpack(color))
        return
    end
    local name = report.replacedLink and C_Item.GetItemInfo(report.replacedLink) -- nil: empty slot
    tooltip:AddDoubleLine(icon .. " " .. FormatGain(report.gain) .. " (" .. FormatPercent(pct) .. ")",
        name and L["vs %s"]:format(name) or "", color[1], color[2], color[3], color[1], color[2], color[3])
end

-- Slot group the item ranks in and its score there, for the spec line and the rank alike. A
-- one-hander ranks in the off hand when it is equipped there, fills the empty off hand or gains more
-- there, with its off-hand score (nil while FLBiS still loads it).
local function Placement(report)
    local hand = report.hand or (report.offPct and report.offPct > report.mainPct and "off") or nil
    local score = report.score
    if hand == "off" then score = report.offScore end
    return ns.BisGroupOf(report.equipLoc, hand), score
end

-- Inline bar for the rank line: the share in the quality colour, the rest grey. One texture per
-- non-zero width, as a 0-width texture would draw a square.
local function BarMarkup(percent, color)
    local filled = math.max(0, math.min(BAR_WIDTH, floor(BAR_WIDTH * percent / 100 + 0.5)))
    local function Segment(width, c)
        return ("|TInterface\\Buttons\\WHITE8X8:%d:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(BAR_HEIGHT, width,
            floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
    end
    local out = ""
    if filled > 0 then out = Segment(filled, { color.r, color.g, color.b }) end
    if filled < BAR_WIDTH then out = out .. Segment(BAR_WIDTH - filled, BAR_EMPTY) end
    return out
end

-- Rank in the slot group. The pool's scores come from the item base, so the item takes its base score
-- when it is there. No rank while the score is missing.
local function AddRank(tooltip, report, group, score)
    local muted = ns.UI.MUTED
    if ns.BisRaidOnly(report.itemID) then
        tooltip:AddLine(L["Raid items are not counted in the BiS list"], unpack(muted))
        return
    end
    local rank, ratio = ns.BisRank(group, report.itemID, ns.BisBaseScore(report.itemID, group) or score)
    if not rank then return end
    local percent = floor(ratio * 100 + 0.5) -- the colour follows the shown number: "97 %" is legendary
    local quality = percent >= 97 and 5 or percent > 85 and 4 or percent > 50 and 3 or 0
    local color = ITEM_QUALITY_COLORS[quality]
    tooltip:AddDoubleLine(BarMarkup(percent, color) .. "  " .. L["%s of best"]:format(percent .. " %"),
        "#" .. rank .. " " .. ns.BIS_GROUP_LABEL[group], color.r, color.g, color.b, color.r, color.g, color.b)
end

function ns.AddForeverUpgradeLines(tooltip, link)
    if ns.UpgradeMode() == "off" then return EmptySlotOnly(tooltip, link) end
    if AddLearnable(tooltip, link) then return end
    local report = ns.ForeverItemReport(link)
    if not report then return EmptySlotOnly(tooltip, link) end
    local emptySlot = ns.FillsEmptySlot(link)
    local group, score = Placement(report)
    tooltip = ns.TooltipSection(tooltip)
    AddSpecLine(tooltip, score)
    if report.equipped then
        tooltip:AddLine(READY .. L["Equipped"], unpack(COLORS.green))
    elseif emptySlot then
        EmptySlotLine(tooltip, emptySlot)
    elseif report.mainPct then
        Line(tooltip, report.mainPct, INVTYPE_WEAPONMAINHAND or "Main Hand")
        Line(tooltip, report.offPct, INVTYPE_WEAPONOFFHAND or "Off Hand")
    elseif report.gain then
        AddGain(tooltip, report)
    end
    if report.reqLevel then
        tooltip:AddLine(L["Usable at level %d"]:format(report.reqLevel), unpack(LEVEL))
    elseif not (ns.db and ns.db.bisRank == false) then
        AddRank(tooltip, report, group, score)
    end
end
