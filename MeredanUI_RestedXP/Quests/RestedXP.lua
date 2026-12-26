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

-- Quest break (pause button in the tab row): arrow, map icons, routes and guide items are out of
-- sight. RestedXP itself keeps running, so steps are still completed meanwhile.
local function Paused() return Enabled() and ns.db.rxpPaused == true end

-- RestedXP ready with a guide and the data we read?
local function Ready()
    local addon = RXP()
    return addon and addon.currentGuide and not addon.currentGuide.empty and addon.RXPFrame
        and type(addon.RXPFrame.activeSteps) == "table" and type(addon.SetStep) == "function" and true or false
end

-- No guide yet: RestedXP picks one by itself only at level 1 (SelectDefaultGuide), later the
-- player has to right-click its window. The tab then offers its guide list instead.
local function NeedsPick()
    local addon = RXP()
    return addon and addon.RXPFrame and type(addon.RXPFrame.DropDownMenu) == "function"
        and (not addon.currentGuide or addon.currentGuide.empty) and true or false
end

-- RestedXP's window: shown (its logic needs that) but invisible while the tab is on -------------
local hidden = false
-- Its timer bars (flight time, quest timers: LibCandyBar, parented to UIParent) are anchored to that
-- window, so they'd show up at the screen edge: invisible as well, shown in the tab instead. The bars
-- come from a pool other addons share: alpha goes back before a bar returns to it (Stop callback).
local fadedBars = setmetatable({}, { __mode = "k" })
local function TimerBars()
    local addon = RXP()
    local container = addon and addon.RXPFrame and addon.RXPFrame.BarContainer
    return container and container.bars or {}
end
local function FadeBars(on)
    for _, bar in pairs(TimerBars()) do
        if on then
            bar:SetAlpha(0)
            fadedBars[bar] = true
        elseif fadedBars[bar] then
            bar:SetAlpha(1)
            fadedBars[bar] = nil
        end
    end
