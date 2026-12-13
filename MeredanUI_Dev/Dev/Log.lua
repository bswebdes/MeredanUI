-- Error log (module mUI Dev): Lua errors, warnings and blocked actions of every addon, kept between
-- sessions in MeredanUIDB.devLog. With BugGrabber installed its errors are read in (it owns the error
-- handler and the blocked-action events then); without it mUI catches them itself. The settings page
-- (Dev/Page.lua) shows the log, the report copies it.
local ns = MeredanUI_NS
if not (ns and ns.ModuleLoaded) then return end

local MAX_ENTRIES = 100
local Dev = {}
ns.Dev = Dev

local data
local listeners = {}

-- what is recorded: errors, blocked actions, stutters (each one switch on the page)
function Dev.Recording(kind)
    local record = ns.root.devRecord
    return not (type(record) == "table" and record[kind] == false)
end
function Dev.SetRecording(kind, on)
    if type(ns.root.devRecord) ~= "table" then ns.root.devRecord = {} end
    ns.root.devRecord[kind] = on and true or false
    for _, fn in ipairs(listeners) do pcall(fn, "record") end
end

function Dev.OnChange(fn) listeners[#listeners + 1] = fn end
local function Changed() for _, fn in ipairs(listeners) do pcall(fn, "log") end end

local function Reset()
    ns.root.devLog = { since = time(), errors = {}, blocked = {}, seen = time() }
    data = ns.root.devLog
end

local function Where()
    local zone = GetRealZoneText and GetRealZoneText() or ""
    if InCombatLockdown() then zone = zone .. " · combat" end
    return zone
end

-- text from the game may be secret (Midnight API): such parts are never touched
local function Plain(value)
    if issecretvalue and issecretvalue(value) then return "<secret>" end
    return type(value) == "string" and value or (value ~= nil and tostring(value) or "")
end

-- same message again: one entry with a counter, moved to the end (newest last)
local function Add(listName, message, stack)
    if not data then return end
    message, stack = Plain(message), Plain(stack)
    if message == "" then return end
    local list = data[listName]
    for i, entry in ipairs(list) do
        if entry.msg == message then
            table.remove(list, i)
            entry.count = (entry.count or 1) + 1
            entry.time = time()
            entry.where = Where()
            if stack ~= "" then entry.stack = stack end
            list[#list + 1] = entry
            return Changed()
        end
    end
    list[#list + 1] = { msg = message, stack = stack, time = time(), count = 1, where = Where() }
    if #list > MAX_ENTRIES then table.remove(list, 1) end
    Changed()
end

local function Sort(message, stack)
    if message:find("^%[ADDON_ACTION_") then
        if Dev.Recording("blocked") then Add("blocked", message, stack) end
    elseif Dev.Recording("errors") then
        Add("errors", message, stack)
    end
end

-- BugGrabber: it reports each error by the id of its table; find it in its database
local function FromBugGrabber(tableID)
    local db = _G.BugGrabber.GetDB and _G.BugGrabber:GetDB()
    if type(db) ~= "table" then return end
    for i = #db, math.max(#db - 20, 1), -1 do
        local e = db[i]
        if tostring(e) == tableID then return Sort(Plain(e.message), Plain(e.stack)) end
    end
end

-- without BugGrabber: our own handler in front of the current one, plus the game's events
local function CatchOwn()
    local previous = geterrorhandler()
    seterrorhandler(function(message, ...)
        pcall(Sort, Plain(message), debugstack(3) or "")
        if previous then return previous(message, ...) end
    end)
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("ADDON_ACTION_BLOCKED")
    frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    frame:RegisterEvent("LUA_WARNING")
    frame:SetScript("OnEvent", function(_, event, a, b)
        if event == "LUA_WARNING" then
            pcall(Sort, "LUA_WARNING: " .. Plain(b), "")
        else
            pcall(Sort, ("[%s] AddOn '%s' tried to call the protected function '%s'."):format(event, Plain(a), Plain(b)),
                debugstack(3) or "")
        end
    end)
end

Dev.usesBugGrabber = false
ns:On("PLAYER_LOGIN", function()
    data = ns.root.devLog
    if type(data) ~= "table" or type(data.errors) ~= "table" or type(data.blocked) ~= "table" then Reset() end
    if _G.BugGrabber and EventRegistry then
        Dev.usesBugGrabber = true
        -- this session's errors from before mUI loaded (the earliest ones come before any addon code)
        local db = _G.BugGrabber.GetDB and _G.BugGrabber:GetDB()
        local session = _G.BugGrabber.GetSessionId and _G.BugGrabber:GetSessionId()
        if type(db) == "table" then
            for _, e in ipairs(db) do
                if e.session == session then pcall(Sort, Plain(e.message), Plain(e.stack)) end
            end
        end
        EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", function(_, tableID) pcall(FromBugGrabber, tableID) end, Dev)
    else
        CatchOwn()
    end
end)

-- errors inside plugin functions (Core/Plugins.lua catches them, so the game's handler never sees them)
function Dev.AddPluginError(label, err, stack)
    if Dev.Recording("errors") then Add("errors", ("[Plugin %s] %s"):format(tostring(label), tostring(err)), stack) end
end

function Dev.List(listName) return data and data[listName] or {} end
function Dev.Since() return data and data.since end
-- errors and blocked actions since the page was last looked at (badge on the start page tile)
function Dev.NewCount()
    if not data then return 0 end
    local n = 0
    for _, listName in ipairs({ "errors", "blocked" }) do
        for _, entry in ipairs(data[listName]) do if entry.time > (data.seen or 0) then n = n + 1 end end
    end
    return n
end
function Dev.MarkSeen() if data then data.seen = time() end end
function Dev.Clear()
    Reset()
    if Dev.ClearStutters then Dev.ClearStutters() end
    Changed()
end
