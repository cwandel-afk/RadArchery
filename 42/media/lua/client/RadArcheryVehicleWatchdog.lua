-- CAUSE-AGNOSTIC backstop: a seated local player holding isLoading or isUnloading for too long has
-- the action queue force-stopped, the recovery Escape already performs. Deliberately separate from
-- RadArcheryNockAction's own watchdog, which bounds a missing CLIP on foot (reload-speed.md).

require "RadArcheryVehicle"

-- Per player: two split-screen players can be seated, and stuck, independently on the same tick.
local stuckSince = {}

local function onPlayerUpdate(player)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    -- Only seated: on foot a stuck flag costs an animation, not the vehicle's controls.
    local stuck = RadArchery.inVehicle(player)
        and (player:getVariableBoolean("isLoading") or player:getVariableBoolean("isUnloading"))

    if not stuck then
        stuckSince[player] = nil
        return
    end

    local now = getTimestampMs()
    if stuckSince[player] == nil then
        stuckSince[player] = now
        return
    end

    if RadArchery.vehicleActionExpired(stuckSince[player], now) then
        -- Loud, never silent: this firing at all means something upstream never cleared the flag.
        print("[RadArchery] WARNING: vehicle action watchdog fired for "
            .. tostring(player.getUsername and player:getUsername() or player)
            .. " -- isLoading/isUnloading stayed true for over "
            .. tostring(RadArchery.VehicleActionWatchdogMs)
            .. " ms while seated, force-stopping the action queue instead of leaving the "
            .. "vehicle locked")
        -- Cleared BEFORE the stop, so a stop that does not take re-arms rather than firing forever.
        stuckSince[player] = nil
        player:StopAllActionQueue()
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
