-- Forever item tooltip block, below mUI's divider (ns.AddUpgradeLine in Upgrades.lua calls it):
--   [bar] [tree icon] Shadow · <weight source>      20.0    rank bar, talent tree and the item's score
--         ▲ +10.0 (+100%)                   vs Old Hat      gain against the item it replaces
--           80% of best                           #2 Head   rank among what the character can get now
-- The bar is 48 x 6 px, filled to the percent, and starts the tree line. The lines under it are
-- indented by the bar and its 4 px gap, so they sit under the tree icon. The tree name takes the class
-- colour and is the short one (ns.ForeverTreeName). Percents are whole numbers. The gain and
-- "80% of best" take their colour (green or red, the quality colour for the rank) only for a better
-- item, and grey for a worse or an equipped one; "vs Old Hat" and "#2 Head" are always grey. An item
-- without a rank (a higher level, a raid item) keeps an empty grey bar, so the block stays aligned;
-- with the rank option off there is no bar and no indent. An equipped item says "Equipped" instead of
-- the gain. An item for a higher level gets a blue gain, no box and "Usable at level N" in place of the
-- rank: the rank list holds only items usable now (BisRank.lua). A weapon the class still has to learn
-- keeps its grey comparison and gets no rank either. With the upgrade rating off only the "Fills empty
-- slot" line stays, as it has its own option.
-- A better item (gain above 0, a hand that gains, an empty slot) gets a light green box from the tree
-- line to the last line (ns.ForeverUpgradeBox), and a positive line gets a bouncing arrow there. The
-- arrow's height comes from the game clock, so a refresh never restarts the bounce. A tooltip without
-- a global name cannot anchor the box and shows a static arrow instead.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
if not ns.IS_FOREVER then return end

local L = ns.L
local floor, abs, cos, pi = math.floor, math.abs, math.cos, math.pi

local COLORS = ns.UPGRADE_COLORS
local HINT = { 0.56, 0.8, 0.71 }
local LEVEL = { 1, 0.5, 0 }
local LATER = { 0.35, 0.65, 1 } -- gain of an item for a higher level
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"
local TREE_ICON = ":14:14:0:0:64:64:5:59:5:59|t" -- crops the icon's border
local BAR_WIDTH, BAR_HEIGHT = 48, 6
local BAR_EMPTY = { 0.25, 0.25, 0.25 }
local GAP, SLOT = 4, 14
local BOX_GREEN = { 49 / 255, 234 / 255, 140 / 255 }

-- One decimal with the client's separator
local function Decimal(value)
    return (("%.1f"):format(value):gsub("%.", L["DECIMAL_SEPARATOR"]))
end

-- Same signs as the percent: "+10.0", "−2.5"
local function FormatGain(value)
    return (value >= 0 and "+" or "−") .. Decimal(abs(value))
end

-- Whole percent, no space before the sign (as FLBiS): "+67%", "−22%"; below 0.5 % "<1%"
local function WholePercent(value)
    local rounded = floor(abs(value) + 0.5)
    if rounded == 0 then return "<1%" end
    return (value >= 0 and "+" or "−") .. rounded .. "%"
end
-- Simple display: below 1 % one decimal ("+0.5%") instead of "<1%", above whole numbers
local function SimplePercent(value)
    if abs(value) >= 0.95 then return WholePercent(value) end
    return (value >= 0 and "+" or "−") .. Decimal(abs(value)) .. "%"
end

-- Flat triangle prefix: up for better, down for worse
local function Arrow(value, color)
    return ns.UI.IconMarkup(value > 0 and "Upgrade" or "Downgrade", 11, color, 2)
end

-- "▲ +2%", or with a label as a double line ("▲ Main Hand   +2%"). grey: learnable weapons
local function Line(tooltip, percent, label, grey)
    local color = grey or (percent > 0 and COLORS.green or COLORS.red)
    local icon = Arrow(percent, color)
    if label then
        tooltip:AddDoubleLine(icon .. " " .. label, WholePercent(percent), color[1], color[2], color[3], color[1], color[2], color[3])
    else
        tooltip:AddLine(icon .. " " .. WholePercent(percent), unpack(color))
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

