-- Archery target, aim feedback: while a player aims a bow at a target it lights up on THAT
-- player's screen only -- the per-player IsoObject highlight is local render state, never sent.
-- The overload trap, renderOnce, and every clearing path: 2026-09-15-target-aim-highlight-plan.md.

require "RadArcheryTarget"

-- Debug: set true to trace each acquire/lose transition in console.txt; false for release.
local DEBUG = false

-- Per-player: two split-screen players can be lighting two different targets on the same tick.
local litTarget = {}

-- Built once. A ColorInfo per tick would churn the heap on every frame of every held aim.
local highlightColor = ColorInfo.new(
    RadArchery.TargetHighlightColor.r, RadArchery.TargetHighlightColor.g,
    RadArchery.TargetHighlightColor.b, RadArchery.TargetHighlightColor.a)

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Launchers[item:getType()] ~= nil
end

-- One player. renderOnce MUST be false: FBORenderObjectHighlight.java:151 flashes it off if true.
local function setLit(object, playerIndex, lit)
    -- 3-ARITY ONLY: setHighlighted(int, bool) and (bool, bool) collide. IsoObject.java:5169-5230.
    object:setHighlighted(playerIndex, lit, false)
    object:setHighlightColor(playerIndex, highlightColor)
    object:setOutlineHighlight(playerIndex, lit)
    -- Outline alpha is forced opaque (IsoObject.java:6555); only the fill's alpha counts.
    object:setOutlineHighlightCol(playerIndex, highlightColor)
end

local function onPlayerUpdate(player)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()
    -- The gate: raycastForTarget only reads the look vector, it has no opinion on aiming.
    local aiming = isBow(primary) and player:isAiming()

    local newTarget = nil
    if aiming then
        -- The SAME raycast the hit path uses: a lit target must never promise a hit it cannot land.
        local square = RadArchery.raycastForTarget(player, primary)
        newTarget = square and RadArchery.findTargetOnSquare(square) or nil
    end

    -- Edge-triggered: renderOnce false holds the light, so re-asserting every frame is waste.
    local old = litTarget[player]
    if newTarget ~= old then
        local playerIndex = player:getPlayerNum()
        if old ~= nil then
            setLit(old, playerIndex, false)
            if DEBUG then
                print("[RadArchery] target highlight: cleared for player " .. playerIndex)
            end
        end
        if newTarget ~= nil then
            setLit(newTarget, playerIndex, true)
            if DEBUG then
                print("[RadArchery] target highlight: lit for player " .. playerIndex)
            end
        end
        litTarget[player] = newTarget
    end
end

-- Whether OnPlayerUpdate keeps firing for a dead character is not established; this makes it moot.
local function onPlayerDeath(player)
    local object = litTarget[player]
    if object == nil then return end

    setLit(object, player:getPlayerNum(), false)
    litTarget[player] = nil
    if DEBUG then print("[RadArchery] target highlight: cleared on death") end
end

-- Removal by STORED REFERENCE: a boolean guard would leave the old closure doubled on /reloadlua.
if RadArchery._targetHighlightUpdateHook then
    Events.OnPlayerUpdate.Remove(RadArchery._targetHighlightUpdateHook)
end
RadArchery._targetHighlightUpdateHook = onPlayerUpdate
Events.OnPlayerUpdate.Add(RadArchery._targetHighlightUpdateHook)

-- A reload empties litTarget, harmlessly: the next tick re-acquires, and the engine's bit was on.
if RadArchery._targetHighlightDeathHook then
    Events.OnPlayerDeath.Remove(RadArchery._targetHighlightDeathHook)
end
RadArchery._targetHighlightDeathHook = onPlayerDeath
Events.OnPlayerDeath.Add(RadArchery._targetHighlightDeathHook)
