-- Performance measurement (developer tool, never listed in /mui help):
--   /mui perf         start measuring; again: print the results (chat + DevLog) and stop
--   /mui perf start / report   the same, explicitly
--
-- Sources: Blizzard's AddOn profiler (whole addon, since startup: only the tick counters are
-- shown as deltas), mUI's event dispatcher (time per event, Core.lua) and probes around hot
-- functions (ns.PerfProbe). Nothing is timed while no measurement runs: the dispatcher is
-- swapped only during a run and probes cost one flag check.
local ADDON_NAME, ns = ...
local L = ns.L

local active = false
local startTime, startGarbage, startOver5, startOver10
local events, probes = {}, {}
-- A running measurement survives /reload: its numbers live in ns.root.perfRun (saved variables) and
-- what this session adds is folded in at logout. After the reload it simply goes on.
local run

local function Record(store, name, ms)
    local entry = store[name]
    if not entry then
        entry = { count = 0, total = 0, peak = 0 }
        store[name] = entry
    end
    entry.count = entry.count + 1
    entry.total = entry.total + ms
    if ms > entry.peak then entry.peak = ms end
end

local function EventSink(event, ms) Record(events, event, ms) end

-- a second listener for every probe (the stutter recorder of module mUI Dev), independent of /mui perf
local probeSink
function ns.SetProbeSink(sink) probeSink = sink end
-- behind the first loading screen every probe is timed for the start-up breakdown (Core.lua)
local loading = ns.LoadingCapture and ns.LoadingCapture() or false
function ns.EndLoadingCapture() loading = false end
function ns.ProbesOn() return active or probeSink ~= nil or loading end

local ProbeEnter, ProbeLeave = ns.ProbeEnter, ns.ProbeLeave -- coverage (Core.lua)
-- kb = garbage the call made (memory growth; a collection during the call shows as 0)
local function Finish(name, start, startKB, ...)
    local ms = debugprofilestop() - start
    local outer = ProbeLeave(ms)
    if loading then ns.LoadingRecord(name, ms, outer) end
    if active then Record(probes, name, ms) end
    if probeSink then probeSink(name, ms, collectgarbage("count") - startKB) end
    return ...
end

-- Wraps a hot function: timed only while a measurement or the stutter recorder runs
function ns.PerfProbe(name, fn)
    return function(...)
        if not (active or probeSink or loading) then return fn(...) end
        ProbeEnter()
        return Finish(name, debugprofilestop(), collectgarbage("count"), fn(...))
    end
end

