-- Measurement names for the libraries inside the base (see Core.lua "Every way mUI code gets run"):
-- their code runs as mUI, so the stutter recorder must be able to name it too. Only through their
-- own extension points (oUF's init callback, LibActionButton's shared event frame); the libraries
-- stay untouched. oUF's nameplate driver is named where it is spawned (NamePlates.lua).
local _, ns = ...

-- oUF: each unit frame's events, named by style and event ("oUF MeredanPlate UNIT_HEALTH")
if ns.oUF then
    ns.oUF:RegisterInitCallback(function(object)
        -- a script on a protected frame can't change in combat (nameplates can be created then)
        if InCombatLockdown() and object:IsProtected() then return end
        local style = "oUF " .. tostring(object.style or "?")
        local onEvent = object:GetScript("OnEvent")
        if onEvent then object:SetScript("OnEvent", ns.ProbedOnEvent(style, onEvent)) end
        local onUpdate = object:GetScript("OnUpdate") -- eventless frames (target of target)
        if onUpdate then ns.SetOnUpdate(object, style .. " OnUpdate", onUpdate) end
    end)
end

-- LibActionButton: one shared frame runs all button events and the range/flash updates
ns:On("PLAYER_LOGIN", "PerfLibs.lua:21", function()
    local LAB = LibStub and LibStub("LibActionButton-1.0", true)
    local frame = LAB and LAB.eventFrame
    if not frame then return end
    local onEvent, onUpdate = frame:GetScript("OnEvent"), frame:GetScript("OnUpdate")
    if onEvent then frame:SetScript("OnEvent", ns.ProbedOnEvent("ActionButtons", onEvent)) end
    if onUpdate then ns.SetOnUpdate(frame, "ActionButtons OnUpdate", onUpdate) end
end)
