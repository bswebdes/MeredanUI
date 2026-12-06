-- Measurement names for the libraries inside the base (see Core.lua "Every way mUI code gets run"):
-- their code runs as mUI, so the stutter recorder must be able to name it too. Only through their
-- own extension points (oUF's init callback, LibActionButton's shared event frame); the libraries
-- stay untouched. oUF's nameplate driver is named where it is spawned (NamePlates.lua).
local _, ns = ...

-- oUF: each unit frame's events, named by style and event ("oUF MeredanPlate UNIT_HEALTH").
-- oUF sets a frame's event script on its first RegisterEvent, which for nameplates comes after
-- the init callback (when the plate gets its unit): so it is named on every RegisterEvent too.
if ns.oUF then
    local named = setmetatable({}, { __mode = "k" }) -- scripts we made
    local function NameEvents(object)
        if InCombatLockdown() and object:IsProtected() then return end -- no script changes then
        local onEvent = object:GetScript("OnEvent")
        if onEvent and not named[onEvent] then
            local probe = ns.ProbedOnEvent("oUF " .. tostring(object.style or "?"), onEvent)
            named[probe] = true
            object:SetScript("OnEvent", probe)
        end
    end
    ns.oUF:RegisterInitCallback(function(object)
        NameEvents(object)
        if object.RegisterEvent then ns.Hook("Hook PerfLibs.lua:23", object, "RegisterEvent", NameEvents) end
        if InCombatLockdown() and object:IsProtected() then return end
        local onUpdate = object:GetScript("OnUpdate") -- eventless frames (target of target)
        if onUpdate then ns.SetOnUpdate(object, "oUF " .. tostring(object.style or "?") .. " OnUpdate", onUpdate) end
    end)
end

-- LibActionButton: one shared frame runs all button events and the range/flash updates
ns:On("PLAYER_LOGIN", "PerfLibs.lua:31", function()
    local LAB = LibStub and LibStub("LibActionButton-1.0", true)
    local frame = LAB and LAB.eventFrame
    if not frame then return end
    local onEvent, onUpdate = frame:GetScript("OnEvent"), frame:GetScript("OnUpdate")
    if onEvent then frame:SetScript("OnEvent", ns.ProbedOnEvent("ActionButtons", onEvent)) end
    if onUpdate then ns.SetOnUpdate(frame, "ActionButtons OnUpdate", onUpdate) end
end)