-- Transparent spacer of the given width (the corner pixel of the Upgrade icon has alpha 0). Never
-- called with 0: a 0-width texture draws a square, as in BarMarkup.
local function Spacer(width)
    return "|T" .. ns.MEDIA .. "Icons\\Upgrade:1:" .. width .. ":0:0:128:128:0:1:0:1|t"
end

-- Bar (with the rank option on), tree icon and short name in the class colour, the weight source
-- unless it is the mUI default, and the item's score (empty while FLBiS still loads it). The icon slot
-- is a spacer while the talent data loads, so the status line below stays aligned.
local function AddSpecLine(tooltip, score, bar)
    local trees = ns.ForeverTalentTrees()
    local key = ns.ForeverActiveTree()
    local tree = trees and trees[key]
    local parts = {}
    local icon = Spacer(SLOT)
    if tree and tree.icon then icon = "|T" .. tree.icon .. TREE_ICON end
    local name = tree and ns.ForeverTreeName((select(2, UnitClass("player"))), key, tree.name)
    if name then parts[#parts + 1] = name end
    local tag = ns.WeightSourceTag()
    if tag then parts[#parts + 1] = "|cff99978f· " .. tag .. "|r" end
    local left = (bar and bar .. Spacer(GAP) or "") .. icon
    if #parts > 0 then left = left .. " " .. table.concat(parts, " ") end
    local accent = ns.UI.ACCENT
    local class = RAID_CLASS_COLORS and RAID_CLASS_COLORS[(select(2, UnitClass("player")))]
    local text = class and { class.r, class.g, class.b } or ns.UI.TEXT
    tooltip:AddDoubleLine(left, score and Decimal(score) or "", text[1], text[2], text[3],
        accent[1], accent[2], accent[3])
end

-- One status line under the tree icon. ctx: section, animated, indent, arrows. The right text takes
-- rightColor, or the line's colour.
-- An invisible 1 px wide, ROW_HEIGHT tall texture makes the row taller: more room between the block's
-- lines (tooltip line spacing itself is shared by every line, so it can't be set per line)
local ROW_HEIGHT = 18
local ROW = "|T" .. ns.MEDIA .. "Icons\\Upgrade:" .. ROW_HEIGHT .. ":1:0:0:128:128:0:1:0:1|t"
local function StatusLine(ctx, home, text, color, right, rightColor)
    local left = ROW .. (ctx.indent > 0 and Spacer(ctx.indent) or "") .. home .. " " .. text
    if right then
        local r = rightColor or color
        ctx.section:AddDoubleLine(left, right, color[1], color[2], color[3], r[1], r[2], r[3])
    else
        ctx.section:AddLine(left, unpack(color))
    end
end

-- A static arrow icon: ctx.up (green, or blue for a higher level) for a positive percent, red for a
-- negative one. No bouncing arrow (Benny: the animation goes), the box alone marks a better item.
local function ArrowLine(ctx, percent, text, right, rightColor)
    local color = percent > 0 and ctx.up or COLORS.red
    StatusLine(ctx, Arrow(percent, color) .. Spacer(3), text, color, right, rightColor)
end

-- Gain against the replaced item in score and percent. No line for the same score; a tiny percent
-- (only stamina or armor more) reads "Slightly better/worse".
local function AddGain(ctx, report)
    local pct = report.pct
    if pct == 0 then return end
    if abs(pct) < 0.05 then
        ArrowLine(ctx, pct, pct > 0 and L["Slightly better"] or L["Slightly worse"])
        return
    end
    -- no "vs <item name>": the gain is always against what is worn (Benny)
    local text = FormatGain(report.gain)
    -- noPct: vs a score of 0. Below 1 % one decimal ("+0.5 (+0.4%)"), never "<1%" (Benny)
    if not report.noPct then text = text .. " (" .. SimplePercent(pct) .. ")" end
    ArrowLine(ctx, pct, text)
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

-- Inline bar for the tree line: the share in the given colour, the rest grey (all grey at 0, where
-- color is not read). One texture per non-zero width, as a 0-width texture would draw a square.
local function BarMarkup(percent, color)
    local filled = math.max(0, math.min(BAR_WIDTH, floor(BAR_WIDTH * percent / 100 + 0.5)))
    if percent > 0 and filled == 0 then filled = 1 end -- a sliver: the item is in the pool
    if percent < 100 and filled == BAR_WIDTH then filled = BAR_WIDTH - 1 end -- only the best fills the bar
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
-- when it is there. nil while the score is missing. The percent and the colour follow the shown
-- number: "97 %" is legendary.
local function RankOf(report, group, score)
    local rank, ratio = ns.BisRank(group, report.itemID, ns.BisBaseScore(report.itemID, group) or score)
    if not rank then return end
    local percent = floor(ratio * 100 + 0.5)
    local quality = percent >= 97 and 5 or percent > 85 and 4 or percent > 50 and 3 or 0
    return percent, ITEM_QUALITY_COLORS[quality], rank
end

local boxes = setmetatable({}, { __mode = "k" }) -- per tooltip: fill, borders, arrows

local function Stretch(texture, tooltip, first, last, sides)
    texture:ClearAllPoints()
    if sides.left then texture:SetPoint("LEFT", tooltip, "LEFT", 6, 0) end
    if sides.right then texture:SetPoint("RIGHT", tooltip, "RIGHT", -6, 0) end
    if sides.top then texture:SetPoint("TOP", first, "TOP", 0, 3) end
    if sides.bottom then texture:SetPoint("BOTTOM", last, "BOTTOM", 0, -3) end
end

-- Bounce: 3 px up and down over 1.2 s, from the game clock. Every arrow of every tooltip moves
-- together, and a refresh that clears and redraws the tooltip lands on the same height.
local function Height(time)
    return 3 * (1 - cos(2 * pi * time / 1.2)) / 2
end

local active = {} -- arrow -> { line, x }: the arrows the clock moves
local clock = CreateFrame("Frame")
clock:Hide()
ns.SetOnUpdate(clock, "OnUpdate ForeverTooltip.lua:235", function(self)
    local y, moving = Height(GetTime()), false
    for arrow, place in pairs(active) do
        if arrow.texture:IsVisible() then
            moving = true
            arrow.texture:SetPoint("LEFT", place.line, "LEFT", place.x, y)
        end
    end
    if not moving then self:Hide() end
end)

local function DeactivateArrow(arrow)
    arrow.texture:Hide()
    active[arrow] = nil
end

-- Hides the box and its arrows; the next pass draws them again. Runs on a clear and on a refill
-- without a clear (a not-better item).
local function HideBox(state)
    state.fill:Hide()
    for _, border in ipairs(state.borders) do border:Hide() end
    for _, arrow in ipairs(state.arrows) do DeactivateArrow(arrow) end
end

local function NewArrow(tooltip)
    local green = COLORS.green
    local texture = tooltip:CreateTexture(nil, "ARTWORK", nil, -7)
    texture:SetTexture(ns.MEDIA .. "Icons\\Upgrade")
    texture:SetVertexColor(green[1], green[2], green[3])
    -- the clock moves it by fractions of a pixel: no snapping
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(false)
        texture:SetTexelSnappingBias(0)
    end
    return { texture = texture }
end

local function NewBox(tooltip)
    local green = BOX_GREEN
    local fill = tooltip:CreateTexture(nil, "ARTWORK", nil, -8)
    fill:SetColorTexture(green[1], green[2], green[3], 0.06)
    local borders = {}
    for i = 1, 4 do
        borders[i] = tooltip:CreateTexture(nil, "ARTWORK", nil, -7)
        borders[i]:SetColorTexture(green[1], green[2], green[3], 0.45)
    end
    -- measures the lines' inline textures, which draw smaller than anchor units (font scale)
    local ruler = tooltip:CreateFontString(nil, "ARTWORK", "GameTooltipText")
    ruler:Hide()
    local state = { fill = fill, borders = borders, arrows = {}, ruler = ruler }
    ns.HookScript(tooltip, "OnTooltipCleared", "OnTooltipCleared ForeverTooltip.lua:285", function() HideBox(state) end)
    return state
end

-- Anchor units per inline-texture unit on the tooltip's lines; 1 when the ruler measures nothing
local function MarkupScale(state)
    state.ruler:SetText(Spacer(100))
    local width = state.ruler:GetStringWidth()
    return width > 0 and width / 100 or 1
end

-- Light green box from box.first to box.last (tooltip line numbers) and an animated arrow on every
-- line of box.arrows, box.indent + 1 inline-texture units from the left of the line's text (under the
-- tree icon), at the clock's height. The arrow takes the same scale as the line's textures. Drawn under
-- the text, on the lines' own frames, so it follows the tooltip's size. Only called when the box shows.
function ns.ForeverUpgradeBox(tooltip, box)
    local name = tooltip:GetName()
    local first, last = _G[name .. "TextLeft" .. box.first], _G[name .. "TextLeft" .. box.last]
    if not (first and last) then return end
    local state = boxes[tooltip]
    if not state then
        state = NewBox(tooltip)
        boxes[tooltip] = state
    end
    local px = ns.PixelSize()
    Stretch(state.fill, tooltip, first, last, { left = true, right = true, top = true, bottom = true })
    state.fill:Show()
    local top, bottom, left, right = unpack(state.borders)
    Stretch(top, tooltip, first, last, { left = true, right = true, top = true })
    top:SetHeight(px)
    Stretch(bottom, tooltip, first, last, { left = true, right = true, bottom = true })
    bottom:SetHeight(px)
    Stretch(left, tooltip, first, last, { left = true, top = true, bottom = true })
    left:SetWidth(px)
    Stretch(right, tooltip, first, last, { right = true, top = true, bottom = true })
    right:SetWidth(px)
    for _, border in ipairs(state.borders) do border:Show() end
    local scale = #box.arrows > 0 and MarkupScale(state) or 1
    for i, index in ipairs(box.arrows) do
        local line = _G[name .. "TextLeft" .. index]
        local arrow = state.arrows[i]
        if not arrow then
            arrow = NewArrow(tooltip)
            state.arrows[i] = arrow
        end
        if line then
            arrow.texture:ClearAllPoints()
            arrow.texture:SetSize(12 * scale, 12 * scale)
            local x = (box.indent + 1) * scale
            arrow.texture:SetPoint("LEFT", line, "LEFT", x, Height(GetTime()))
            arrow.texture:Show()
            active[arrow] = { line = line, x = x }
            clock:Show()
        else
            DeactivateArrow(arrow)
        end
    end
    for i = #box.arrows + 1, #state.arrows do DeactivateArrow(state.arrows[i]) end
end

-- Simple display: only the arrow with the percent, like the rating before the BiS rank. No score line,
-- no rank, no box; an item for a higher level still says so.
local function AddSimpleLines(tooltip, report, emptySlot)
    if boxes[tooltip] then HideBox(boxes[tooltip]) end -- no box in the simple display
    local gain = report.gain and report.pct ~= 0
    if report.equipped or not (emptySlot or report.mainPct or gain or report.reqLevel) then return end
    local ctx = { section = ns.TooltipSection(tooltip), animated = false, arrows = {}, indent = 0,
        up = report.reqLevel and LATER or COLORS.green }
    if emptySlot then
        StatusLine(ctx, Spacer(SLOT), L["Fills empty slot: %s"]:format(emptySlot), HINT)
    elseif report.mainPct then
        ArrowLine(ctx, report.mainPct, INVTYPE_WEAPONMAINHAND or "Main Hand", SimplePercent(report.mainPct))
        ArrowLine(ctx, report.offPct, INVTYPE_WEAPONOFFHAND or "Off Hand", SimplePercent(report.offPct))
    elseif gain then
        local pct = report.pct
        ArrowLine(ctx, pct, abs(pct) < 0.05 and (pct > 0 and L["Slightly better"] or L["Slightly worse"]) or SimplePercent(pct))
    end
    if report.reqLevel then StatusLine(ctx, Spacer(SLOT), L["Usable at level %d"]:format(report.reqLevel), LEVEL) end
end

function ns.AddForeverUpgradeLines(tooltip, link)
    if ns.UpgradeMode() == "off" then return EmptySlotOnly(tooltip, link) end
    if AddLearnable(tooltip, link) then return end
    local report = ns.ForeverItemReport(link)
    if not report then return EmptySlotOnly(tooltip, link) end
    if ns.UpgradeSimple() then return AddSimpleLines(tooltip, report, ns.FillsEmptySlot(link)) end
    local animated = (tooltip.GetName and tooltip:GetName()) and true or false
    local emptySlot = ns.FillsEmptySlot(link)
    local group, score = Placement(report)
    -- the rank comes first: its bar starts the tree line
    local rankOn = not (ns.db and ns.db.bisRank == false)
    local rankBar = rankOn and ns.db and ns.db.bisRank == "bar" -- else the text line ("43% of best")
    local showRank = rankOn and not report.reqLevel
    local raidOnly = showRank and ns.BisRaidOnly(report.itemID)
    local percent, color, rank
    if showRank and not raidOnly then percent, color, rank = RankOf(report, group, score) end
    local better = false
    if report.equipped then
        better = false -- equipped wins over an empty slot
    elseif report.reqLevel then
        better = false -- not usable yet: a blue gain, no box
    elseif emptySlot then
        better = true
    elseif report.mainPct then
        better = report.mainPct > 0 or report.offPct > 0
    elseif report.gain then
        better = report.pct > 0
    end
    if rank and not better then color = { r = COLORS.grey[1], g = COLORS.grey[2], b = COLORS.grey[3] } end
    -- bar style: without a rank the bar stays, empty, so the lines keep their place under the tree icon
    local bar = rankBar and (rank and BarMarkup(percent, color) or BarMarkup(0))
    local section = ns.TooltipSection(tooltip)
    local ctx = { section = section, animated = animated and better, arrows = {},
        indent = bar and BAR_WIDTH + GAP or 0, up = report.reqLevel and LATER or COLORS.green }
    local box = { arrows = ctx.arrows, indent = ctx.indent }
    AddSpecLine(section, score, bar)
    section:Mark(function(_, index) box.first = index end)
    if report.equipped then
        StatusLine(ctx, READY .. Spacer(2), L["Equipped"], COLORS.green)
    elseif emptySlot then
        StatusLine(ctx, Spacer(SLOT), L["Fills empty slot: %s"]:format(emptySlot), HINT)
    elseif report.mainPct then
        ArrowLine(ctx, report.mainPct, INVTYPE_WEAPONMAINHAND or "Main Hand", WholePercent(report.mainPct))
        ArrowLine(ctx, report.offPct, INVTYPE_WEAPONOFFHAND or "Off Hand", WholePercent(report.offPct))
    elseif report.gain then
        AddGain(ctx, report)
    end
    if report.reqLevel then
        StatusLine(ctx, Spacer(SLOT), L["Usable at level %d"]:format(report.reqLevel), LEVEL)
    elseif raidOnly then
        StatusLine(ctx, Spacer(SLOT), L["Raid items are not counted in the BiS list"], ns.UI.MUTED)
    elseif rank and not rankBar then
        StatusLine(ctx, Spacer(SLOT), L["%s of best"]:format(percent .. "%"), { color.r, color.g, color.b },
            "#" .. rank .. " " .. ns.BIS_GROUP_LABEL[group], COLORS.grey)
    end
    section:Mark(function(_, index)
        box.last = index
        if better and animated then
            ns.ForeverUpgradeBox(tooltip, box)
        elseif boxes[tooltip] then
            HideBox(boxes[tooltip]) -- a refill without a clear can leave the last pass's box
        end
    end)
    -- room below the box: it reaches 3 px under its last line and touched the next one
    if better and animated then
        section:AddLine("|T" .. ns.MEDIA .. "Icons\\Upgrade:7:1:0:0:128:128:0:1:0:1|t")
    end
end
