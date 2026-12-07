-- Frame drop recorder (module mUI Dev, off by default). While the module is on it records:
--   - every frame that took longer than THRESHOLD ms: how long, how much of it the whole game spent
--     (Blizzard's profiler, application metric: includes rendering, loading, the UI) against all addons
--     together, the five addons with the most time in that frame, mUI's own event handlers and probed
--     parts (map layers, tracker, every timer and OnUpdate script by file:line) that ran in it, and
--     where you were;
--   - one line per minute: frames per second, number of drops, the slowest frame, the busiest addons;
--   - a table of every loaded addon (average, peak, frames over 50/100 ms) when asked or at logout.
-- Everything lives in MeredanUIDB.devPerf (survives reload and logout). /mui dev prints a summary,
-- /mui dev clear starts over.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep
ns.RegisterModule("Dev") -- module MeredanUI_Dev
local L = ns.L

local THRESHOLD = 50 -- ms: a frame this long is a visible stutter (20 fps)
local MAX_HITCHES, MAX_MINUTES = 400, 240
local Profiler = C_AddOnProfiler
local Metric = Enum.AddOnProfilerMetric

-- any value from the game may be secret in combat: show "?" instead of touching it
local function Round(value)
    if issecretvalue and issecretvalue(value) then return "?" end
    return math.floor((value or 0) * 10 + 0.5) / 10
end

local data
local minute = { frames = 0, time = 0, drops = 0, worst = 0, started = 0, garbage = 0 }
-- mUI's own event handlers in this frame (Core.lua's dispatcher reports each one): the profiler books
-- them all on the base addon, so this says which part of mUI it was. One table, wiped every frame.
-- two sets each, this frame's and the one before (swapped every frame): the profiler's numbers are
-- for the last finished frame, which may be either set
local frameEvents, prevEvents = {}, {}
-- garbage per named part over the minute (kb > 0 only; nested parts count in their parent too)
local minuteGarbage = {}
local function AddGarbage(name, kb)
    if kb and kb > 0 then minuteGarbage[name] = (minuteGarbage[name] or 0) + kb end
end
local function EventSink(event, ms, kb)
    frameEvents[event] = (frameEvents[event] or 0) + ms
    AddGarbage(event, kb)
end
-- the same for mUI's probes (ns.PerfProbe): map layers and map events, tracker, nameplates and more.
-- Probes nest (a map event contains the layer it refreshes), so the numbers overlap.
local frameParts, prevParts = {}, {}
local function ProbeSink(name, ms, kb)
    frameParts[name] = (frameParts[name] or 0) + ms
    AddGarbage(name, kb)
