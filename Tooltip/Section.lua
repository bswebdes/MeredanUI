-- mUI's own lines on item tooltips (upgrade rating, auction price, wishlist, characters) and the
-- trainer advice: writers add them to the tooltip's section, a buffer, and one flush puts the gem
-- divider and every line into the tooltip in one piece. A writer can leave marks between its lines:
-- the flush calls each one with the tooltip line it reached. Lines of the game or other addons are
-- never moved or copied.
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

-- fn(tooltip, index) runs at the flush when it reaches this point; index is the number of the last
-- line written before it. Skipped when the block is already in the tooltip.
function Section:Mark(fn)
    self[#self + 1] = { "mark", fn }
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

-- Is every recorded line already in the tooltip, left and right text? Text that cannot be read counts
-- as absent. The right text counts too: a score that changed (e.g. FLBiS finished loading) must be
-- written again even when its label stayed the same.
local function AllWritten(tooltip, section)
    local name = tooltip:GetName()
    if not name then return false end
    local present = {}
    for i = 1, tooltip:NumLines() do
        local left, right = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
        local l = left and left:GetText()
        local r = right and right:IsShown() and right:GetText() or ""
        if ns.Readable(l) and ns.Readable(r) then present[l .. "\031" .. r] = true end
    end
    for i = 1, #section do
        local c = section[i]
        if c[1] ~= "mark" then
            local right = c[1] == true and (c[3] or "") or ""
            if not present[c[2] .. "\031" .. right] then return false end
        end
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
        if ns.PlaceTooltipDivider then ns.PlaceTooltipDivider(tooltip, tooltip:NumLines()) end
    end
    for i = 1, #section do
        local c = section[i]
        if c[1] == "mark" then
            local ok, err = pcall(c[2], tooltip, tooltip:NumLines())
            if not ok then geterrorhandler()(err) end
        elseif c[1] then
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
-- stop the others. Bottom on an item tooltip: the flush waits for the last item post-call
-- (ns.InstallTooltipSectionFlush).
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
    if readable and kind == Enum.TooltipDataType.Item and ns.db.tooltipLinesPosition == "bottom" then return end
    ns.FlushTooltipSection(tooltip)
end

-- Bottom: an item tooltip's section goes in from an item post-call that stays the last one
-- registered, below the lines of other addons' item post-calls. When another addon registers an
-- item post-call later (Butler does, up to 1 s after PLAYER_ENTERING_WORLD), mUI registers a new
-- last one. Post-calls cannot be removed: the older ones stay and do nothing. Installed whatever the
-- setting, so a switch needs no /reload; in Top the section is already written when this runs.
function ns.InstallTooltipSectionFlush()
    local itemKind = Enum.TooltipDataType.Item
    local newest, registering = 0, false
    local function Register()
        newest = newest + 1
        local generation = newest
        registering = true -- the hook below must not react to mUI's own registration
        ns.AddTooltipPostCall(itemKind, function(tooltip)
            if generation == newest then ns.FlushTooltipSection(tooltip) end
        end)
        registering = false
    end
    Register()
    ns.Hook("Hook Section.lua:139", TooltipDataProcessor, "AddTooltipPostCall", function(kind)
        if registering or kind ~= itemKind then return end
        Register()
    end)
end

ns:On("PLAYER_LOGIN", "Section.lua:145", function() ns.InstallTooltipSectionFlush() end)
