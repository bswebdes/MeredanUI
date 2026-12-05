-- RestedXP Guides in mUI: the guide's current steps as a second tab of mUI's quest tracker (design
-- "8 · Tracker: Reiter Guide"), drawn by mUI from RestedXP's own data. RestedXP keeps running:
--   - its guide logic only runs while its window is shown, so the window stays shown but invisible
--     (alpha 0, tiny scale: nothing to see or click). Turned off in mUI: everything goes back.
--   - every access to RestedXP goes through this file, defensively (it has no public API): if an
--     update changes its internals, the tab disappears and RestedXP's own window is used again.
--   - actions (step back/forward, skip, guide menu, tick an element) call RestedXP's own functions.
-- Its map icons come onto mUI's map through Map/HBDPins.lua (any HereBeDragons user).
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
-- integration: only while RestedXP itself is loaded (OptionalDeps loads it first), else stay asleep
if not C_AddOns.IsAddOnLoaded("RXPGuides") then return end
if not ns.IS_FOREVER then return end -- mUI's own tracker exists in Forever only
ns.RegisterModule("RestedXP") -- module MeredanUI_RestedXP
local L = ns.L

local MAX_STEPS = 2 -- current step and the next one (dimmed)

local function G(name) return _G[name] end

local function RXP()
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    local ok, addon = pcall(function() return ace and ace:GetAddon("RXPGuides", true) end)
    return ok and addon or nil
end

local function Enabled() return ns.db.rxpTracker ~= false end -- Settings > Quests (default on)

-- RestedXP ready with a guide and the data we read?
local function Ready()
    local addon = RXP()
    return addon and addon.currentGuide and addon.RXPFrame and type(addon.RXPFrame.activeSteps) == "table"
        and type(addon.SetStep) == "function" and true or false
end

-- RestedXP's window: shown (its logic needs that) but invisible while the tab is on -------------
local hidden = false
local function HideWindow(on)
    local addon = RXP()
    local frame = addon and addon.RXPFrame
    if not frame then return end
    if on then
        frame:SetAlpha(0)
        frame:SetScale(0.001)
        hidden = true
    elseif hidden then
        hidden = false
        frame:SetAlpha(1)
        local settings = addon.settings
        if settings and type(settings.LoadScales) == "function" then pcall(settings.LoadScales, settings)
        else frame:SetScale(1) end
    end
end

-- Text of one element as RestedXP shows it (NPC ids replaced, its own translation)
local function ElementText(addon, element)
    local text = element.text
    if not text or text == " " then return nil end
    local ok, result = pcall(function()
        local Get = addon.locale and addon.locale.Get
        local translated = Get and Get(text) or text
        return addon.ReplaceNpcIds and addon.ReplaceNpcIds(translated) or translated
    end)
    return ok and result or text
end

-- Icon: quest accept/turn-in as mUI's quest signs (like the quest tracker), the rest RestedXP's own
local function ElementIcon(addon, element)
    if element.tag == "accept" then return "|cffffd100!|r" end
    if element.tag == "turnin" then return "|cffffd100?|r" end
    return element.icon or (addon.icons and element.tag and addon.icons[element.tag]) or ""
end

local function StepShown(step)
    return step and not step.hidewindow and not step.hidetip
end

-- The tab's content ---------------------------------------------------------------------------
local view = {}  -- pooled frames, parented to the tracker's content frame
local elementRows, stepHeads = {}, {}

local function BuildTop(parent)
    local UI = ns.UI
    local top = CreateFrame("Frame", nil, parent)
    top:SetHeight(28)
    top.name = UI.Text(top, 13, "LEFT")
    top.name:SetPoint("TOPLEFT", 0, -1)
    top.name:SetWordWrap(false)
    top.percent = UI.Text(top, 12, "RIGHT", UI.MUTED)
    top.menu = UI.IconButton(top, "MicroMenu", function(self)
        local addon = RXP()
        local frame = addon and addon.RXPFrame
        if frame and type(frame.DropDownMenu) == "function" then pcall(frame.DropDownMenu, self) end
    end, 22)
    top.menu:SetPoint("TOPRIGHT", 0, 0)
    top.menu:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Pick a guide"], 1, 1, 1)
        GameTooltip:Show()
    end)
    top.menu:HookScript("OnLeave", function() GameTooltip:Hide() end)
    top.percent:SetPoint("RIGHT", top.menu, "LEFT", -8, 0)
    top.name:SetPoint("RIGHT", top.percent, "LEFT", -8, 0)
    top.bar = CreateFrame("StatusBar", nil, top)
    top.bar:SetHeight(4)
    top.bar:SetPoint("TOPLEFT", top.name, "BOTTOMLEFT", 0, -5)
    top.bar:SetPoint("RIGHT", top.percent, "LEFT", -8, 0)
    top.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    top.bar:SetStatusBarColor(unpack(UI.ACCENT))
    top.bar:SetMinMaxValues(0, 1)
    local bg = top.bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.1)
    return top