end
local merged = {}
local function TopOf(store, prev, count)
    wipe(merged)
    for name, ms in pairs(prev) do merged[name] = ms end
    for name, ms in pairs(store) do merged[name] = (merged[name] or 0) + ms end
    local list = {}
    for event, ms in pairs(merged) do
        if ms >= 1 then list[#list + 1] = { event, ms } end
    end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local out = {}
    for i = 1, math.min(count or 5, #list) do out[i] = list[i][1] .. " " .. Round(list[i][2]) end
    return table.concat(out, ", ")
end

local function Push(list, entry, max)
    list[#list + 1] = entry
    if #list > max then table.remove(list, 1) end
end

local function Top(metric, count)
    local ok, results = pcall(Profiler.GetTopKAddOnsForMetric, metric, count)
    local out = {}
    if ok and type(results) == "table" then
        for _, result in ipairs(results) do
            local v = result.metricValue
            if result.addOnName and not (issecretvalue and issecretvalue(v)) and (v or 0) > 0 then
                out[#out + 1] = result.addOnName .. " " .. Round(result.metricValue)
            end
        end
    end
    return table.concat(out, ", ")
end

local function Where()
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local inInstance, kind = IsInInstance()
    local bits = { zone }
    if inInstance then bits[#bits + 1] = kind end
    if InCombatLockdown() then bits[#bits + 1] = "combat" end
    -- the speed is a secret value in combat (Midnight API): never compare it there
    local speed = GetUnitSpeed("player")
    if not (issecretvalue and issecretvalue(speed)) and (speed or 0) > 0 then bits[#bits + 1] = "moving" end
    local muiMap = ns.ModuleLoaded("Map") and _G.MeredanUIMapCanvas -- mUI's map (Map module)
    if (muiMap and muiMap:IsVisible()) or (WorldMapFrame and WorldMapFrame:IsVisible()) then bits[#bits + 1] = "map open" end
    return table.concat(bits, " · ")
end

local function OnFrame(_, elapsed)
    if not ns.Dev.Recording("stutters") then return end
    local ms = elapsed * 1000
    -- every frame: named mUI time and garbage (Perf.lua); takes this frame's numbers off the counters
    local frameSample = ns.PerfSample and ns.PerfSample(elapsed)
    if frameSample then minute.garbage = minute.garbage + frameSample.made end
    minute.frames = minute.frames + 1
    minute.time = minute.time + elapsed
    if ms > minute.worst then minute.worst = ms end
    if ms >= THRESHOLD then
        minute.drops = minute.drops + 1
        -- a recorder must never throw: one bad value would end up in the error log it is meant to fill
        local ok, line = pcall(function()
            local game = Profiler.GetApplicationMetric(Metric.LastTime)
            local addons = Profiler.GetOverallMetric(Metric.LastTime)
            -- long frames (map open, loading) list more parts: the top 5 hid the steps under the big wrappers
            local many = ms >= 300 and 15 or 5
            local events, parts = TopOf(frameEvents, prevEvents), TopOf(frameParts, prevParts, many)
            -- coverage: mUI's whole time (profiler) against what the probes named; the rest needs a new probe
            local cover = ""
            if frameSample and ns.PerfMuiTime then
                local mui = ns.PerfMuiTime()
                if mui >= 1 then
                    local named = frameSample.covered + frameSample.coveredPrev
                    cover = (" · mUI %s ms, unnamed %s ms"):format(Round(mui), Round(math.max(mui - named, 0)))
                end
                if frameSample.freed >= 256 then cover = cover .. (" · GC freed %d KB"):format(frameSample.freed) end
            end
            return ("%s  frame %d ms · game %s ms · addons %s ms · %s · top: %s%s%s%s"):format(date("%H:%M:%S"),
                math.floor(ms + 0.5), Round(game), Round(addons), Where(), Top(Metric.LastTime, 5), cover,
                events ~= "" and (" · mUI events: " .. events) or "", parts ~= "" and (" · mUI parts: " .. parts) or "")
        end)
        Push(data.hitches, ok and line or (date("%H:%M:%S") .. ("  frame %d ms · (details unreadable)"):format(math.floor(ms + 0.5))), MAX_HITCHES)
    end
    frameEvents, prevEvents = prevEvents, frameEvents
    frameParts, prevParts = prevParts, frameParts
    wipe(frameEvents)
    wipe(frameParts)
    if minute.time >= 60 then
        -- who made the garbage: the five named parts with the most
        local makers = {}
        for name, kb in pairs(minuteGarbage) do makers[#makers + 1] = { name, kb } end
        table.sort(makers, function(a, b) return a[2] > b[2] end)
        local top = {}
        for i = 1, math.min(5, #makers) do top[i] = makers[i][1] .. " " .. math.floor(makers[i][2]) end
        wipe(minuteGarbage)
        Push(data.minutes, ("%s  %d fps · %d drops · slowest %d ms · garbage %d KB (all addons) · garbage by mUI: %s · busiest: %s"):format(date("%H:%M"),
            math.floor(minute.frames / minute.time + 0.5), minute.drops, math.floor(minute.worst + 0.5),
            math.floor(minute.garbage + 0.5), table.concat(top, ", "), Top(Metric.RecentAverageTime, 3)), MAX_MINUTES)
        minute.frames, minute.time, minute.drops, minute.worst, minute.garbage = 0, 0, 0, 0, 0
    end
end

-- every loaded addon since the game started: average ms per frame, peak, frames over 50 and 100 ms
local function SessionTable()
    local rows = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and C_AddOns.IsAddOnLoaded(i) then
            local ok, avg = pcall(Profiler.GetAddOnMetric, name, Metric.SessionAverageTime)
            if ok then
                rows[#rows + 1] = {
                    name = name, avg = avg or 0,
                    peak = Profiler.GetAddOnMetric(name, Metric.PeakTime) or 0,
                    over50 = Profiler.GetAddOnMetric(name, Metric.CountTimeOver50Ms) or 0,
                    over100 = Profiler.GetAddOnMetric(name, Metric.CountTimeOver100Ms) or 0,
                }
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.over50 ~= b.over50 then return a.over50 > b.over50 end
        return a.avg > b.avg
    end)
    local lines = {}
    for _, row in ipairs(rows) do
        lines[#lines + 1] = ("%s  avg %.3f ms · peak %s ms · >50 ms %d · >100 ms %d"):format(row.name, row.avg,
            Round(row.peak), row.over50, row.over100)
    end
    data.session = { taken = date("%Y-%m-%d %H:%M:%S"), lines = lines,
        game = ("avg %.2f ms · peak %s ms · >50 ms %d"):format(Profiler.GetApplicationMetric(Metric.SessionAverageTime) or 0,
            Round(Profiler.GetApplicationMetric(Metric.PeakTime)), Profiler.GetApplicationMetric(Metric.CountTimeOver50Ms) or 0) }
    return data.session
end

local function Report()
    local session = SessionTable()
    ns.Print(L["Frame drops since %s: %d recorded (last ones below). Whole game: %s"], data.started, #data.hitches, session.game)
    for i = math.max(#data.hitches - 4, 1), #data.hitches do print("   " .. data.hitches[i]) end
    print("   " .. L["Addons with the most slow frames:"])
    for i = 1, math.min(5, #session.lines) do print("   " .. session.lines[i]) end
    ns.Print(L["Everything is saved in MeredanUIDB.devPerf after /reload or logout."])
end

local function Reset()
    ns.root.devPerf = { started = date("%Y-%m-%d %H:%M:%S"), hitches = {}, minutes = {} }
    data = ns.root.devPerf
end

-- for the settings page and the report (Dev/Page.lua)
ns.Dev.ClearStutters = Reset
function ns.Dev.Stutters() return data and data.hitches or {} end
-- recorded stutters split by cause: addons took at least half the frame, or the game itself (addons < 5 ms)
function ns.Dev.StutterSummary()
    local total, byAddons, byGame, slowest, slowestWhere = 0, 0, 0, 0, ""
    for _, line in ipairs(ns.Dev.Stutters()) do
        local ms, addons = line:match("frame (%d+) ms · game [%d.?]+ ms · addons ([%d.?]+) ms")
        ms, addons = tonumber(ms), tonumber(addons)
        if ms then
            total = total + 1
            if addons and addons >= ms / 2 then byAddons = byAddons + 1 elseif addons and addons < 5 then byGame = byGame + 1 end
            -- loading screens (several seconds) are no stutter while playing
            if ms > slowest and ms < 2000 then slowest, slowestWhere = ms, line:match("ms · ([^·]+) ·") or "" end
        end
    end
    return total, byAddons, byGame, slowest, strtrim(slowestWhere)
end

local sessionStats, sessionStart -- this session's frame statistics (targets, saved at logout)
local frame = CreateFrame("Frame")
ns:On("PLAYER_LOGIN", function()
    if not (Profiler and Profiler.IsEnabled and Profiler.IsEnabled() and Metric) then
        return ns.Print(L["The game's addon profiler is off: the frame drop recorder can't run."])
    end
    data = ns.root.devPerf
    if type(data) ~= "table" or type(data.hitches) ~= "table" then Reset() end
    data.minutes = data.minutes or {}
    Push(data.hitches, date("%H:%M:%S") .. "  -- login / reload --", MAX_HITCHES)
    -- /mui perf takes the dispatcher over while it runs and hands it back afterwards
    ns.recorderEventSink = EventSink
    if ns.SetEventSink and not (ns.root.perfRun) then ns.SetEventSink(EventSink) end
    if ns.SetProbeSink then ns.SetProbeSink(ProbeSink) end
    if ns.NewFrameStats and ns.PerfTrackFrames then
        sessionStats, sessionStart = ns.NewFrameStats(), GetTime()
        ns.PerfTrackFrames(sessionStats, true)
    end
    frame:SetScript("OnUpdate", OnFrame)
end)
-- Targets of this session (Perf.lua), saved at every reload and logout: no command needed.
-- The last 10 sessions are kept.
local function SaveTargets()
    if not (data and sessionStats and ns.PerfTargetLines) then return end
    data.targets = data.targets or {}
    table.insert(data.targets, 1, { taken = date("%Y-%m-%d %H:%M:%S"), lines = ns.PerfTargetLines(sessionStats, GetTime() - sessionStart) })
    while #data.targets > 10 do table.remove(data.targets) end
end
ns:On("PLAYER_LOGOUT", function()
    if data then pcall(SessionTable) end
    pcall(SaveTargets)
end)

-- Start-up breakdown (Core.lua ns.startup): load time per addon and the slowest login handlers.
-- Kept for the last 5 logins/reloads.
local function SortedTop(list, count, filter)
    local copy = {}
    for _, entry in ipairs(list) do if not filter or filter(entry[1]) then copy[#copy + 1] = entry end end
    table.sort(copy, function(a, b) return a[2] > b[2] end)
    local out, total = {}, 0
    for _, entry in ipairs(copy) do total = total + entry[2] end
    for i = 1, math.min(count, #copy) do out[i] = ("%s %d ms"):format(copy[i][1], math.floor(copy[i][2] + 0.5)) end
    return out, total
end
-- phases behind the loading screen: ms since the base started (Core.lua marks)
local function Timeline(startup)
    local out = {}
    for _, mark in ipairs(startup.marks or {}) do
        local label = mark[1]:gsub("^MeredanUI_", "")
        out[#out + 1] = ("%s %d"):format(label, math.floor(mark[2] + 0.5))
    end
    return table.concat(out, " · ")
end
-- everything mUI ran behind the loading screen, by name (top 25), and the measured total
local function LoadingTop(startup)
    local list = {}
    for name, entry in pairs(startup.loading or {}) do list[#list + 1] = { name, entry[1], entry[2] } end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local out = {}
    for i = 1, math.min(25, #list) do
        out[i] = ("%s %d ms%s"):format(list[i][1], math.floor(list[i][2] + 0.5), list[i][3] > 1 and (" (" .. list[i][3] .. "x)") or "")
    end
    return ("mUI measured %d ms: %s"):format(math.floor((startup.loadingTotal or 0) + 0.5), table.concat(out, ", "))
end
local function SaveStartup()
    local startup = ns.startup
    if not (data and startup) then return end
    local function IsMui(name) return name == "MeredanUI" or name:find("^MeredanUI_") ~= nil end
    local muiLoad, muiTotal = SortedTop(startup.addons, 12, IsMui)
    local otherLoad = SortedTop(startup.addons, 8, function(name) return not IsMui(name) end)
    local handlers, handlerTotal = SortedTop(startup.login, 15)
    data.logins = data.logins or {}
    table.insert(data.logins, 1, {
        taken = date("%Y-%m-%d %H:%M:%S"),
        load = ("mUI files %d ms: %s"):format(math.floor(muiTotal + 0.5), table.concat(muiLoad, ", ")),
        others = "other addons: " .. table.concat(otherLoad, ", "),
        handlers = ("login handlers %d ms: %s"):format(math.floor(handlerTotal + 0.5), table.concat(handlers, ", ")),
        timeline = Timeline(startup),
        loading = LoadingTop(startup),
    })
    while #data.logins > 5 do table.remove(data.logins) end
end
-- saved once the first loading screen is gone (Core.lua sets startup.done), polled from a timer
local savedStartup
ns:On("PLAYER_ENTERING_WORLD", function()
    if savedStartup then return end
    savedStartup = true
    local tries = 0
    local function Save()
        tries = tries + 1
        if not (ns.startup and ns.startup.done) and tries < 60 then return ns.After("Timer Hitches.lua:save", 0.5, Save) end
        pcall(SaveStartup)
    end
    ns.After("Timer Hitches.lua:309", 1, Save)
end)

ns.AddCommand("dev", nil, function(arg)
    if not data then return end
    if (arg or ""):lower() == "clear" then
        Reset()
        return ns.Print(L["Frame drop recorder: started over."])
    end
    Report()
end)