local Profiler = C_AddOnProfiler
local Metric = Enum.AddOnProfilerMetric
-- mUI = the base plus every loaded module addon (CPU and memory count for the addon that owns the code)
local function MuiAddons()
    local names = { ADDON_NAME }
    for area in pairs(ns.loadedModules) do
        local name = ns.ModuleAddon(area)
        if name then names[#names + 1] = name end
    end
    return names
end
-- times and counts add up over all mUI addons; the peak is the highest single one
local function AddonMetric(metric)
    if not (Profiler and Profiler.GetAddOnMetric and Metric) then return nil end
    local total, any = 0, false
    for _, name in ipairs(MuiAddons()) do
        local ok, value = pcall(Profiler.GetAddOnMetric, name, metric)
        if ok and type(value) == "number" then
            any = true
            total = metric == Metric.PeakTime and math.max(total, value) or total + value
        end
    end
    return any and total or nil
end

-- Per addon: ticks over 5/10 ms, to see which module causes the hitches
local startPer = {}
local function PerAddon(metric, name)
    if not (Profiler and Profiler.GetAddOnMetric and Metric) then return 0 end
    local ok, value = pcall(Profiler.GetAddOnMetric, name, metric)
    return ok and type(value) == "number" and value or 0
end

-- Per frame (once, whoever asks first: the stutter recorder or a running measurement):
--   covered = time in named mUI code (Core.lua), garbage made / freed (collectgarbage counts all
--   addons). mUI's total from the profiler only when asked (31 addon lookups).
local DEV_ADDON = ADDON_NAME .. "_Dev" -- the recorder itself: not part of what it measures
-- covered = named time since the last sample, coveredPrev the sample before: the profiler reports
-- the last finished frame, so named work can sit in either (where in the frame the recorder runs
-- decides which); the recorder counts both so none of it shows as "unnamed"
local sample = { covered = 0, coveredPrev = 0, made = 0, freed = 0 }
local lastSample, lastMemory = -1, collectgarbage("count")
function ns.PerfMuiTime()
    if not (Profiler and Metric) then return 0 end
    local total = 0
    for _, name in ipairs(MuiAddons()) do
        if name ~= DEV_ADDON then
            local ok, value = pcall(Profiler.GetAddOnMetric, name, Metric.LastTime)
            if ok and type(value) == "number" and not (issecretvalue and issecretvalue(value)) then total = total + value end
        end
    end
    return total
end
-- Frame statistics (frames, mUI time, named time, slow frames, garbage), kept for every store that
-- asks: a /mui perf run and the stutter recorder's session (module mUI Dev) - no command needed
local statStores = {}
function ns.PerfTrackFrames(store, on) statStores[store] = on and true or nil end
local LOADING = 2 -- s: a frame this long is a loading screen, not a stutter
function ns.PerfSample(elapsed)
    local now = GetTime()
    if now == lastSample then return sample end
    lastSample = now
    sample.coveredPrev = sample.covered
    sample.covered = ns.TakeCovered()
    local memory = collectgarbage("count")
    local delta = memory - lastMemory
    lastMemory = memory
    sample.made, sample.freed = math.max(delta, 0), math.max(-delta, 0)
    if next(statStores) and elapsed and elapsed < LOADING then
        local mui = ns.PerfMuiTime()
        for f in pairs(statStores) do
            f.frames = f.frames + 1
            f.mui = f.mui + mui
            f.covered = f.covered + math.min(sample.covered + sample.coveredPrev, mui)
            f.garbage = f.garbage + sample.made
            if mui > 16 then f.over16 = f.over16 + 1 end
            if mui > 50 then f.over50 = f.over50 + 1 end
            if mui > f.worst then f.worst = mui end
        end
    end
    return sample
end
-- without the recorder a running measurement samples on its own
local sampler = CreateFrame("Frame")
local function SamplerOnUpdate(_, elapsed) ns.PerfSample(elapsed) end

-- This session's part starts now (a new measurement or one resumed after a reload)
local function BeginSession()
    events, probes = run.events, run.probes
    active = true
    startTime = GetTime()
    startGarbage = collectgarbage("count") -- no forced collect: it froze the login for ~150 ms
    startOver5 = Metric and AddonMetric(Metric.CountTimeOver5Ms) or 0
    startOver10 = Metric and AddonMetric(Metric.CountTimeOver10Ms) or 0
    wipe(startPer)
    if Metric then
        for _, name in ipairs(MuiAddons()) do
            startPer[name] = { PerAddon(Metric.CountTimeOver5Ms, name), PerAddon(Metric.CountTimeOver10Ms, name) }
        end
    end
    ns.SetEventSink(EventSink)
    run.frames = run.frames or ns.NewFrameStats()
    ns.PerfTrackFrames(run.frames, true)
    sampler:SetScript("OnUpdate", SamplerOnUpdate)
end

local function Start()
    run = { events = {}, probes = {}, seconds = 0, over5 = 0, over10 = 0, garbage = 0 }
    ns.root.perfRun = run
    BeginSession()
    ns.Print(L["Performance measurement started. Play normally, then /mui perf again to stop and show the results."])
end

-- this session's numbers into the saved run (logout/reload)
local function FoldSession()
    if not (active and run) then return end
    run.seconds = run.seconds + (GetTime() - startTime)
    run.over5 = run.over5 + ((Metric and AddonMetric(Metric.CountTimeOver5Ms) or 0) - startOver5)
    run.over10 = run.over10 + ((Metric and AddonMetric(Metric.CountTimeOver10Ms) or 0) - startOver10)
    run.garbage = run.garbage + math.max(collectgarbage("count") - startGarbage, 0)
    run.perAddon = run.perAddon or {}
    if Metric then
        for name, start in pairs(startPer) do
            local entry = run.perAddon[name] or { 0, 0 }
            entry[1] = entry[1] + PerAddon(Metric.CountTimeOver5Ms, name) - start[1]
            entry[2] = entry[2] + PerAddon(Metric.CountTimeOver10Ms, name) - start[2]
            run.perAddon[name] = entry
        end
    end
end
ns:On("PLAYER_LOGOUT", "Perf.lua:190", FoldSession)
ns:On("PLAYER_LOGIN", "Perf.lua:191", function()
    run = ns.root and ns.root.perfRun
    if not run then return end
    -- a forgotten run (the stutter recorder keeps its own targets now): end it after 30 min of play
    if (run.seconds or 0) > 1800 then
        ns.root.perfRun, run = nil, nil
        return
    end
    BeginSession()
    ns.Print(L["Performance measurement goes on (%d min so far). /mui perf stops it and shows the results."]
        :format(math.floor(run.seconds / 60)))
end)

local function Top(store, count)
    local list = {}
    for name, entry in pairs(store) do list[#list + 1] = { name = name, entry = entry } end
    table.sort(list, function(a, b) return a.entry.total > b.entry.total end)
    local result = {}
    for i = 1, math.min(count, #list) do result[i] = list[i] end
    return result
end

-- Targets (OK / WATCH / BAD): what "mUI runs smoothly" means, checked the same way every time.
-- f = frame statistics (see PerfTrackFrames), seconds = how long they ran.
function ns.NewFrameStats() return { frames = 0, mui = 0, covered = 0, garbage = 0, over16 = 0, over50 = 0, worst = 0 } end
function ns.PerfTargetLines(f, seconds)
    local lines = {}
    local function Light(value, green, yellow) return value <= green and "OK" or value <= yellow and "WATCH" or "BAD" end
    if f and f.frames > 0 then
        local minutes = math.max(seconds / 60, 1 / 60)
        local avg = f.mui / f.frames
        local unnamed = f.mui > 0 and (f.mui - f.covered) / f.mui * 100 or 0
        lines[#lines + 1] = ("Targets (%d frames in %d min, loading screens left out):"):format(f.frames, math.floor(minutes + 0.5))
        lines[#lines + 1] = ("  %s  mUI per frame: %.2f ms (OK under 1, WATCH under 2.5)"):format(Light(avg, 1, 2.5), avg)
        lines[#lines + 1] = ("  %s  frames over 16 ms by mUI: %d = %.1f per minute (OK 0, WATCH up to 1)"):format(Light(f.over16 / minutes, 0, 1), f.over16, f.over16 / minutes)
        lines[#lines + 1] = ("  %s  slowest mUI frame: %.0f ms (OK under 16, WATCH under 50) · over 50 ms: %d"):format(Light(f.worst, 16, 50), f.worst, f.over50)
        lines[#lines + 1] = ("  %s  not named by any probe: %.0f %% of mUI's time (OK under 5, WATCH under 20)"):format(Light(unnamed, 5, 20), unnamed)
        lines[#lines + 1] = ("  garbage made (all addons): %.0f KB per minute"):format(f.garbage / minutes)
    end
    local load = ns.startup and ns.startup.addons
    if load and #load > 0 then
        local total = 0
        for _, entry in ipairs(load) do
            if entry[1] == ADDON_NAME or entry[1]:find("^" .. ADDON_NAME .. "_") then total = total + entry[2] end
        end
        lines[#lines + 1] = ("  %s  load time of mUI at login: %.2f s (OK under 1.5, WATCH under 3)"):format(Light(total, 1500, 3000), total / 1000)
    end
    return lines
end

local function Report()
    if not active then return ns.Print(L["No measurement running. Start with /mui perf start."]) end
    FoldSession()
    active = false
    if run and run.frames then ns.PerfTrackFrames(run.frames, false) end
    sampler:SetScript("OnUpdate", nil)
    ns.SetEventSink(ns.recorderEventSink) -- the stutter recorder (module mUI Dev) gets it back, if it runs
    ns.root.perfRun = nil
    local seconds = math.max(run.seconds, 0.001)
    -- also kept in the saved variables (last 3 runs): the DevLog only holds two sessions
    local lines = {}
    local function P(text, ...)
        local line = select("#", ...) > 0 and text:format(...) or text
        lines[#lines + 1] = line
        ns.Print(line)
    end
    ns.root.perfReports = ns.root.perfReports or {}
    table.insert(ns.root.perfReports, 1, { time = date("%Y-%m-%d %H:%M"), zone = GetRealZoneText(), lines = lines })
    while #ns.root.perfReports > 3 do table.remove(ns.root.perfReports) end
    P(L["Measurement: %d s"], seconds)

    -- Blizzard's profiler (milliseconds per tick)
    if Metric then
        P("  %s: %.3f ms  ·  %s: %.3f ms  ·  %s: %.3f ms  ·  %s: %.2f ms",
            L["Average (60 ticks)"], AddonMetric(Metric.RecentAverageTime) or 0,
            L["Session"], AddonMetric(Metric.SessionAverageTime) or 0,
            L["Boss fight"], AddonMetric(Metric.EncounterAverageTime) or 0,
            L["Peak"], AddonMetric(Metric.PeakTime) or 0)
        P("  " .. L["Ticks over 5 ms: %d, over 10 ms: %d (during the measurement)"],
            run.over5, run.over10)
        -- which mUI addon the slow ticks belong to (only those with any)
        local slow = {}
        for name, entry in pairs(run.perAddon or {}) do
            if entry[1] > 0 then slow[#slow + 1] = { name = name, over5 = entry[1], over10 = entry[2] } end
        end
        table.sort(slow, function(a, b) return a.over5 > b.over5 end)
        if #slow > 0 then
            local parts = {}
            for _, item in ipairs(slow) do
                parts[#parts + 1] = ("%s %d/%d"):format(item.name:gsub("^MeredanUI_", ""), item.over5, item.over10)
            end
            P("  " .. L["Slow ticks per addon (over 5 / over 10 ms): %s"], table.concat(parts, ", "))
        end
        if Profiler.GetTopKAddOnsForMetric then
            local ok, top = pcall(Profiler.GetTopKAddOnsForMetric, Metric.RecentAverageTime, 5)
            if ok and type(top) == "table" then
                local parts = {}
                for _, item in ipairs(top) do
                    parts[#parts + 1] = ("%s %.3f"):format(item.addOnName or "?", item.metricValue or 0)
                end
                P("  " .. L["Top addons (ms): %s"], table.concat(parts, ", "))
            end
        end
    end

    for _, line in ipairs(ns.PerfTargetLines(run.frames, seconds)) do P(line) end

    -- Events (mUI dispatcher)
    P(L["Events (total ms, calls, peak ms):"])
    for _, item in ipairs(Top(events, 10)) do
        local e = item.entry
        P("  %s  %.1f  ·  %dx  ·  %.2f", item.name, e.total, e.count, e.peak)
    end

    -- Probes
    if next(probes) then
        P(L["Functions (total ms, calls, peak ms):"])
        for _, item in ipairs(Top(probes, 25)) do
            local e = item.entry
            P("  %s  %.1f  ·  %dx  ·  %.2f", item.name, e.total, e.count, e.peak)
        end
    end

    -- Memory
    UpdateAddOnMemoryUsage()
    local memory = 0
    for _, name in ipairs(MuiAddons()) do memory = memory + (GetAddOnMemoryUsage(name) or 0) end
    local garbage = run.garbage / (seconds / 60)
    P(L["Memory: %.1f MB  ·  garbage (all addons): %.0f KB per minute"], memory / 1024, garbage)
end

-- /mui perf toggles: start, then stop + results; "start" / "report" (or "stop") still work
ns.AddCommand("perf", nil, function(arg)
    arg = (arg or ""):lower()
    if arg == "start" or (arg == "" and not active) then return Start() end
    if arg == "report" or arg == "stop" or arg == "" then
        if not active then return ns.Print(L["No measurement running. Start one with /mui perf."]) end
        return Report()
    end
    ns.Print(L["/mui perf: start a measurement, /mui perf again: stop and show the results."])
end)
