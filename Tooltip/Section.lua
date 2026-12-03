-- mUI's own lines on item tooltips (upgrade rating, auction price, wishlist, characters) and the
-- trainer advice: writers add them to the tooltip's section, a buffer, and one flush puts the gem
-- divider and every line into the tooltip in one piece. Lines of the game or other addons are never
-- moved or copied.
local _, ns = ...

-- Methods shared by every section. A section records its calls in order.
local Section = {}
Section.__index = Section

function Section:AddLine(text, r, g, b, wrap)
    self[#self + 1] = { false, text, r, g, b, wrap }
end

function Section:AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb)
    self[#self + 1] = { true, left, right, lr, lg, lb, rr, rg, rb }
end

-- The tooltip's section, created on first use. Adds nothing to the tooltip by itself.
function ns.TooltipSection(tooltip)
    local section = tooltip.muiSectionBuffer
    if not section then
        section = setmetatable({}, Section)
        tooltip.muiSectionBuffer = section
    end
    return section
end

-- Is every recorded left text already in the tooltip? Text that cannot be read counts as absent.
local function AllWritten(tooltip, section)
    local name = tooltip:GetName()
    if not name then return false end
    local present = {}
    for i = 1, tooltip:NumLines() do
        local line = _G[name .. "TextLeft" .. i]
        local text = line and line:GetText()
        if ns.Readable(text) then present[text] = true end
    end
    for i = 1, #section do
        if not present[section[i][2]] then return false end
    end
    return true
end

-- Write the recorded lines into the tooltip; the first block of a tooltip starts with the divider.
-- A tooltip refilled without clearing still holds the previous pass's block (and the IDs below it):
-- when the pass records nothing new, nothing is written again.
function ns.FlushTooltipSection(tooltip)
    local section = tooltip.muiSectionBuffer
    if not section or #section == 0 then return end
    if tooltip.muiSection then
        if AllWritten(tooltip, section) then
            wipe(section)
            return
        end
    else
        tooltip.muiSection = true
        tooltip:AddLine(" ")
        ns.PlaceTooltipDivider(tooltip, tooltip:NumLines())
    end
    for i = 1, #section do
        local c = section[i]
        if c[1] then
            tooltip:AddDoubleLine(c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9])
        else
            tooltip:AddLine(c[2], c[3], c[4], c[5], c[6])
        end
    end
    wipe(section)
end

-- Drop recorded lines that were never written. muiSection stays: the divider is in the tooltip until
-- it is cleared.
function ns.ResetTooltipSection(tooltip)
    local section = tooltip.muiSectionBuffer
    if section then wipe(section) end
end

-- A writer's error goes to the error handler (BugSack) and the pass goes on
local function Run(fn, tooltip, data)
    local ok, err = pcall(fn, tooltip, data)
    if not ok then geterrorhandler()(err) end
end

-- One pass over mUI's writers (from Tooltip.lua's post-call): the upgrade rating first, then the
-- writers of ns.AddTooltipLines in registration order, then the flush. One writer's error does not
-- stop the others.
function ns.WriteTooltipLines(tooltip, data)
    ns.ResetTooltipSection(tooltip)
    if ns.AddUpgradeLine then Run(ns.AddUpgradeLine, tooltip, data) end
    local kind = data.type
    local readable = ns.Readable(kind) -- secret: only the AllTypes writers run
    local allTypes = TooltipDataProcessor.AllTypes
    for _, writer in ipairs(ns.tooltipLineWriters) do
        if writer.kind == allTypes or (readable and writer.kind == kind) then
            Run(writer.fn, tooltip, data)
        end
    end
    ns.FlushTooltipSection(tooltip)
end
