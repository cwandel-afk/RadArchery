-- Load a chosen bolt into a COCKED crossbow; walking is allowed. The bolt rides across as a
-- constructor parameter and lands in the same RadArchery_loadedArrow modData key the arrow uses
-- (arrow-nocking.md). Every method that matters is overridden; lua/shared is MP-load-bearing.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
require "RadArcheryFirecracker"
require "RadArcheryVehicle"
require "RadArcheryCrossbow"

RadArcheryCrossbowLoadAction = ISReloadWeaponAction:derive("RadArcheryCrossbowLoadAction")

function RadArcheryCrossbowLoadAction:new(character, gun, boltType)
    local o = ISReloadWeaponAction.new(self, character, gun)
    o.boltType = boltType
    return o
end

-- THE authoritative refusal, on every host: no bullets -> start forceStops, serverStart ends.
function RadArcheryCrossbowLoadAction:initVars()
    ISReloadWeaponAction.setReloadSpeed(self.character, false)
    self.stepMs = RadArchery.crossbowStepMs(RadArchery.CrossbowLoadClipMs,
        self.character:getVariableFloat("ReloadSpeed", 1.0))

    if RadArchery.crossbowItemState(self.gun) ~= "cocked" then return end
    if RadArchery.inVehicle(self.character) then return end
    local row = self.boltType and RadArchery.BoltByItemKey[self.boltType]
    if row == nil then return end
    -- The Firecracker Bolt's ignition gate sits at the LOAD, as the arrow's sits at the nock.
    if RadArchery.arrowDetonates(row)
            and RadArchery.findIgniter(self.character:getInventory()) == nil then
        return
    end

    local inv = self.character:getInventory()
    local ammoCount = math.min(inv:getItemCountRecurse(self.boltType),
                               self.gun:getMaxAmmo() - self.gun:getCurrentAmmoCount())
    if ammoCount <= 0 then return end

    local bullets = inv:getSomeType(self.boltType, ammoCount)
    if bullets and not bullets:isEmpty() then
        self.bullets = bullets
        self.ammoCount = ammoCount
    end
end

-- Every variable the node gates on is written BEFORE setActionAnim, or no observer receives it.
function RadArcheryCrossbowLoadAction:start()
    if isClient() then
        self.gun = self.character:getInventory():getItemById(self.gun:getID())
    end
    self:setOverrideHandModels(self.gun, nil)
    self.ammoCountStart = self.gun:getCurrentAmmoCount()
    self.gun:setJobType(getText("IGUI_JobType_LoadBulletsIntoFirearm"))
    self.gun:setJobDelta(0.0)
    self:initVars()
    self:setAnimVariable("WeaponReloadType", RadArchery.CrossbowReloadAnim.load)
    self:setAnimVariable("isLoading", true)
    self:setActionAnim(CharacterActionAnims.Reload)
    self.character:reportEvent("EventReloading")
    self._radArcheryWatchdogStart = getTimestampMs()
    if not self.bullets then
        self:forceStop()
    end
end

-- WATCHDOG: a load clip that never plays means loadFinished never arrives (reload-speed.md).
function RadArcheryCrossbowLoadAction:update()
    if self.ammoCount then
        ISReloadWeaponAction.update(self)
    end
    if self._radArcheryWatchdogStart
            and self.character:getVariableBoolean("isLoading")
            and RadArchery.nockWatchdogExpired(self._radArcheryWatchdogStart, self.stepMs) then
        print("[RadArchery] WARNING: crossbow load watchdog fired for "
            .. tostring(self.gun and self.gun:getType())
            .. " -- loadFinished never arrived within "
            .. tostring((self.stepMs or 1000) + RadArchery.NockWatchdogMarginMs)
            .. " ms, aborting the load instead of leaving the character stuck in it")
        self._radArcheryWatchdogStart = nil
        self:forceStop()
    end
end

-- Records WHICH bolt is in, BEFORE delegating -- vanilla's loadAmmo is what syncs it.
function RadArcheryCrossbowLoadAction:loadAmmo()
    if self.boltType then
        self.gun:getModData().RadArchery_loadedArrow = self.boltType
    end
    ISReloadWeaponAction.loadAmmo(self)
end

-- loadFinished only, with vanilla's Reloading XP copied verbatim from its loadFinished branch.
function RadArcheryCrossbowLoadAction:animEvent(event, parameter)
    if event ~= "loadFinished" then return end

    -- Stops the load clip playing twice on a server: an MP client never clears isLoading itself.
    if isClient() then
        self.character:clearVariable("isLoading")
        return
    end

    self:loadAmmo()
    local chance = 3
    local xp = 1
    if self.character:getPerkLevel(Perks.Reloading) < 5 then
        chance = 1
        xp = 4
    end
    if ZombRand(chance) == 0 then
        addXp(self.character, Perks.Reloading, xp)
    end
end

function RadArcheryCrossbowLoadAction:stop()
    self.gun:setJobDelta(0.0)
    self.character:clearVariable("isLoading")
    self.character:clearVariable("WeaponReloadType")
    ISBaseTimedAction.stop(self)
end

-- No auto-rack, unlike vanilla's perform: HaveChamber = FALSE, so it could never queue one.
function RadArcheryCrossbowLoadAction:perform()
    self.gun:setJobDelta(0.0)
    self.character:clearVariable("isLoading")
    self.character:clearVariable("WeaponReloadType")
    ISBaseTimedAction.perform(self)
end

-- The server ends at the client's end instant by construction; never through getReloadTime.
function RadArcheryCrossbowLoadAction:serverStart()
    self:initVars()
    if isServer() then
        self:ejectSpentRounds()
        if not self.bullets then
            self.netAction:forceComplete()
        end
    end
    emulateAnimEventOnce(self.netAction, self.stepMs, "loadFinished", nil)
end

-- Defined here so Gunworks' unguarded wrapper on the base complete() is never reached.
function RadArcheryCrossbowLoadAction:complete()
    return true
end