end

local function StepHead(parent, i)
    if stepHeads[i] then return stepHeads[i] end
    local UI = ns.UI
    local head = CreateFrame("Frame", nil, parent)
    head:SetHeight(20)
    head.text = UI.Heading(head, 13, "LEFT")
    head.text:SetPoint("LEFT")
    head.line = head:CreateTexture(nil, "ARTWORK")
    head.line:SetHeight(1)
    head.line:SetPoint("LEFT", head.text, "RIGHT", 8, 0)
    head.line:SetPoint("RIGHT")
    stepHeads[i] = head
    return head
end

local function ElementRow(parent, i)
    if elementRows[i] then return elementRows[i] end
    local UI = ns.UI
    local row = CreateFrame("Frame", nil, parent)
    row.box = CreateFrame("Button", nil, row)
    row.box:SetSize(14, 14)
    row.box:SetPoint("TOPLEFT", 0, -1)
    UI.CheckBg(row.box)
    row.box.fill = UI.CheckFill(row.box)
    row.box:SetScript("OnClick", function(self)
        -- like RestedXP's own checkbox (ActiveStepElementPostClick): tick = skip this element
        local addon, element = RXP(), self:GetParent().element
        if not (addon and element) or element.optional then return end
        local skip = not element.skip
        if element.OnComplete and skip and not element.skip then pcall(element.OnComplete, element) end
        element.skip = skip
        addon.updateSteps = true
        if addon.UpdateMap then pcall(addon.UpdateMap) end
        if ns.RefreshTracker then ns.RefreshTracker() end
    end)
    row.icon = UI.Text(row, 13, "CENTER")
    row.icon:SetWidth(16)
    row.icon:SetPoint("TOPLEFT", row.box, "TOPRIGHT", 6, 1)
    row.text = UI.Text(row, 12, "LEFT")
    row.text:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
    row.text:SetWordWrap(true)
    elementRows[i] = row
    return row
end

local function BuildButtons(parent)
    local UI = ns.UI
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(26)
    local function Step(delta)
        local addon = RXP()
        local current = tonumber(G("RXPCData") and G("RXPCData").currentStep) or 1
        if addon and addon.SetStep then pcall(addon.SetStep, math.max(current + delta, 1)) end
        if ns.RefreshTracker then ns.RefreshTracker() end
    end
    local function Arrow(rotation, delta, tip)
        local b = UI.Button(bar, "", function() Step(delta) end, 30)
        b:SetHeight(26)
        local icon = UI.Icon(b, "ChevronDown", 12, UI.MUTED)
        icon:SetPoint("CENTER")
        icon:SetRotation(rotation)
        b:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end
    bar.back = Arrow(-math.pi / 2, -1, L["Previous step"])
    bar.back:SetPoint("LEFT")
    bar.forward = Arrow(math.pi / 2, 1, L["Next step"])
    bar.forward:SetPoint("RIGHT")
    -- skip: tick every element of the current step (RestedXP then moves on by itself)
    bar.skip = UI.Button(bar, L["Skip step"], function()
        local addon = RXP()
        if not addon then return end
        local current = tonumber(G("RXPCData") and G("RXPCData").currentStep) or 1
        local step = addon.currentGuide and addon.currentGuide.steps and addon.currentGuide.steps[current]
        for _, element in ipairs(step and step.elements or {}) do
            if not element.optional then element.skip = true end
        end
        addon.updateSteps = true
        if ns.RefreshTracker then ns.RefreshTracker() end
    end, 100)
    bar.skip:SetHeight(26)
    bar.skip:SetPoint("LEFT", bar.back, "RIGHT", 6, 0)
    bar.skip:SetPoint("RIGHT", bar.forward, "LEFT", -6, 0)
    return bar
end

