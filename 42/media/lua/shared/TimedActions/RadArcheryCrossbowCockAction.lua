-- Cock the crossbow: the string goes back, no bolt moves, and the arms pay for it. A derive() of
-- ISReloadWeaponAction that overrides every method that matters, so no other mod's wrapper on
-- the base class is reached. lua/shared and the derive() name fail SILENTLY in MP if wrong.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
require "RadArcheryVehicle"
require "RadArcheryCrossbow"

RadArcheryCrossbowCockAction = ISReloadWeaponAction:derive("RadArcheryCrossbowCockAction")

function RadArcheryCrossbowCockAction:new(character, gun)
    local o = ISReloadWeaponAction.new(self, character, gun)
    -- Walking cancels a cock, and the crossbow stays uncocked.
    o.stopOnWalk = true
    return o
end

-- Vanilla's RACKING speed. The step is computed ONCE, here, and never divided again.
function RadArcheryCrossbowCockAction:initVars()
    ISReloadWeaponAction.setReloadSpeed(self.character, true)
    -- Here, so the clip, the server timer and the observers' State param all take this one value.
    RadArchery.applyCrossbowCockMagazine(self.character)
    self.stepMs = RadArchery.crossbowStepMs(RadArchery.CrossbowCockClipMs,
        self.character:getVariableFloat("ReloadSpeed", 1.0))
    self.refused = RadArchery.crossbowItemState(self.gun) ~= "uncocked"
        or RadArchery.inVehicle(self.character)
end

-- Every variable the node gates on is written BEFORE setActionAnim, or no observer receives it.
function RadArcheryCrossbowCockAction:start()
    if isClient() then
        self.gun = self.character:getInventory():getItemById(self.gun:getID())
    end
    self:setOverrideHandModels(self.gun, nil)
    self:initVars()
    self:setAnimVariable("WeaponReloadType", RadArchery.CrossbowReloadAnim.cock)
    self:setAnimVariable("isRacking", true)
    self:setActionAnim(CharacterActionAnims.Reload)
    self.character:reportEvent("EventReloading")
    self._radArcheryWatchdogStart = getTimestampMs()
    if self.refused then
        self:forceStop()
    end
end

-- WATCHDOG only; the base update reads self.ammoCount, which a cock never has (reload-speed.md).
function RadArcheryCrossbowCockAction:update()
    if self._radArcheryWatchdogStart
            and self.character:getVariableBoolean("isRacking")
            and RadArchery.nockWatchdogExpired(self._radArcheryWatchdogStart, self.stepMs) then
        print("[RadArchery] WARNING: crossbow cock watchdog fired for "
            .. tostring(self.gun and self.gun:getType())
            .. " -- cockFinished never arrived within "
            .. tostring((self.stepMs or 1000) + RadArchery.NockWatchdogMarginMs)
            .. " ms, aborting the cock instead of leaving the character stuck in it")
        self._radArcheryWatchdogStart = nil
        self:forceStop()
    end
end

-- cockFinished only. No base delegation: that would run other mods' wrappers on a crossbow.
function RadArcheryCrossbowCockAction:animEvent(event, parameter)
    if event ~= "cockFinished" or self.refused then return end
    local crossbowType = self.gun:getType()

    -- Both copies tire: the client's drives the moodle, the server's persists (muscle-strain.md).
    if isClient() then
        self.character:clearVariable("isRacking")
        RadArchery.applyCockStrain(self.character, crossbowType)
        return
    end

    self.gun:getModData()[RadArchery.CrossbowCockedKey] = true
    RadArchery.applyCockStrain(self.character, crossbowType)
    syncHandWeaponFields(self.character, self.gun)
    if isServer() then
        self.netAction:forceComplete()
    else
        self:forceComplete()
    end
end

-- The engine's one "ended without completing" cue: every cancel and the watchdog. Success: perform.
function RadArcheryCrossbowCockAction:stop()
    self.character:clearVariable("isRacking")
    self.character:clearVariable("WeaponReloadType")
    ISBaseTimedAction.stop(self)
    -- Last, so a throw can't skip resetQueue. refused: a race guard. A server copy runs serverStop.
    if not self.refused and not isServer() and RadArchery.onCrossbowCockStopped then
        RadArchery.onCrossbowCockStopped(self.character, self.gun)
    end
end

function RadArcheryCrossbowCockAction:perform()
    self.character:clearVariable("isRacking")
    self.character:clearVariable("WeaponReloadType")
    ISBaseTimedAction.perform(self)
end

-- The server ends at the client's end instant by construction; never through getReloadTime.
function RadArcheryCrossbowCockAction:serverStart()
    self:initVars()
    if self.refused then
        self.netAction:forceComplete()
        return
    end
    emulateAnimEventOnce(self.netAction, self.stepMs, "cockFinished", nil)
end

-- Defined here so Gunworks' unguarded wrapper on the base complete() is never reached.
function RadArcheryCrossbowCockAction:complete()
    return true
end
