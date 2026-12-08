-- Soft motion, for the settings window only (Benny 09.12.2026: no animations elsewhere): the window
-- rises a few pixels and fades in as it opens, pages, the start page and search results fade in.
-- Short and easing out, so it feels quick. Never on Blizzard's frames, nor on a window with a map
-- canvas (the move left the canvas mask behind and the masked map pieces stayed invisible).
local _, ns = ...

local Motion = {
    FAST = 0.12,   -- pages, lists, small parts
    NORMAL = 0.2,  -- windows
    RISE = 8,      -- px a window rises while it opens
}
ns.Motion = Motion

function Motion.On() return true end

local function Blocked(frame) return InCombatLockdown() and frame.IsProtected and frame:IsProtected() end

-- Fade a frame in from 0 to the alpha it has now (an animation group of its own, made once).
function Motion.FadeIn(frame, duration)
    if not (frame and frame.CreateAnimationGroup) or not Motion.On() or Blocked(frame) then return end
    local group = frame.muiFade
    if not group then
        group = frame:CreateAnimationGroup()
        group.alpha = group:CreateAnimation("Alpha")
        group.alpha:SetSmoothing("OUT")
        group:SetToFinalAlpha(true)
        frame.muiFade = group
    end
    group:Stop()
    local target = frame:GetAlpha()
    if target <= 0 then return end
    group.alpha:SetFromAlpha(0)
    group.alpha:SetToAlpha(target)
    group.alpha:SetDuration(duration or Motion.FAST)
    group:Play()
end

-- A window opening: rises a few pixels while it fades in. The move is the animation's own (the
-- window's anchor stays where it is), so its place and the layout around it never change.
function Motion.Open(frame)
    if not (frame and frame.CreateAnimationGroup) or not Motion.On() or Blocked(frame) then return end
    local group = frame.muiOpen
    if not group then
        group = frame:CreateAnimationGroup()
        group.down = group:CreateAnimation("Translation") -- (instant: the start, a little lower)
        group.down:SetDuration(0)
        group.down:SetOrder(1)
        group.up = group:CreateAnimation("Translation")
        group.up:SetSmoothing("OUT")
        group.up:SetOrder(2)
        group.alpha = group:CreateAnimation("Alpha")
        group.alpha:SetSmoothing("OUT")
        group.alpha:SetOrder(2)
        group:SetToFinalAlpha(true)
        frame.muiOpen = group
    end
    group:Stop()
    local target = frame:GetAlpha()
    if target <= 0 then return end
    group.down:SetOffset(0, -Motion.RISE)
    group.up:SetOffset(0, Motion.RISE)
    group.up:SetDuration(Motion.NORMAL)
    group.alpha:SetFromAlpha(0)
    group.alpha:SetToAlpha(target)
    group.alpha:SetDuration(Motion.NORMAL)
    group:Play()
end

-- A window of mUI's own: opens with Motion.Open every time it's shown. Hooked a frame later: the
-- code building the window often sets its OnShow script afterwards (bags, bank, settings), and a
-- SetScript would throw a hook added before it away.
function Motion.Window(frame)
    if not frame or frame.muiMotion then return end
    frame.muiMotion = true
    ns.After("Timer Motion.lua:window", 0, function()
        ns.HookScript(frame, "OnShow", "OnShow Motion.lua:window", Motion.Open)
    end)
end
