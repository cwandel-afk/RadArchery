-- Un-nock the arrow from a bow, giving back the arrow that is ACTUALLY in it -- vanilla builds it
-- from the AmmoType, which on a server is permanently the script value. Same lua/shared
-- requirement as RadArcheryNockAction. See arrow-nocking.md.

require "TimedActions/ISUnloadBulletsFromFirearm"
-- Named rather than left to load order: initVars falls back to setReloadSpeed for a non-bow.
require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
-- Owns WHERE the returned arrow goes, shared with the rack door so the two cannot disagree.
require "RadArcheryQuiverStow"

RadArcheryUnnockAction = ISUnloadBulletsFromFirearm:derive("RadArcheryUnnockAction")

function RadArcheryUnnockAction:new(character, gun)
    return ISUnloadBulletsFromFirearm.new(self, character, gun)
end

-- THE SILENT ONE: without it the un-nock keeps the FIREARMS Reloading speed (reload-speed.md).
function RadArcheryUnnockAction:initVars()
    -- Kept rather than recomputed, so one nil-perk guard covers serverStart too.
    local nockMs = RadArchery.setBowNockSpeed(self.character, self.gun)
    if nockMs == nil then
        -- LOUD on purpose: nothing on screen distinguishes a bow nocking on the wrong perk.
        print("[RadArchery] WARNING: " .. tostring(self.gun and self.gun:getType()) ..
              " is not in RadArchery.BowNockMs -- nocking at the vanilla Reloading speed")
        ISReloadWeaponAction.setReloadSpeed(self.character, false)
    end
    self.nockMs = nockMs
end

-- WATCHDOG. Twin of RadArcheryNockAction's, keyed on isUnloading (reload-speed.md).
function RadArcheryUnnockAction:update()
    ISUnloadBulletsFromFirearm.update(self)
    if self._radArcheryWatchdogStart
            and self.character:getVariableBoolean("isUnloading")
            and RadArchery.nockWatchdogExpired(self._radArcheryWatchdogStart, self.nockMs) then
        print("[RadArchery] WARNING: un-nock watchdog fired for "
            .. tostring(self.gun and self.gun:getType())
            .. " -- unloadFinished never arrived within "
            .. tostring((self.nockMs or 2300) + RadArchery.NockWatchdogMarginMs)
            .. " ms, aborting the un-nock instead of leaving the character stuck in it")
        self._radArcheryWatchdogStart = nil
        self:forceStop()
    end
end

-- Redirects the unload CLIP to UnloadBow.xml -- LoadBow.xml reversed, on isUnloading.
function RadArcheryUnnockAction:start()
    ISUnloadBulletsFromFirearm.start(self)
    self._radArcheryWatchdogStart = getTimestampMs()
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end

-- Only the ammo-returning branch is replaced, and COPIED rather than delegated-and-corrected.
function RadArcheryUnnockAction:animEvent(event, parameter)
    if event ~= 'playReloadSound' or parameter == 'ejectAmmoStart' then
        ISUnloadBulletsFromFirearm.animEvent(self, event, parameter)

        -- STOPS THE UN-NOCK CLIP PLAYING TWICE ON A SERVER -- twin of the nock's, on isUnloading.
        if event == 'unloadFinished' and isClient() then
            self.character:clearVariable("isUnloading")
        end
        return
    end

    -- Guards against looping animation events arriving after the unload has finished.
    if self.gun:getCurrentAmmoCount() <= 0 then return end

    if self.gun:getEjectAmmoSound() then
        self.character:playSound(self.gun:getEjectAmmoSound())
    end

    local count = 1
    if self.gun:isInsertAllBulletsReload() then
        count = self.gun:getCurrentAmmoCount()
    end

    if not isClient() then
        local arrow = RadArchery.loadedArrow(self.gun)
        local itemKey = arrow and arrow.item or "Base.RadCarvedArrow"
        while self.gun:getCurrentAmmoCount() > 0 do
            -- stowArrow owns create, destination and sync; the count drops even if it did not land.
            RadArchery.stowArrow(self.character, itemKey)
            self.gun:setCurrentAmmoCount(self.gun:getCurrentAmmoCount() - 1)
            syncHandWeaponFields(self.character, self.gun)
            count = count - 1
            if count == 0 then break end
        end
    end

    self.unloadFinished = false
end

-- Matches the server timers to the clip. ORDER MATTERS -- the arrow must be back first.
function RadArcheryUnnockAction:serverStart()
    self:initVars()
    -- Same contract as the nock; the fallback is vanilla's own figure for an unlisted bow.
    emulateAnimEvent(self.netAction, RadArchery.UnnockReturnMs, "playReloadSound", nil)
    emulateAnimEvent(self.netAction, self.nockMs or 2300, "unloadFinished", nil)
end

-- Twin of RadArcheryNockAction:complete -- Gunworks wraps this base method too.
function RadArcheryUnnockAction:complete()
    return true
end
