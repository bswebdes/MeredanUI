-- Settings page "Developer tools" and the report window (module mUI Dev). The page is a PAGES entry
-- of the base (Config/Options.lua, key "dev", module "Dev") that calls ns.BuildDevPage.
--
--   Record                      | [Lua errors 3] [Blocked actions 1] [Stutters 12]
--   [x] Lua errors       3 new  | +------------------------------------------+
--   [x] Blocked actions  1 new  | | 13:42  message ...                  1x   |
--   [x] Stutters                | |        file:line · zone                  |
--   Recording since 13:26       | | ...                                       |
--   ---------------------------  | +------------------------------------------+
--   [ Copy report ] [Clear log] |
local ns = MeredanUI_NS
if not (ns and ns.ModuleLoaded and ns.Dev) then return end
local L, Dev = ns.L, ns.Dev

local LEFT_W, GAP, ROW_H, ROW_GAP = 250, 24, 42, 2
local PAGE_H = 470 -- fits the window's area view (no tabs: content 522 px, 486 with the reload bar)
local KINDS = {
    { key = "errors", label = L["Lua errors"] },
    { key = "blocked", label = L["Blocked actions"] },
    { key = "stutters", label = L["Stutters"] },
}

-- shorter paths: every addon file starts with Interface/AddOns/
local function Short(text) return (text or ""):gsub("Interface/AddOns/", ""):gsub("Interface\\AddOns\\", "") end
local function When(t)
    if not t then return "" end
    return date("%d.%m.", t) == date("%d.%m.") and date("%H:%M", t) or date("%d.%m.", t)
end
-- first line of the stack that points into an addon file (not the C side)
local function Origin(stack)
    for line in (stack or ""):gmatch("[^\n]+") do
        local file = line:match("%[([^%]]+%.lua)%]:(%d+)")
        if file then return Short(file) .. ":" .. line:match("%]:(%d+)") end
    end
    return ""
end

-- one list entry -> what a row shows
local function RowOf(kind, entry)
    if kind == "stutters" then
        local time, rest = entry:match("^(%d+:%d+):%d+%s+(.*)$")
        if not time then return nil end
        if rest:find("^%-%- login") then
            return { time = time, title = L["Login / reload"], count = "", detail = "", muted = true, full = entry }
        end
        local ms = rest:match("^frame (%d+) ms") or "?"
        local where = rest:match("addons [%d.?]+ ms · ([^·]+)") or ""
        local top = rest:match("top: ([^,·]+)") or ""
        local events = rest:match("mUI events: (.*)$")
        return { time = time, title = ("%s ms · %s"):format(ms, strtrim(top)), count = strtrim(where),
            detail = events and ("mUI events: " .. events) or (rest:match("top: (.-)$") or ""),
            full = entry, loading = tonumber(ms) and tonumber(ms) >= 2000 }
    end
    local origin = Origin(entry.stack)
    local message = Short(entry.msg):match("^[^\n]+") or ""
    return { time = When(entry.time), title = message, count = (entry.count or 1) .. "×",
        detail = strtrim((origin ~= "" and (origin .. " · ") or "") .. (entry.where or "")), entry = entry,
        warn = kind == "blocked" or message:find("^LUA_WARNING") }
end

