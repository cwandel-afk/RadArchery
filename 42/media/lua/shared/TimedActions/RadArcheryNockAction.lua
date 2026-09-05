-- Nock a chosen arrow into a bow. The arrow rides across as a CONSTRUCTOR PARAMETER because a
-- weapon has one AmmoType and it is neither synced nor saved. The lua/shared home, the derive()
-- name and the parameter name all fail SILENTLY in MP only -- see arrow-nocking.md.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
-- Named rather than left to load order: the registry cannot require this back.
require "RadArcheryQuiverStow"

RadArcheryNockAction = ISReloadWeaponAction:derive("RadArcheryNockAction")

function RadArcheryNockAction:new(character, gun, arrowType)
    local o = ISReloadWeaponAction.new(self, character, gun)
    o.arrowType = arrowType
    return o
end

-- The chosen arrow instead of the bow's AmmoType -- the one substitution that is the whole MP fix.
function RadArcheryNockAction:initVars()
    -- Nock speed is ARCHERY's, not the Reloading perk's, and is KEPT for serverStart's reuse.
    local nockMs = RadArchery.setBowNockSpeed(self.character, self.gun)
    if nockMs == nil then
        -- LOUD on purpose: nothing on screen distinguishes a bow nocking on the wrong perk.
        print("[RadArchery] WARNING: " .. tostring(self.gun and self.gun:getType()) ..
              " is not in RadArchery.BowNockMs -- nocking at the vanilla Reloading speed")
        ISReloadWeaponAction.setReloadSpeed(self.character, false)
    end
    self.nockMs = nockMs

    if not self.arrowType then return end

    local inv = self.character:getInventory()
    local ammoCount = math.min(inv:getItemCountRecurse(self.arrowType),
                               self.gun:getMaxAmmo() - self.gun:getCurrentAmmoCount())
    if ammoCount <= 0 then return end

    local bullets = inv:getSomeType(self.arrowType, ammoCount)
    if bullets and not bullets:isEmpty() then
        self.bullets = bullets
        self.ammoCount = ammoCount
    end
end

-- Records WHICH arrow is in the bow, BEFORE delegating -- vanilla's loadAmmo is what syncs it.
function RadArcheryNockAction:loadAmmo()
    if self.arrowType then
        self.gun:getModData().RadArchery_loadedArrow = self.arrowType
    end
    ISReloadWeaponAction.loadAmmo(self)
end

-- WATCHDOG: a clip that never plays means loadFinished never arrives, and nothing else bounds it.
function RadArcheryNockAction:update()
    ISReloadWeaponAction.update(self)
    if self._radArcheryWatchdogStart
            and self.character:getVariableBoolean("isLoading")
            and RadArchery.nockWatchdogExpired(self._radArcheryWatchdogStart, self.nockMs) then
        print("[RadArchery] WARNING: nock watchdog fired for "
            .. tostring(self.gun and self.gun:getType())
            .. " -- loadFinished never arrived within "
            .. tostring((self.nockMs or 1000) + RadArchery.NockWatchdogMarginMs)
            .. " ms, aborting the reload instead of leaving the character stuck in it")
        self._radArcheryWatchdogStart = nil
        self:forceStop()
    end
end

-- Bows keep WeaponReloadType = handgun; only the anim variable is redirected, to LoadBow.xml.
function RadArcheryNockAction:start()
    ISReloadWeaponAction.start(self)
    self._radArcheryWatchdogStart = getTimestampMs()
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end

-- STOPS THE NOCK CLIP PLAYING TWICE ON A SERVER: an MP client never clears isLoading itself.
function RadArcheryNockAction:animEvent(event, parameter)
    ISReloadWeaponAction.animEvent(self, event, parameter)
    if event == 'loadFinished' and isClient() then
        self.character:clearVariable("isLoading")
    end
end

-- Completes on the CLIP, and NOT through getReloadTime, which would divide a real duration.
function RadArcheryNockAction:serverStart()
    self:initVars()
    if isServer() then
        self:ejectSpentRounds()
        if not self.bullets then
            self.netAction:forceComplete()
        end
    end
    -- Unreachable while bow-reload-audit.py passes; vanilla's figure is right for an unlisted bow.
    emulateAnimEvent(self.netAction, self.nockMs or 1000, "loadFinished", nil)
end

    -- Unreachable while bow-reload-audit.py passes; vanilla's figure suits an unlisted bow.
function RadArcheryNockAction:complete()
    return true
end