-- Lay the guide out in the tracker's content from y on; returns the height used
local function Layout(parent, y, width)
    local UI = ns.UI
    local addon = RXP()
    if not addon then return 0 end
    view.top = view.top or BuildTop(parent)
    view.buttons = view.buttons or BuildButtons(parent)
    local start = y
    local guide = addon.currentGuide
    local top = view.top
    local name = guide and (guide.title or (addon.GetGuideName and addon.GetGuideName(guide)) or guide.name) or ""
    top.name:SetText((tostring(name):gsub("\\n", " ")))
    local current = tonumber(G("RXPCData") and G("RXPCData").currentStep) or 1
    local total = guide and guide.steps and #guide.steps or 0
    local progress = total > 0 and math.min(current / total, 1) or 0
    top.bar:SetValue(progress)
    top.percent:SetText(math.floor(progress * 100 + 0.5) .. " %")
    top:ClearAllPoints()
    top:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
    top:SetWidth(width)
    top:Show()
    y = y + 28 + 8

    -- active steps in guide order, at most MAX_STEPS shown
    local steps = {}
    for _, step in pairs(addon.RXPFrame.activeSteps) do
        if type(step) == "table" and StepShown(step) then steps[#steps + 1] = step end
    end
    table.sort(steps, function(a, b) return (a.index or 0) < (b.index or 0) end)
    local s, e = 0, 0
    for _, step in ipairs(steps) do
        if s >= MAX_STEPS then break end
        s = s + 1
        local first = s == 1
        local head = StepHead(parent, s)
        head.text:SetText(step.title or L["Step %d"]:format(step.index or 0))
        head.text:SetTextColor(unpack(first and UI.HEADING or UI.MUTED))
        local gold = UI.HEADING
        head.line:SetColorTexture(gold[1], gold[2], gold[3], first and 0.3 or 0.1)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
        head:SetWidth(width)
        head:Show()
        y = y + 20 + 4
        for _, element in ipairs(step.elements or {}) do
            local text = ElementText(addon, element)
            if text then
                e = e + 1
                local row = ElementRow(parent, e)
                row.element = element
                local done = element.completed or element.skip
                row.box:SetShown(not element.textOnly)
                row.box.fill:SetShown(done and true or false)
                row.icon:SetText(ElementIcon(addon, element))
                row.text:SetWidth(width - 14 - 6 - 16 - 6)
                row.text:SetText(text)
                -- done: grey (fonts have no strike-through); the next step dimmed as a whole
                row.text:SetTextColor(unpack((done or not first) and UI.MUTED or UI.TEXT))
                row:SetAlpha(first and 1 or 0.75)
                local height = math.max(row.text:GetStringHeight(), 14) + 4
                row:SetHeight(height)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
                row:SetWidth(width)
                row:Show()
                y = y + height + 2
            end
        end
        y = y + 8
    end
    for i = s + 1, #stepHeads do stepHeads[i]:Hide() end
    for i = e + 1, #elementRows do elementRows[i]:Hide() end
    view.buttons:ClearAllPoints()
    view.buttons:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(y + 2))
    view.buttons:SetWidth(width)
    view.buttons:Show()
    y = y + 2 + 26 + 4
    return y - start
end

local function HideView()
    if view.top then view.top:Hide() end
    if view.buttons then view.buttons:Hide() end
    for _, head in ipairs(stepHeads) do head:Hide() end
    for _, row in ipairs(elementRows) do row:Hide() end
end

-- API for mUI's tracker (Quests/Tracker.lua) ---------------------------------------------------
ns.TrackerGuide = {
    -- tab offered: setting on and RestedXP ready with a guide
    Available = function() return Enabled() and Ready() end,
    Layout = function(parent, y, width)
        local ok, height = pcall(Layout, parent, y, width)
        if not ok then
            if DevLog then DevLog("MeredanUI", "RestedXP view: " .. tostring(height)) end
            HideView()
            return 0
        end
        return height
    end,
    Hide = HideView,
}

-- Keep RestedXP's window invisible while the tab exists; refresh the tracker on RestedXP's changes
local function Apply()
    HideWindow(Enabled() and Ready())
    if ns.RefreshTracker then ns.RefreshTracker() end
end
ns.ApplyRestedXP = Apply -- settings switch

local listener = {}
ns:On("PLAYER_LOGIN", function()
    local ace = LibStub and LibStub("AceEvent-3.0", true)
    if ace then
        ace:Embed(listener)
        for _, message in ipairs({ "RXP_STEP_ACTIVATED", "RXP_STEP_DEACTIVATED", "RXP_STEP_COMPLETE",
            "RXP_OBJECTIVE_COMPLETE", "RXPGuidesV2_UpdateActiveSteps", "RXPGuidesV2_GuideStepsChanged" }) do
            listener:RegisterMessage(message, function() C_Timer.After(0, Apply) end)
        end
    end
    -- text-only changes (objective counts) reach RestedXP's window through UpdateText
    C_Timer.After(1, function()
        local addon = RXP()
        local frame = addon and addon.RXPFrame and addon.RXPFrame.CurrentStepFrame
        if frame and type(frame.UpdateText) == "function" then
            hooksecurefunc(frame, "UpdateText", function()
                if ns.RefreshTracker then ns.RefreshTracker() end
            end)
        end
        Apply()
    end)
end)