end
local function HideWindow(on)
    local addon = RXP()
    local frame = addon and addon.RXPFrame
    if not frame then return end
    local arrow = addon.arrowFrame -- its own arrow: the tab shows mUI's arrow line instead
    if on then
        frame:SetAlpha(0)
        frame:SetScale(0.001)
        -- the arrow frame's own alpha is RestedXP's (it fades it every frame): hide its parts instead
        if arrow then
            if arrow.texture then arrow.texture:SetAlpha(0) end
            if arrow.text then arrow.text:SetAlpha(0) end
            arrow:EnableMouse(false)
        end
        hidden = true
        FadeBars(true)
    elseif hidden then
        hidden = false
        frame:SetAlpha(1)
        if arrow then
            if arrow.texture then arrow.texture:SetAlpha(1) end
            if arrow.text then arrow.text:SetAlpha(1) end
            arrow:EnableMouse(true)
        end
        FadeBars(false)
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
local guideVisible = false -- the guide tab is the one shown (set by Layout / HideView)
local DockLater -- re-dock the targets/items row (defined with the dock below)
local BarItems -- RestedXP items/targets for mUI's item bar (defined below)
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
    ns.HookScript(top.menu, "OnEnter", "OnEnter RestedXP.lua:145", function(self)
        GameTooltip:SetOwner(self, ns.TrackerOnLeft and ns.TrackerOnLeft() and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
        GameTooltip:SetText(L["Pick a guide"], 1, 1, 1)
        GameTooltip:Show()
    end)
    ns.HookScript(top.menu, "OnLeave", "OnLeave RestedXP.lua:150", function() GameTooltip:Hide() end)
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
    ns.SetScript(row.box, "OnClick", "OnClick RestedXP.lua:190", function(self)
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
    -- like RestedXP's own rows: links open its copy window (OpenLink), tooltips on hover
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.05)
    row.hover:Hide()
    ns.SetScript(row, "OnEnter", "OnEnter RestedXP.lua:212", function(self)
        local element = self.element
        if not element then return end
        if element.url then self.hover:Show() end
        local tip = type(element.tooltip) == "string" and element.tooltip
        if tip then
            GameTooltip:SetOwner(self, ns.TrackerOnLeft and ns.TrackerOnLeft() and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
            GameTooltip:SetText(tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    ns.SetScript(row, "OnLeave", "OnLeave RestedXP.lua:223", function(self) self.hover:Hide() GameTooltip:Hide() end)
    ns.SetScript(row, "OnMouseUp", "OnMouseUp RestedXP.lua:224", function(self, button)
        local element, addon = self.element, RXP()
        if button ~= "LeftButton" or not (element and element.url and addon) then return end
        local comms = addon.comms
        if comms and type(comms.OpenLink) == "function" then pcall(comms.OpenLink, element.url) end
    end)
    elementRows[i] = row
    return row
end

-- Distance line under the current step (design): mUI's arrow towards RestedXP's waypoint, name and
-- yards, colours like the quest tracker's distance (green near, gold, red far)
local NEAR, MID, FAR = { 0.44, 0.80, 0.45 }, { 0.92, 0.77, 0.36 }, { 0.88, 0.38, 0.32 }
local function DistanceColor(yards, near, mid, far)
    near, mid, far = near or NEAR, mid or MID, far or FAR
    local from, to, t
    if yards <= 100 then return unpack(near) end
    if yards <= 500 then from, to, t = near, mid, (yards - 100) / 400
    elseif yards < 1500 then from, to, t = mid, far, (yards - 500) / 1000
    else return unpack(far) end
    return from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t, from[3] + (to[3] - from[3]) * t
end

local function Waypoint()
    local addon = RXP()
    local element = addon and addon.arrowFrame and addon.arrowFrame.element
    if type(element) ~= "table" or not (element.wx and element.wy) then return nil end
    return element
end

-- Setting: the big arrow in the screen centre (below) instead of the small line in the tab
local function ArrowCentred() return ns.db.rxpArrow == "center" end

-- Direction (counterclockwise from ahead, nil if unknown) and yards; call through pcall
local function Direction(HBD, element)
    local x, y, instance = HBD:GetPlayerWorldPosition()
    if not x or (element.instance and element.instance ~= instance) then return nil end
    local a, d = HBD:GetWorldVector(instance, x, y, element.wx, element.wy)
    local facing = GetPlayerFacing()
    return a and facing and (a - facing) or nil, d
end

local function UpdateDistance(line)
    local element = Waypoint()
    local HBD = LibStub and LibStub("HereBeDragons-2.0", true)
    if not (element and HBD) then line.arrow:Hide() line.text:SetText("") return end
    local ok, angle, yards = pcall(Direction, HBD, element)
    if not ok then return end
    line.arrow:SetShown(angle ~= nil)
    if angle then line.arrow:SetRotation(angle) end -- art points up, like the tracker's arrow
    if yards then line.arrow:SetVertexColor(DistanceColor(yards)) end
    local name = element.title or element.text
    name = type(name) == "string" and name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " ") or nil
    local dist = yards and L["%d yd"]:format(math.floor(yards + 0.5)) or nil
    line.text:SetText((name and dist) and (name .. "  ·  " .. dist) or dist or name or "")
end

local function DistanceLine(parent)
    local UI = ns.UI
    local line = CreateFrame("Frame", nil, parent)
    line:SetHeight(16)
    line.arrow = UI.Icon(line, "Navigation", 15, UI.ACCENT)
    line.arrow:SetPoint("LEFT", 0, 0)
    line.text = UI.Text(line, 11, "LEFT", UI.MUTED)
    line.text:SetPoint("LEFT", 20, 0)
    line.text:SetPoint("RIGHT")
    line.text:SetWordWrap(false)
    line.elapsed = 0
    ns.SetOnUpdate(line, "OnUpdate RestedXP.lua:292", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed < 0.05 then return end -- 20x per second, like the tracker's arrow
        self.elapsed = 0
        UpdateDistance(self)
    end)
    return line
end

-- RestedXP's timers (flight, quest) as small bars under the guide name
local timerRows = {}
local function TimerRow(parent, i)
    if timerRows[i] then return timerRows[i] end
    local UI = ns.UI
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(16)
    row.label = UI.Text(row, 11, "LEFT")
    row.label:SetPoint("LEFT")
    row.label:SetWordWrap(false)
    row.time = UI.Text(row, 11, "RIGHT", UI.MUTED)
    row.time:SetPoint("RIGHT")
    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetHeight(3)
    row.bar:SetPoint("BOTTOMLEFT")
    row.bar:SetPoint("BOTTOMRIGHT")
    row.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    row.bar:SetStatusBarColor(unpack(UI.ACCENT))
    local bg = row.bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.1)
    row.label:SetPoint("RIGHT", row.time, "LEFT", -8, 0)
    ns.SetOnUpdate(row, "OnUpdate RestedXP.lua:323", function(self)
        local bar = self.candy
        if not (bar and bar.exp) then return end
        local left = math.max(bar.exp - GetTime(), 0)
        local total = math.max((bar.exp or 0) - (bar.start or 0), 0.01)
        self.bar:SetMinMaxValues(0, total)
        self.bar:SetValue(left)
        self.time:SetText(("%d:%02d"):format(math.floor(left / 60), math.floor(left % 60)))
        if left <= 0 and ns.RefreshTracker then self.candy = nil ns.RefreshTracker() end
    end)
    timerRows[i] = row
    return row
end

-- Flat button like the design: dark field with a thin edge, lighter on hover (no bevel)
local function FlatButton(parent, width, onClick, warm)
    local UI = ns.UI
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 28, 24)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    local base = warm and { 0.165, 0.149, 0.125, 1 } or { 0.114, 0.125, 0.141, 1 }
    b.bg:SetColorTexture(unpack(base))
    local edge = warm and { 0.29, 0.26, 0.21, 1 } or { 0.2, 0.216, 0.235, 1 }
    for _, e in ipairs(ns.AddBorder(b, true)) do e:SetVertexColor(unpack(edge)) end
    ns.SetScript(b, "OnEnter", "OnEnter RestedXP.lua:348", function(self)
        self.bg:SetColorTexture(base[1] + 0.06, base[2] + 0.06, base[3] + 0.06, 1)
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(self.tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    ns.SetScript(b, "OnLeave", "OnLeave RestedXP.lua:356", function(self) self.bg:SetColorTexture(unpack(base)) GameTooltip:Hide() end)
    ns.SetScript(b, "OnClick", "OnClick RestedXP.lua:357", onClick)
    b:SetPushedTextOffset(0, -1)
    return b, UI
end

local function BuildButtons(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(24)
    local function Step(delta)
        local addon = RXP()
        local current = tonumber(G("RXPCData") and G("RXPCData").currentStep) or 1
        if addon and addon.SetStep then pcall(addon.SetStep, math.max(current + delta, 1)) end
        if ns.RefreshTracker then ns.RefreshTracker() end
    end
    local function Arrow(rotation, delta, tip)
        local b, UI = FlatButton(bar, 28, function() Step(delta) end)
        b.tip = tip
        local icon = UI.Icon(b, "ChevronDown", 14, UI.TEXT)
        icon:SetPoint("CENTER")
        icon:SetRotation(rotation)
        return b
    end
    bar.back = Arrow(-math.pi / 2, -1, L["Previous step"])
    bar.back:SetPoint("LEFT")
    bar.forward = Arrow(math.pi / 2, 1, L["Next step"])
    bar.forward:SetPoint("RIGHT")
    -- skip: tick every element of the current step (RestedXP then moves on by itself)
    local skip, UI = FlatButton(bar, 100, function()
        local addon = RXP()
        if not addon then return end
        local current = tonumber(G("RXPCData") and G("RXPCData").currentStep) or 1
        local step = addon.currentGuide and addon.currentGuide.steps and addon.currentGuide.steps[current]
        for _, element in ipairs(step and step.elements or {}) do
            if not element.optional then element.skip = true end
        end
        addon.updateSteps = true
        if ns.RefreshTracker then ns.RefreshTracker() end
    end, true)
    skip.text = UI.Text(skip, 12, "CENTER")
    skip.text:SetPoint("CENTER", 0, -1)
    skip.text:SetText(L["Skip step"])
    skip:SetFontString(skip.text)
    skip:SetPoint("LEFT", bar.back, "RIGHT", 6, 0)
    skip:SetPoint("RIGHT", bar.forward, "LEFT", -6, 0)
    bar.skip = skip
    return bar
end

-- Lay the guide out in the tracker's content from y on; returns the height used
local LayoutPick -- the tab without a guide (below)
local function Layout(parent, y, width)
    local UI = ns.UI
    local addon = RXP()
    if not addon then return 0 end
    if not Ready() and NeedsPick() then return LayoutPick(parent, y, width) end
    if view.pick then view.pick:Hide() end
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

    -- running timers (sorted: shortest first)
    local timers = {}
    for label, bar in pairs(TimerBars()) do
        if bar.exp and bar.exp > GetTime() then timers[#timers + 1] = { label = label, bar = bar } end
    end
    table.sort(timers, function(a, b) return a.bar.exp < b.bar.exp end)
    for i, timer in ipairs(timers) do
        local row = TimerRow(parent, i)
        row.candy = timer.bar
        row.label:SetText(timer.label ~= "" and timer.label or L["Timer"])
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
        row:SetWidth(width)
        row:Show()
        y = y + 16 + 6
    end
    for i = #timers + 1, #timerRows do timerRows[i]:Hide() timerRows[i].candy = nil end
    if #timers > 0 then y = y + 4 end

    -- active steps in guide order, at most MAX_STEPS shown
    local steps = {}
    for _, step in pairs(addon.RXPFrame.activeSteps) do
        if type(step) == "table" and StepShown(step) then steps[#steps + 1] = step end
    end
    table.sort(steps, function(a, b) return (a.index or 0) < (b.index or 0) end)
    local s, e = 0, 0
    local distanceShown = false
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
                row:EnableMouse((element.url or type(element.tooltip) == "string") and true or false)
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
        -- the waypoint belongs to this step: distance line below its elements
        local waypoint = first and not ArrowCentred() and not Paused() and Waypoint()
        if waypoint and (waypoint.step == nil or waypoint.step == step) then
            view.distance = view.distance or DistanceLine(parent)
            view.distance:ClearAllPoints()
            view.distance:SetPoint("TOPLEFT", parent, "TOPLEFT", 14 + 6, -(y + 2))
            view.distance:SetWidth(width - 20)
            view.distance:Show()
            UpdateDistance(view.distance)
            y = y + 2 + 16 + 2
            distanceShown = true
        end
        y = y + 8
    end
    if not distanceShown and view.distance then view.distance:Hide() end
    for i = s + 1, #stepHeads do stepHeads[i]:Hide() end
    for i = e + 1, #elementRows do elementRows[i]:Hide() end
    view.buttons:ClearAllPoints()
    view.buttons:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(y + 2))
    view.buttons:SetWidth(width)
    view.buttons:Show()
    y = y + 2 + 24 + 4
    local alpha = Paused() and 0.45 or 1
    top:SetAlpha(alpha)
    view.buttons:SetAlpha(alpha)
    for i = 1, s do stepHeads[i]:SetAlpha(alpha) end
    if Paused() then
        for i = 1, e do elementRows[i]:SetAlpha(alpha) end -- else set per step above
    end
    if not guideVisible then guideVisible = true if DockLater then DockLater() end end
    return y - start
end

-- RestedXP's guide menu (its EasyMenu table: titles, entries with func/arg1/arg2, sub-menus in
-- menuList) in mUI's list: one level at a time, an entry with a sub-menu opens it in place with a
-- Back row on top. Blizzard's shared DropDownList frames are never touched (taint).
local function TextOf(entry)
    local text = entry.text
    if type(text) == "function" then text = text() end
    return type(text) == "string" and text or nil
end
local function ShowGuideMenu(owner)
    local addon = RXP()
    local frame = addon and addon.RXPFrame
    if not (frame and type(frame.GenerateMenuTable) == "function") then
        if frame and type(frame.DropDownMenu) == "function" then frame.DropDownMenu() end
        return
    end
    local ok, root = pcall(frame.GenerateMenuTable)
    if not (ok and type(root) == "table") then root = frame.menuList end
    if type(root) ~= "table" then return end
    local UI = ns.UI
    local stack = {} -- the menus above the one shown
    local function Open(menu, title)
        local items = {}
        if #stack > 0 then items[1] = { value = "back", label = "< " .. L["Back"], color = UI.MUTED } end
        for index, entry in ipairs(menu) do
            local text = TextOf(entry)
            if text and text:gsub("%s", "") ~= "" then
                text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                if entry.isTitle then
                    items[#items + 1] = { value = "title" .. index, inert = true, title = true, label = text, color = UI.ACCENT }
                else
                    local checked = entry.checked
                    if type(checked) == "function" then checked = checked(entry) end
                    items[#items + 1] = {
                        value = index, label = text,
                        submenu = (entry.hasArrow and type(entry.menuList) == "table") and true or nil,
                        inert = entry.disabled and true or nil, color = entry.disabled and UI.MUTED or nil,
                        icon = (checked and not entry.notCheckable) and "Check" or nil, iconColor = UI.ACCENT,
                    }
                end
            end
        end
        UI.CloseList()
        UI.OpenList(owner, items, nil, function(value)
            if value == "back" then
                local prev = table.remove(stack)
                -- (the list hides itself right after this call: open the next one a frame later)
                ns.After("Timer RestedXP.lua:menu", 0, function() Open(prev.menu, prev.title) end)
                return
            end
            local entry = menu[value]
            if not entry then return end
            if entry.hasArrow and type(entry.menuList) == "table" then
                stack[#stack + 1] = { menu = menu, title = title }
                ns.After("Timer RestedXP.lua:menu", 0, function() Open(entry.menuList, TextOf(entry)) end)
            elseif type(entry.func) == "function" then
                -- as EasyMenu calls it: (button, arg1, arg2, checked)
                local okClick, err = pcall(entry.func, { value = entry.value, arg1 = entry.arg1, arg2 = entry.arg2 },
                    entry.arg1, entry.arg2, entry.checked)
                if not okClick and DevLog then DevLog("MeredanUI", "RestedXP menu: " .. tostring(err)) end
            end
        end, { title = title, indent = true }) -- (below the button: a sub-list opens in the same place)
    end
    Open(root, L["Choose guide"])
end

-- no guide yet: a line and RestedXP's own guide list behind a button
LayoutPick = function(parent, y, width)
    if not view.pick then
        local UI = ns.UI
        local pick = CreateFrame("Frame", nil, parent)
        pick.text = UI.Text(pick, 12, "LEFT", UI.MUTED)
        pick.text:SetPoint("TOPLEFT", 4, 0)
        pick.text:SetText(L["No guide chosen"])
        local button
        button = FlatButton(pick, 140, function() ShowGuideMenu(button) end, true)
        button.text = UI.Text(button, 12, "CENTER")
        button.text:SetPoint("CENTER", 0, -1)
        button.text:SetText(L["Choose guide"])
        button:SetFontString(button.text)
        button:SetPoint("TOPLEFT", pick.text, "BOTTOMLEFT", -4, -8)
        pick:SetHeight(16 + 8 + 24)
        view.pick = pick
    end
    -- (the guide's own parts from an earlier guide)
    if view.top then view.top:Hide() end
    if view.buttons then view.buttons:Hide() end
    if view.distance then view.distance:Hide() end
    for _, row in ipairs(timerRows) do row:Hide() end
    for _, head in ipairs(stepHeads) do head:Hide() end
    for _, row in ipairs(elementRows) do row:Hide() end
    view.pick:ClearAllPoints()
    view.pick:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(y + 4))
    view.pick:SetWidth(width)
    view.pick:Show()
    return 4 + view.pick:GetHeight() + 6
end

local function HideView()
    if view.pick then view.pick:Hide() end
    if guideVisible then guideVisible = false if DockLater then DockLater() end end
    if view.top then view.top:Hide() end
    if view.buttons then view.buttons:Hide() end
    if view.distance then view.distance:Hide() end
    for _, row in ipairs(timerRows) do row:Hide() end
    for _, head in ipairs(stepHeads) do head:Hide() end
    for _, row in ipairs(elementRows) do row:Hide() end
end

-- API for mUI's tracker (Quests/Tracker.lua) ---------------------------------------------------
ns.TrackerGuide = {
    -- tab offered: setting on and RestedXP ready with a guide, or waiting for one to be picked
    Available = function() return Enabled() and (Ready() or NeedsPick()) end,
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
    CanPause = function() return Enabled() and Ready() end,
    Paused = Paused,
    TogglePause = function()
        ns.db.rxpPaused = not ns.db.rxpPaused or nil
        if ns.ApplyRestedXP then ns.ApplyRestedXP() end
        local addon = RXP()
        if addon and type(addon.UpdateMap) == "function" then pcall(addon.UpdateMap, true) end -- icons away or back
    end,
    BarItems = function()
        if Paused() then return {} end
        local ok, list = pcall(BarItems)
        return ok and list or {}
    end,
}

-- Big arrow in the upper screen centre (setting "Arrow"): lies flat on the ground and turns towards
-- RestedXP's waypoint; below it the objective it leads to and the distance. Click-through.
local ARROW_SIZE, ARROW_FRAMES, ARROW_COLS = 79, 64, 8 -- Media/GuideArrow.tga (tools/build_guide_arrow.py)
local ARROW_TOP = 0.15 -- share of the screen height above it: clear of the top widgets and error texts
-- lighter than the tab's colours: the grey shades of the picture darken them
local ARROW_NEAR, ARROW_MID, ARROW_FAR = { 0.56, 0.89, 0.56 }, { 1, 0.88, 0.51 }, { 0.98, 0.53, 0.47 }
local center
local centerDemo = false

local function OpenObjective(element)
    return type(element) == "table" and not (element.completed or element.skip or element.textOnly and element.tag ~= "complete")
end

-- One line for the waypoint: the objective RestedXP ties it to, else the step's first open one, else
-- the guide's own hint. Yellow ! and ? as in the tab.
local function WaypointText(addon, waypoint)
    local step = waypoint.step
    local objective, text
    if type(step) == "table" then
        local parent = waypoint.parent
        if OpenObjective(parent) and parent.step == step then objective = parent end
        text = objective and ElementText(addon, objective)
        for _, element in ipairs(not text and step.elements or {}) do
            if OpenObjective(element) then
                objective, text = element, ElementText(addon, element)
                if text then break end
            end
        end
    end
    if not text then
        objective = nil
        text = type(waypoint.title) == "string" and waypoint.title ~= "" and waypoint.title or ElementText(addon, waypoint)
    end
    if type(text) ~= "string" then return "" end
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = strtrim((text:gsub("\\n", " "):gsub("%s+", " ")))
    local tag = objective and objective.tag
    if text ~= "" and (tag == "accept" or tag == "turnin") then text = ElementIcon(addon, objective) .. " " .. text end
    return text
end

local function TurnArrow(angle)
    local turn = -angle % (2 * math.pi) -- clockwise
    local mirrored = turn > math.pi
    if mirrored then turn = 2 * math.pi - turn end
    local cell = math.floor(turn / math.pi * (ARROW_FRAMES - 1) + 0.5)
    if center.cell == cell and center.mirrored == mirrored then return end
    center.cell, center.mirrored = cell, mirrored
    local size = 1 / ARROW_COLS
    local left, top = (cell % ARROW_COLS) * size, math.floor(cell / ARROW_COLS) * size
    if mirrored then center.arrow:SetTexCoord(left + size, left, top, top + size)
    else center.arrow:SetTexCoord(left, left + size, top, top + size) end
end

local function SetCenterText(goal, yards)
    center.goal:SetText(goal)
    center.distance:SetText(L["%d yd"]:format(math.floor(yards + 0.5)))
    center.distance:ClearAllPoints()
    center.distance:SetPoint("TOP", goal ~= "" and center.goal or center.arrow, "BOTTOM", 0, -2)
end

local function UpdateCenter(self, elapsed)
    if centerDemo then return end
    local addon, element = RXP(), Waypoint()
    local HBD = LibStub and LibStub("HereBeDragons-2.0", true)
    local angle, yards, ok
    -- hideArrow: RestedXP has no waypoint now or you are in an instance; the level-up display takes the same spot
    local levelUp = G("MeredanUILevelUp")
    if addon and element and HBD and addon.hideArrow ~= true and not (levelUp and levelUp:IsShown()) then
        ok, angle, yards = pcall(Direction, HBD, element)
    end
    local shown = (ok and angle ~= nil and yards ~= nil) or false
    self.content:SetShown(shown)
    if not shown then self.wait = 0 return end
    TurnArrow(angle)
    self.wait = (self.wait or 0) - elapsed
    if self.wait > 0 and self.element == element then return end
    self.wait, self.element = 0.2, element
    self.arrow:SetVertexColor(DistanceColor(yards, ARROW_NEAR, ARROW_MID, ARROW_FAR))
    SetCenterText(WaypointText(addon, element), yards)
end

local function BuildCenter()
    center = CreateFrame("Frame", "MeredanUIGuideArrow", UIParent)
    center:SetSize(ns.Snap(280), ns.Snap(ARROW_SIZE + 36))
    center:SetFrameStrata("LOW") -- windows cover it
    center:EnableMouse(false)
    center.content = CreateFrame("Frame", nil, center) -- hidden without a direction; the outer frame keeps updating
    center.content:SetAllPoints()
    center.arrow = center.content:CreateTexture(nil, "ARTWORK")
    center.arrow:SetTexture(ns.MEDIA .. "GuideArrow", nil, nil, "TRILINEAR")
    center.arrow:SetSize(ns.Snap(ARROW_SIZE), ns.Snap(ARROW_SIZE))
    center.arrow:SetPoint("TOP")
    center.goal = ns.CreateText(center.content, 12, "CENTER", "OUTLINE")
    center.goal:SetTextColor(0.953, 0.929, 0.878)
    center.goal:SetPoint("TOP", center.arrow, "BOTTOM", 0, -2)
    center.goal:SetWidth(ns.Snap(280)) -- longer texts end in "..."
    center.distance = ns.CreateText(center.content, 11, "CENTER", "OUTLINE")
    center.distance:SetTextColor(0.847, 0.796, 0.690)
    ns.SetOnUpdate(center, "OnUpdate RestedXP.lua:766", UpdateCenter)
end

local function ApplyCenter()
    local on = centerDemo or (ArrowCentred() and Enabled() and Ready() and not Paused())
    if not on then
        if center then center:Hide() end
        return
    end
    if not center then BuildCenter() end
    center:ClearAllPoints()
    center:SetPoint("TOP", UIParent, "TOP", 0, -ns.Snap(UIParent:GetHeight() * ARROW_TOP))
    center.wait = 0
    center:Show()
end

ns.GuideArrowDemo = {
    Start = function()
        if not (ArrowCentred() and Enabled()) then return end
        centerDemo = true
        ApplyCenter()
        TurnArrow(-math.rad(35))
        center.arrow:SetVertexColor(DistanceColor(312, ARROW_NEAR, ARROW_MID, ARROW_FAR))
        SetCenterText(L["%d/%d %s slain"]:format(3, 12, "Nightbane Dark Runner"), 312)
        center.content:Show()
    end,
    Stop = function() centerDemo = false ApplyCenter() end,
    IsActive = function() return centerDemo end,
}

-- RestedXP's small windows (Active Targets, Active Items) in mUI's look. Their buttons are secure
-- (target macros, item use): never moved, resized or re-parented, only a thin edge is added to each,
-- out of combat. RestedXP redraws its theme through UpdateSubTheme: the look is re-applied after it.
local function SkinButtons(list)
    if InCombatLockdown() then return ns.AfterCombat(function() SkinButtons(list) end) end
    for _, button in ipairs(list or {}) do
        if not button.muiEdge then
            button.muiEdge = ns.AddBorder(button, true)
            ns.PaintItemEdges(button.muiEdge)
        end
    end
end

-- Docked under the tracker the windows lose their chrome (title, background, edges): only the
-- buttons stay, as one row in the style of the quest item bar
local function RestyleMini(window)
    local frame, title = window.frame, window.title
    if not frame then return end
    if frame.SetBackdrop then pcall(frame.SetBackdrop, frame, nil) end
    for _, region in ipairs({ frame:GetRegions() }) do
        if region.SetAlpha then region:SetAlpha(0) end
    end
    if title then title:SetAlpha(0) title:EnableMouse(false) end
    if frame.shadow then frame.shadow:Hide() end
    -- RestedXP's own layers (seen in /fstack): border, background, shadow
    for _, key in ipairs({ "rxpBorder", "rxpBackground", "rxpShadow" }) do
        if frame[key] and frame[key].SetAlpha then frame[key]:SetAlpha(0) end
    end
    -- other child frames that are not buttons (edges, shadow layers): out of sight
    for _, child in ipairs({ frame:GetChildren() }) do
        if child ~= title and child:GetObjectType() ~= "Button" and child ~= window.content then child:SetAlpha(0) end
    end
    SkinButtons(window.enemyTargetButtons)
    SkinButtons(window.friendlyTargetButtons)
    SkinButtons(window.buttonList)
end

local function SkinMini(window)
    if type(window) ~= "table" or window.muiHooked then return end
    window.muiHooked = true
    if type(window.UpdateSubTheme) == "function" then ns.Hook("Hook RestedXP.lua:836", window, "UpdateSubTheme", RestyleMini) end
    RestyleMini(window)
end

local function SkinMiniWindows()
    local addon = RXP()
    if not addon then return end
    local targeting = addon.targeting
    if targeting and targeting.activeTargetWindow then
        SkinMini(targeting.activeTargetWindow)
        if not targeting.muiHooked and type(targeting.UpdateTargetFrame) == "function" then
            targeting.muiHooked = true
            ns.Hook("Hook RestedXP.lua:848", targeting, "UpdateTargetFrame", function(self)
                local window = self.activeTargetWindow
                if window then
                    SkinButtons(window.enemyTargetButtons)
                    SkinButtons(window.friendlyTargetButtons)
                end
            end)
        end
    end
    if addon.activeItemWindow then SkinMini(addon.activeItemWindow) end
end

-- Map and minimap icons in the mUI look: finished shield pictures (Benny 06.12.2026, draft B, Media/Map/RXP*.tga
-- from tools/map/*.svg) for what the step is about: yellow ! accept, ? turn in, a sword for killing, a
-- bag for collecting, a flag for going somewhere. The current step large, bright bronze with a mint inner
-- line, later steps small and grey. No numbers on the map: RestedXP's tooltip on the icon names the step. Icons with
-- RestedXP's own picture keep that picture.
local PRIORITY = { turnin = 1, accept = 2, complete = 3, combat = 3, collect = 4, collectmultiple = 4 }
local PIN = { accept = "Accept", turnin = "TurnIn", complete = "Kill", combat = "Kill", collect = "Collect",
    collectmultiple = "Collect", ["goto"] = "Goto" }

local function StepKind(step, pin)
    local best, bestRank
    for _, element in ipairs((step and step.elements) or (pin and pin.elements) or {}) do
        local rank = element.tag and PRIORITY[element.tag]
        if rank and (not bestRank or rank < bestRank) then best, bestRank = element.tag, rank end
    end
    return best or "goto"
end

local function RestylePin(icon, pin)
    if not (icon and icon.text and pin) then return end
    local label = icon.text:GetText() or ""
    if not icon.muiPin then
        local m = icon:CreateTexture(nil, "OVERLAY", nil, 7)
        m:SetPoint("CENTER")
        icon.muiPin = m
    end
    local m = icon.muiPin
    if label:find("|T", 1, true) then m:Hide() icon.text:Show() return end -- RestedXP's own picture
    local element = pin.elements and pin.elements[1]
    local step = element and (element.step or pin.step) or pin.step
    local active = step and step.active
    if icon.SetBackdropColor then icon:SetBackdropColor(0, 0, 0, 0) end
    if icon.inner then icon.inner:Hide() end
    if icon.muiBox then icon.muiBox:Hide() end -- the square look of an earlier version
    icon.text:Hide()
    local size = active and 26 or 18 -- the current step clearly bigger than the later ones (Benny)
    icon:SetSize(size, size)
    m:SetSize(size, size)
    m:SetAlpha(1)
    m:SetTexture(ns.MEDIA .. "Map\\RXP" .. (PIN[StepKind(step, pin)] or "Goto") .. (active and "" or "Later"), nil, nil, "TRILINEAR")
    m:Show()
end

local function HookPin(icon)
    if not icon or icon.muiPinHooked or type(icon.render) ~= "function" then return end
    icon.muiPinHooked = true
    ns.Hook("Hook RestedXP.lua:906", icon, "render", RestylePin)
    if icon.activeObject then RestylePin(icon, icon.activeObject) end
end

-- Quest break: RestedXP's map and minimap icons are taken off again right after it adds them
local function SetupPause()
    local pins = LibStub and LibStub("HereBeDragons-Pins-2.0", true)
    local addon = RXP()
    if not (pins and addon) then return end
    for add, remove in pairs({ AddWorldMapIconMap = "RemoveWorldMapIcon", AddMinimapIconMap = "RemoveMinimapIcon" }) do
        if type(pins[add]) == "function" and type(pins[remove]) == "function" then
            ns.Hook("Hook RestedXP.lua:917", pins, add, function(self, ref, icon)
                if ref == addon and Paused() then self[remove](self, ref, icon) end
            end)
        end
    end
end

local function SetupPins()
    local pins = LibStub and LibStub("HereBeDragons-Pins-2.0", true)
    local addon = RXP()
    if not (pins and addon) then return end
    for _, name in ipairs({ "AddWorldMapIconMap", "AddMinimapIconMap" }) do
        if type(pins[name]) == "function" then
            ns.Hook("Hook RestedXP.lua:930", pins, name, function(_, ref, icon) if ref == addon then HookPin(icon) end end)
        end
    end
end

-- Route lines on mUI's map. RestedXP draws its lines (paths and area outlines of the active steps,
-- element.segments) only while Blizzard's world map is open, which mUI replaces. So they are drawn
-- again here from the same data, in the mUI look (mint line, dark edge), on mUI's map canvas
-- (MeredanUIMapCanvas, Map/WorldMap.lua). Same rules as RestedXP: active steps only, skipped or
-- finished parts left out, connectPoints closes an outline, negative start = dashed part.
local routeHost, routeLines = nil, {}
local function RouteLine(i)
    if routeLines[i] then return routeLines[i] end
    local edge = routeHost:CreateLine(nil, "OVERLAY", nil, -6)
    edge:SetColorTexture(0, 0, 0, 0.55)
    local line = routeHost:CreateLine(nil, "OVERLAY", nil, -5)
    line:SetColorTexture(ns.UI.ACCENT[1], ns.UI.ACCENT[2], ns.UI.ACCENT[3], 0.9)
    routeLines[i] = { line = line, edge = edge }
    return routeLines[i]
end

local function DrawRoute()
    local map = G("MeredanUIMapCanvas")
    local addon = RXP()
    if not (map and map:IsVisible() and addon and addon.RXPFrame and Enabled()) then return end
    if Paused() then
        for _, seg in ipairs(routeLines) do seg.line:Hide() seg.edge:Hide() end
        return
    end
    local canvas = map.GetCanvas and map:GetCanvas()
    local mapID = map.GetMapID and map:GetMapID()
    if not (canvas and mapID) then return end
    if not routeHost then
        routeHost = CreateFrame("Frame", nil, canvas)
        routeHost:SetAllPoints(canvas)
    end
    routeHost:SetFrameLevel(2010)
    local width, height = canvas:GetSize()
    local scale = map.GetCanvasScale and map:GetCanvasScale() or 1
    local HBD = LibStub and LibStub("HereBeDragons-2.0", true)
    local function Point(x, y, zone) -- 0-100 coordinates of the element's zone -> canvas position
        x, y = x / 100, y / 100
        if zone ~= mapID then
            if not HBD then return nil end
            x, y = HBD:TranslateZoneCoordinates(x, y, zone, mapID)
            if not x then return nil end
        end
        return x * width, -y * height
    end
    local n = 0
    local function Segment(element, sX, sY, fX, fY)
        local x1, y1 = Point(sX, sY, element.zone)
        local x2, y2 = Point(fX, fY, element.zone)
        if not (x1 and x2) then return end
        n = n + 1
        local seg = RouteLine(n)
        local thickness = (tonumber(element.thickness) or 3) / math.max(scale, 0.2)
        for _, l in ipairs({ seg.edge, seg.line }) do
            l:SetStartPoint("TOPLEFT", routeHost, x1, y1)
            l:SetEndPoint("TOPLEFT", routeHost, x2, y2)
            l:Show()
        end
        seg.line:SetThickness(thickness)
        seg.edge:SetThickness(thickness + 2 / math.max(scale, 0.2))
    end
    for _, step in pairs(addon.RXPFrame.activeSteps) do
        for _, element in ipairs(type(step) == "table" and step.elements or {}) do
            local segments = element.zone and element.segments
            if segments and not element.skip and not (element.parent and (element.parent.completed or element.parent.skip)) then
                local count = #segments
                for i = 1, count - 1, 2 do
                    local sX, sY = segments[i], segments[i + 1]
                    local fX, fY
                    if element.connectPoints then
                        fX, fY = segments[(i + 1) % count + 1], segments[(i + 2) % count + 1]
                    else
                        fX, fY = segments[i + 2], segments[i + 3]
                    end
                    if sX and sY and fX and fY then
                        -- negative start: dashed in RestedXP; here a plain line with the same course
                        Segment(element, math.abs(sX), math.abs(sY), math.abs(fX), math.abs(fY))
                    end
                end
            end
        end
    end
    for i = n + 1, #routeLines do routeLines[i].line:Hide() routeLines[i].edge:Hide() end
end

local function SetupRoute()
    local map = G("MeredanUIMapCanvas")
    if not map or map.muiRouteHooked then return end
    map.muiRouteHooked = true
    ns.HookScript(map, "OnShow", "OnShow RestedXP.lua:1023", function() ns.After("Timer RestedXP.lua:1023", 0, function() pcall(DrawRoute) end) end)
    for _, method in ipairs({ "OnMapChanged", "OnCanvasScaleChanged", "OnCanvasSizeChanged" }) do
        if type(map[method]) == "function" then
            ns.Hook("Hook RestedXP.lua:1026", map, method, function() pcall(DrawRoute) end)
        end
    end
end

-- Active Targets and Active Items docked right under mUI's tracker (side by side), so they belong to
-- it instead of standing anywhere. They hold secure buttons: anchored out of combat only, never
-- re-parented or resized. Re-docked whenever one shows, hides or the tracker moves.
-- RestedXP's Active Targets / Active Items windows stay invisible and unclickable: their contents go
-- into mUI's own quest item bar left of the tracker (Quests/Tracker.lua, ns.TrackerGuide.BarItems),
-- same buttons as quest items. Their secure buttons are only made unclickable, out of combat.
-- RestedXP sets both windows back to alpha 1 on every update (UpdateTargetFrame, UpdateItemFrame):
-- this runs after each of them (hooks at login). Alpha also in combat, the mouse only out of combat.
local function DockFrames()
    local addon = RXP()
    if not (addon and Enabled()) then return end
    local targets = addon.targeting and addon.targeting.activeTargetWindow and addon.targeting.activeTargetWindow.frame
    local items = addon.activeItemWindow and addon.activeItemWindow.frame
    for _, frame in ipairs({ targets, items }) do
        if frame then frame:SetAlpha(0) end
    end
    if InCombatLockdown() then return ns.AfterCombat(function() DockFrames() end) end
    for _, frame in ipairs({ targets, items }) do
        if frame then
            frame:EnableMouse(false)
            for _, child in ipairs({ frame:GetChildren() }) do
                if child:GetObjectType() == "Button" then child:EnableMouse(false) end
            end
        end
    end
end

-- What RestedXP's buttons do right now, read from them (reading attributes taints nothing):
-- items first, then targets. Each: icon, the secure action (item / spell / macro) and a tooltip.
BarItems = function()
    local addon = RXP()
    if not addon then return {} end
    local list = {}
    local itemWindow = addon.activeItemWindow
    for _, button in ipairs(itemWindow and itemWindow.buttonList or {}) do
        if button:IsShown() and button.icon then
            local kind = button:GetAttribute("type1") or "item"
            list[#list + 1] = { texture = button.icon:GetTexture(), itemID = button.itemId, rxpName = button.name,
                action = kind, value = kind == "macro" and button:GetAttribute("macrotext") or button:GetAttribute(kind) }
        end
    end
    local targetWindow = addon.targeting and addon.targeting.activeTargetWindow
    for _, key in ipairs({ "enemyTargetButtons", "friendlyTargetButtons" }) do
        for _, button in ipairs(targetWindow and targetWindow[key] or {}) do
            local macro = button:IsShown() and button:GetAttribute("macrotext")
            if macro and button.targetData then
                local icon = button.placeholder or button.icon
                list[#list + 1] = { texture = icon and icon:GetTexture(), rxpName = button.targetData.name,
                    rxpTarget = button.targetData.kind, action = "macro", value = macro }
            end
        end
    end
    return list
end

DockLater = function() ns.After("Timer RestedXP.lua:1086", 0, function() pcall(DockFrames) end) end

local function HookDock(frame)
    if not frame or frame.muiDockHooked then return end
    frame.muiDockHooked = true
    ns.HookScript(frame, "OnShow", "OnShow RestedXP.lua:1091", function() ns.After("Timer RestedXP.lua:1091", 0, DockFrames) end)
    ns.HookScript(frame, "OnHide", "OnHide RestedXP.lua:1092", function() ns.After("Timer RestedXP.lua:1092", 0, DockFrames) end)
end

local function SetupDock()
    local addon = RXP()
    if not addon then return end
    local targets = addon.targeting and addon.targeting.activeTargetWindow
    HookDock(targets and targets.frame)
    HookDock(addon.activeItemWindow and addon.activeItemWindow.frame)
    DockFrames()
end

-- Keep RestedXP's window invisible while the tab exists; refresh the tracker on RestedXP's changes
local function Apply()
    HideWindow(Enabled() and (Ready() or NeedsPick())) -- (no guide: its list is behind the tab's button)
    ApplyCenter()
    if ns.RefreshTracker then ns.RefreshTracker() end
    pcall(SetupDock)
    pcall(SetupRoute) -- the map canvas exists once mUI's map was opened
    pcall(DrawRoute)
end
ns.ApplyRestedXP = Apply -- settings switch

local listener = {}
-- RestedXP settings that break the guide tab (checked in RestedXP's code, 06.12.2026), turned off again
-- while the tab is on, with one chat line each:
--   hideGuideWindow: RestedXP stops completing steps while its window is "hidden" (addon.isHidden), so the
--     tab would stand still. mUI already makes the window invisible itself.
--   disableArrow: RestedXP stops updating the arrow, so the tab's direction line would freeze.
--   disableItemWindow: RestedXP stops filling its item buttons, so mUI's item bar would stay empty.
local GUARDED = {
    { key = "hideGuideWindow", label = L["Hide Window"] },
    { key = "disableArrow", label = L["Hide waypoint arrow"], apply = "UpdateArrowData" },
    { key = "disableItemWindow", label = L["Hide Active Item window"], apply = "UpdateItemFrame" },
}
local guarding = false
local function GuardSettings()
    local addon = RXP()
    local profile = addon and addon.settings and addon.settings.profile
    if guarding or not (profile and Enabled()) then return end
    guarding = true
    for _, entry in ipairs(GUARDED) do
        if profile[entry.key] then
            profile[entry.key] = false
            if entry.key == "hideGuideWindow" and addon.RXPFrame then
                addon.isHidden = not profile.showEnabled
                addon.RXPFrame:SetShown(not addon.isHidden) -- stays invisible: HideWindow keeps alpha 0
            elseif entry.apply and type(addon[entry.apply]) == "function" then
                pcall(addon[entry.apply])
            end
            ns.Print(L["RestedXP's \"%s\" doesn't work with mUI's guide tab and was turned off again."]:format(entry.label))
        end
    end
    guarding = false
end

ns:On("PLAYER_LOGIN", "RestedXP.lua:1148", function()
    local ace = LibStub and LibStub("AceEvent-3.0", true)
    if ace then
        ace:Embed(listener)
        for _, message in ipairs({ "RXP_STEP_ACTIVATED", "RXP_STEP_DEACTIVATED", "RXP_STEP_COMPLETE",
            "RXP_OBJECTIVE_COMPLETE", "RXPGuidesV2_UpdateActiveSteps", "RXPGuidesV2_GuideStepsChanged" }) do
            listener:RegisterMessage(message, function() ns.After("Timer RestedXP.lua:1154", 0, Apply) end)
        end
    end
    -- text-only changes (objective counts) reach RestedXP's window through UpdateText
    ns.After("Timer RestedXP.lua:1158", 1, function()
        local addon = RXP()
        local frame = addon and addon.RXPFrame and addon.RXPFrame.CurrentStepFrame
        if frame and type(frame.UpdateText) == "function" then
            ns.Hook("Hook RestedXP.lua:1162", frame, "UpdateText", function()
                if ns.RefreshTracker then ns.RefreshTracker() end
            end)
        end
        -- RestedXP options that break the tab: off again right away (their switches call these), and a
        -- slow check for the window switch
        GuardSettings()
        if addon and type(addon.UpdateArrowData) == "function" then ns.Hook("Hook RestedXP.lua:1169", addon, "UpdateArrowData", GuardSettings) end
        if addon and type(addon.LoadGuideTable) == "function" then
            ns.Hook("Hook RestedXP.lua:LoadGuideTable", addon, "LoadGuideTable", function() ns.After("Timer RestedXP.lua:LoadGuideTable", 0, Apply) end)
        end
        if addon and type(addon.UpdateItemFrame) == "function" then ns.Hook("Hook RestedXP.lua:1173", addon, "UpdateItemFrame", GuardSettings) end
        ns.NewTicker("Timer RestedXP.lua:1174", 2, GuardSettings)
        -- items or targets changed: mUI's item bar follows
        if addon and type(addon.UpdateItemFrame) == "function" then
            ns.Hook("Hook RestedXP.lua:1177", addon, "UpdateItemFrame", function()
                pcall(DockFrames) -- RestedXP made the window visible again
                if ns.RefreshTracker then ns.RefreshTracker() end
            end)
        end
        if addon and addon.targeting and type(addon.targeting.UpdateTargetFrame) == "function" then
            ns.Hook("Hook RestedXP.lua:1183", addon.targeting, "UpdateTargetFrame", function()
                pcall(DockFrames) -- RestedXP made the window visible again
                if ns.RefreshTracker then ns.RefreshTracker() end
            end)
        end
        -- new timer bars: invisible too while the tab is on, and shown in the tab
        if addon and type(addon.StartTimer) == "function" then
            ns.Hook("Hook RestedXP.lua:1190", addon, "StartTimer", function()
                if hidden then FadeBars(true) end
                if ns.RefreshTracker then ns.RefreshTracker() end
            end)
        end
        local candy = LibStub and LibStub("LibCandyBar-3.0", true)
        if candy and candy.RegisterCallback then
            candy.RegisterCallback(listener, "LibCandyBar_Stop", function(_, bar)
                if fadedBars[bar] then bar:SetAlpha(1) fadedBars[bar] = nil end
                if ns.RefreshTracker then ns.After("Timer RestedXP.lua:1199", 0, ns.RefreshTracker) end
            end)
        end
        -- mUI's map canvas is built the first time the map opens: hook it then
        if ns.AttachHBDPins then
            ns.Hook("Hook RestedXP.lua:1204", ns, "AttachHBDPins", function() pcall(SetupRoute) ns.After("Timer RestedXP.lua:1204", 0, function() pcall(DrawRoute) end) end)
        end
        pcall(SetupPause)
        Apply()
        if Paused() and type(addon.UpdateMap) == "function" then pcall(addon.UpdateMap, true) end
        if ns.db.rxpSkin ~= false then
            pcall(SetupPins)
            if addon and addon.UpdateMap then pcall(addon.UpdateMap, true) end -- redraw: icons get the look now
            pcall(SkinMiniWindows)
            -- the windows may be created later: skin them then
            local targeting = addon and addon.targeting
            if targeting and type(targeting.CreateTargetFrame) == "function" then
                ns.Hook("Hook RestedXP.lua:1216", targeting, "CreateTargetFrame", function() pcall(SkinMiniWindows) pcall(SetupDock) end)
            end
            if addon and type(addon.CreateActiveItemFrame) == "function" then
                ns.Hook("Hook RestedXP.lua:1219", addon, "CreateActiveItemFrame", function() pcall(SkinMiniWindows) pcall(SetupDock) end)
            end
        end
    end)
end)