-- Report -------------------------------------------------------------------------------------
local function AddonList()
    local out = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and C_AddOns.IsAddOnLoaded(i) and not name:find("^MeredanUI") then
            local version = C_AddOns.GetAddOnMetadata(name, "Version")
            out[#out + 1] = version and version ~= "" and (name .. " " .. version) or name
        end
    end
    return table.concat(out, " · ")
end

local function ModuleCount()
    local n = 0
    for _, m in ipairs(ns.MODULE_AREAS or {}) do if ns.ModuleLoaded(m[1]) then n = n + 1 end end
    return n
end

-- installed plugins with version and the API version they asked for (bug reports from plugin users)
local function Plugins()
    local parts = {}
    for _, p in ipairs(ns.PluginList and ns.PluginList() or {}) do
        parts[#parts + 1] = ("%s %s%s"):format(p.name, p.version or "", p.apiVersion and (" (API " .. p.apiVersion .. ")") or "")
    end
    return #parts > 0 and table.concat(parts, ", ") or "none"
end

function Dev.Report(parts)
    local version, _, _, interface = GetBuildInfo()
    local layout = ns.CurrentLayout and ns.CurrentLayout()
    local tier = ns.ProfileTier and ns.ProfileTier() or ""
    local lines = {
        "### mUI report",
        ("mUI %s (modules %d) · WoW %s (%s) · %s"):format(ns.VERSION or "?", ModuleCount(), version, interface, GetLocale()),
        ("Profile: %s · Layout: %s · Tier: %s"):format(tostring(ns.char and ns.char.profile or "?"),
            tostring(layout and layout.name or "?"), tostring(tier)),
        ("Plugin API %s · Plugins: %s"):format(MeredanUI_API and MeredanUI_API.VERSION or "?", Plugins()),
        ("Taken: %s · recording since %s"):format(date("%Y-%m-%d %H:%M"), Dev.Since() and date("%Y-%m-%d %H:%M", Dev.Since()) or "?"),
    }
    local function Entries(title, list)
        lines[#lines + 1] = ""
        lines[#lines + 1] = ("## %s (%d)"):format(title, #list)
        for i = #list, 1, -1 do
            local e = list[i]
            lines[#lines + 1] = ("[%s×] %s  (%s, %s)"):format(tostring(e.count or 1), Short(e.msg), tostring(e.where or ""),
                type(e.time) == "number" and date("%H:%M", e.time) or "?")
            local n = 0
            for line in Short(e.stack):gmatch("[^\n]+") do
                n = n + 1
                if n > 8 then break end
                lines[#lines + 1] = "  " .. line
            end
        end
    end
    if parts.errors then Entries("Lua errors", Dev.List("errors")) end
    if parts.blocked then Entries("Blocked actions", Dev.List("blocked")) end
    if parts.stutters and Dev.StutterSummary then
        local total, byAddons, byGame, slowest, where = Dev.StutterSummary()
        lines[#lines + 1] = ""
        lines[#lines + 1] = "## Stutters"
        lines[#lines + 1] = ("%d recorded · %d by addons · %d by the game · slowest %d ms (%s)"):format(total, byAddons, byGame, slowest, where)
        local shown, list = 0, Dev.Stutters()
        for i = #list, 1, -1 do
            local ms, addons = list[i]:match("frame (%d+) ms · game [%d.?]+ ms · addons ([%d.?]+) ms")
            if ms and tonumber(addons) and tonumber(addons) >= tonumber(ms) / 2 then
                lines[#lines + 1] = "  " .. list[i]
                shown = shown + 1
                if shown >= 15 then break end
            end
        end
    end
    if parts.addons then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "## Other addons"
        lines[#lines + 1] = AddonList()
    end
    return table.concat(lines, "\n")
end

local reportWindow
local function ReportWindow()
    if reportWindow then return reportWindow end
    local UI = ns.UI
    local w = CreateFrame("Frame", "MeredanUIDevReport", UIParent)
    w:SetSize(680, 520)
    w:SetPoint("CENTER", 0, 40)
    w:SetFrameStrata("FULLSCREEN_DIALOG")
    w:SetClampedToScreen(true)
    w:EnableMouse(true)
    w:SetMovable(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", w.StartMoving)
    w:SetScript("OnDragStop", w.StopMovingOrSizing)
    UI.Box(w, ns.RuneBackground(0.98), true)
    ns.RuneFrame(w)
    tinsert(UISpecialFrames, "MeredanUIDevReport")

    local title = UI.Heading(w, 15, "LEFT")
    title:SetPoint("TOPLEFT", 20, -18)
    title:SetText(L["mUI report"])
    local hint = UI.Text(w, 11, "LEFT", UI.MUTED)
    hint:SetPoint("LEFT", title, "RIGHT", 12, 0)
    hint:SetText(L["selected · press Ctrl+C"])
    local close = UI.IconButton(w, "Close", function() w:Hide() end, 24)
    close:SetPoint("TOPRIGHT", -12, -12)

    local parts = { errors = true, blocked = true, stutters = true, addons = true }
    local box, scroll -- below
    local function Fill()
        -- never an empty box (BUG-015): an error while building the report is shown in its place
        local ok, text = pcall(Dev.Report, parts)
        if not ok then text = "### mUI report\nThe report could not be built:\n" .. tostring(text) end
        -- a lone "|" starts an escape code in an edit box and can hide the whole text
        w.text = tostring(text):gsub("|", "||")
        -- like the chat's copy window (which works): width from the window, no letter limit, text,
        -- focus, select all; the text height is only known a frame later
        box:SetWidth(w:GetWidth() - 72)
        box:SetMaxLetters(0)
        box:SetText(w.text)
        box:SetFocus()
        box:HighlightText()
        ns.After("Timer Page.lua:report", 0, function()
            scroll:SetContentHeight(box:GetHeight())
            scroll:SetVerticalScroll(0)
        end)
    end
    local checks = {
        { "errors", L["Lua errors"] }, { "blocked", L["Blocked actions"] },
        { "stutters", L["Stutters"] }, { "addons", L["Addon list"] },
    }
    local prev
    w.checks = {}
    for _, c in ipairs(checks) do
        local check = UI.LabelCheck(w, c[2], function(_, on) parts[c[1]] = on Fill() end)
        check:SetChecked(true)
        if prev then check:SetPoint("LEFT", prev, "RIGHT", 22, 0) else check:SetPoint("TOPLEFT", 20, -50) end
        check.kind = c[1]
        w.checks[#w.checks + 1] = check
        prev = check
    end

    local inset = CreateFrame("Frame", nil, w)
    inset:SetPoint("TOPLEFT", 20, -80)
    inset:SetPoint("BOTTOMRIGHT", -20, 56)
    UI.Inset(inset)
    scroll = UI.ScrollArea(inset)
    scroll:SetPoint("TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", -22, 8)
    box = CreateFrame("EditBox", nil, scroll.child)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFont(ns.STYLE.font, ns.FontPx(11), "")
    box:SetTextColor(unpack(UI.TEXT))
    box:SetPoint("TOPLEFT")
    box:SetWidth(680 - 40 - 32)
    box:SetScript("OnEscapePressed", function() w:Hide() end)
    -- Resizing the scroll area while the game lays out the text leaves the box blank: fit it one
    -- frame later (GitHub #228)
    local waiting
    local function FitSoon()
        if waiting then return end
        waiting = true
        ns.After("Timer Page.lua:fit", 0, function()
            waiting = false
            scroll:SetContentHeight(box:GetHeight())
        end)
    end
    -- read only: typing puts the report back (and selects it again)
    box:SetScript("OnTextChanged", function(self, user)
        if user then self:SetText(w.text or "") self:HighlightText() end
        FitSoon()
    end)
    box:SetScript("OnSizeChanged", FitSoon)
    inset:EnableMouse(true)
    inset:SetScript("OnMouseDown", function() box:SetFocus() box:HighlightText() end)

    local foot = UI.Text(w, 11, "LEFT", UI.MUTED)
    foot:SetPoint("BOTTOMLEFT", 20, 22)
    foot:SetText(L["Paste it into a GitHub issue or on Discord."])
    local done = UI.Button(w, L["Close"], function() w:Hide() end, 110)
    done:SetPoint("BOTTOMRIGHT", -20, 16)

    w:SetScript("OnShow", Fill)
    w:Hide()
    reportWindow = w
    return w
end
function Dev.ShowReport()
    -- the chat's copy window shows long texts reliably: the report goes there when the chat module
    -- is on (BUG-015: the own report box stayed empty)
    if ns.ShowCopyWindow then
        local ok, text = pcall(Dev.Report, { errors = true, blocked = true, stutters = true, addons = true })
        if not ok then text = "### mUI report\nThe report could not be built:\n" .. tostring(text) end
        ns.ShowCopyWindow(L["mUI report"], (tostring(text):gsub("|", "||")))
        return
    end
    local w = ReportWindow()
    if w:IsShown() then w:Hide() end
    w:Show()
end

-- Page ---------------------------------------------------------------------------------------
function ns.BuildDevPage(page)
    local UI = ns.UI
    local box = page:Row(PAGE_H)
    box.muiWide = true
    local left = CreateFrame("Frame", nil, box)
    left:SetPoint("TOPLEFT")
    left:SetSize(LEFT_W, PAGE_H)
    local right = CreateFrame("Frame", nil, box)
    right:SetPoint("TOPLEFT", LEFT_W + GAP, 0)
    right:SetPoint("BOTTOMRIGHT")

    local Update -- below
    local heading = UI.Heading(left, 13, "LEFT")
    heading:SetPoint("TOPLEFT")
    heading:SetText(L["Record"])
    local toggles = {}
    for i, kind in ipairs(KINDS) do
        local check = UI.LabelCheck(left, kind.label, function(_, on) Dev.SetRecording(kind.key, on) end)
        check:SetPoint("TOPLEFT", 0, -26 - (i - 1) * 26)
        check.count = UI.Text(left, 11, "RIGHT", UI.MUTED)
        check.count:SetPoint("RIGHT", left, "RIGHT", 0, 0)
        check.count:SetPoint("TOP", check, "TOP", 0, -4)
        check.kind = kind.key
        toggles[i] = check
    end
    local since = UI.Text(left, 11, "LEFT", UI.MUTED)
    since:SetPoint("TOPLEFT", 0, -26 - 3 * 26 - 6)
    since:SetPoint("RIGHT")
    since:SetWordWrap(true)
    local divider = UI.Divider(left)
    -- below the "since" line, which may wrap into two lines in longer languages
    divider:SetPoint("TOPLEFT", since, "BOTTOMLEFT", 0, -8)
    divider:SetPoint("RIGHT", left, "RIGHT")
    local copy = UI.Button(left, L["Copy report"], function() Dev.ShowReport() end, LEFT_W)
    copy:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -10)
    local clear = UI.Button(left, L["Clear log"], function()
        if UI.Confirm then
            UI.Confirm(L["Clear the whole log (errors and stutters)?"], L["Clear log"], function() Dev.Clear() end)
        else
            Dev.Clear()
        end
    end, LEFT_W)
    clear:SetPoint("TOPLEFT", copy, "BOTTOMLEFT", 0, -8)
    local source = UI.Text(left, 11, "LEFT", UI.MUTED)
    source:SetPoint("TOPLEFT", clear, "BOTTOMLEFT", 0, -12)
    source:SetPoint("RIGHT")
    source:SetWordWrap(true)

    -- right: a tab per kind, the list below (newest first)
    local current = "errors"
    local tabs = {}
    for i, kind in ipairs(KINDS) do
        local tab = UI.Tab(right, kind.label, function() current = kind.key Update(true) end, { count = true })
        if i == 1 then tab:SetPoint("TOPLEFT") else tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", 4, 0) end
        tab.kind = kind.key
        tabs[i] = tab
    end
    UI.TabBaseline(right, tabs[1], 0)
    local list = CreateFrame("Frame", nil, right)
    list:SetPoint("TOPLEFT", 0, -36)
    list:SetPoint("BOTTOMRIGHT")
    UI.Inset(list)
    local empty = UI.Text(list, 12, "CENTER", UI.MUTED)
    empty:SetPoint("CENTER")
    local VISIBLE = math.floor((PAGE_H - 36 - 12) / (ROW_H + ROW_GAP))
    local rows, offset, shown = {}, 0, {}
    local function ShowTooltip(row)
        local data = row.data
        if not data then return end
        GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
        if data.entry then
            GameTooltip:AddLine(Short(data.entry.msg), 1, 0.82, 0.5, true)
            local n = 0
            for line in Short(data.entry.stack):gmatch("[^\n]+") do
                n = n + 1
                if n > 10 then break end
                GameTooltip:AddLine(line, 0.75, 0.75, 0.75, true)
            end
        else
            GameTooltip:AddLine(data.full or "", 0.9, 0.9, 0.9, true)
        end
        GameTooltip:Show()
    end
    for i = 1, VISIBLE do
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * (ROW_H + ROW_GAP))
        row:SetPoint("RIGHT", -6, 0)
        row.bg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.bg:SetAllPoints()
        row.time = UI.Text(row, 11, "LEFT", UI.MUTED)
        row.time:SetPoint("TOPLEFT", 10, -7)
        row.time:SetWidth(42)
        row.count = UI.Text(row, 11, "RIGHT", UI.MUTED)
        row.count:SetPoint("TOPRIGHT", -10, -7)
        row.title = UI.Text(row, 12, "LEFT")
        row.title:SetPoint("TOPLEFT", row.time, "TOPRIGHT", 8, 1)
        row.title:SetPoint("RIGHT", row.count, "LEFT", -10, 0)
        row.title:SetWordWrap(false)
        row.detail = UI.Text(row, 11, "LEFT", UI.MUTED)
        row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -5)
        row.detail:SetPoint("RIGHT", -10, 0)
        row.detail:SetWordWrap(false)
        row:SetScript("OnEnter", ShowTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = row
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, math.min(offset - delta * 3, #shown - VISIBLE))
        Update()
    end)

    local function Entries(kind)
        local out = {}
        local from = kind == "stutters" and Dev.Stutters and Dev.Stutters() or Dev.List(kind)
        for i = #from, 1, -1 do
            local row = RowOf(kind, from[i])
            if row then out[#out + 1] = row end
        end
        return out
    end

    Update = function(resetScroll)
        if resetScroll then offset = 0 end
        for i, check in ipairs(toggles) do
            check:SetChecked(Dev.Recording(check.kind))
            local n = 0
            if check.kind ~= "stutters" then
                for _, e in ipairs(Dev.List(check.kind)) do if e.time > (ns.root.devLog and ns.root.devLog.seenShown or 0) then n = n + 1 end end
            end
            check.count:SetText(n > 0 and L["%d new"]:format(n) or "")
            local tab = tabs[i]
            local total = check.kind == "stutters" and (Dev.StutterSummary and select(1, Dev.StutterSummary()) or 0) or #Dev.List(check.kind)
            tab.count:SetText(total)
            tab:SetActive(tab.kind == current)
        end
        since:SetText(Dev.Since() and L["Recording since %s · kept between sessions"]:format(When(Dev.Since())) or "")
        source:SetText(Dev.usesBugGrabber and L["BugGrabber found: its errors are read in too."] or "")
        shown = Entries(current)
        offset = math.max(0, math.min(offset, #shown - VISIBLE))
        for i, row in ipairs(rows) do
            local data = shown[offset + i]
            row.data = data
            row:SetShown(data ~= nil)
            if data then
                row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0.055)
                row.time:SetText(data.time)
                row.title:SetText(data.title)
                row.count:SetText(data.count)
                row.detail:SetText(data.detail)
                if data.muted or data.loading then row.title:SetTextColor(unpack(UI.MUTED))
                elseif data.warn then row.title:SetTextColor(0.94, 0.78, 0.45)
                elseif data.entry then row.title:SetTextColor(1, 0.6, 0.54)
                else row.title:SetTextColor(unpack(UI.TEXT)) end
            end
        end
        empty:SetText(#shown == 0 and L["Nothing recorded yet."] or "")
    end

    -- "new" stays marked while the page is open; looking at it counts as seen for the start page
    page:HookScript("OnShow", function()
        if ns.root.devLog then ns.root.devLog.seenShown = ns.root.devLog.seen end
        Dev.MarkSeen()
        Update(true)
    end)
    Dev.OnChange(function() if page:IsVisible() then Update() end end)
    Update(true)
end
