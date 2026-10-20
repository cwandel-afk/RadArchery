-- Take the loaded bolt back out; the crossbow STAYS cocked. Twin of RadArcheryUnnockAction: it
-- returns the bolt actually loaded, never the AmmoType's. Deliberately NO watchdog -- the bow
-- un-nock's fired in single player for a cause still unknown, and this reuses the Load clip.

require "TimedActions/ISUnloadBulletsFromFirearm"
-- Named rather than left to load order: initVars uses its setReloadSpeed.
require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
-- Owns WHERE the returned bolt goes; a bolt has no arrow tag, so it never enters a quiver.
require "RadArcheryQuiverStow"
require "RadArcheryCrossbow"

RadArcheryCrossbowUnloadAction = ISUnloadBulletsFromFirearm:derive("RadArcheryCrossbowUnloadAction")

function RadArcheryCrossbowUnloadAction:new(character, gun)
    return ISUnloadBulletsFromFirearm.new(self, character, gun)
end

-- The LOAD clip reversed, at the loading speed; the step is computed once, here.
function RadArcheryCrossbowUnloadAction:initVars()
    ISReloadWeaponAction.setReloadSpeed(self.character, false)
    self.stepMs = RadArchery.crossbowStepMs(RadArchery.CrossbowLoadClipMs,
        self.character:getVariableFloat("ReloadSpeed", 1.0))
end

-- Every variable the node gates on is written BEFORE setActionAnim, unlike the bow's un-nock.
function RadArcheryCrossbowUnloadAction:start()
    if isClient() then
        self.gun = self.character:getInventory():getItemById(self.gun:getID())
    end
    self.gun:setJobType(getText("IGUI_JobType_UnloadBulletsFromFirearm"))
    self.ammoCountStart = self.gun:getCurrentAmmoCount()
    self.gun:setJobDelta(0.0)
    self:setOverrideHandModels(self.gun, nil)
    self:initVars()
    self:setAnimVariable("WeaponReloadType", RadArchery.CrossbowReloadAnim.unload)
    self:setAnimVariable("isUnloading", true)
    self:setActionAnim(CharacterActionAnims.Reload)
end

-- Vanilla's update, with the divide guarded: the job delta is cosmetic, a zero start is not.
function RadArcheryCrossbowUnloadAction:update()
    if self.ammoCountStart and self.ammoCountStart > 0 then
        self.gun:setJobDelta((self.ammoCountStart - self.gun:getCurrentAmmoCount())
            / self.ammoCountStart)
    end
    if self.unloadFinished then
        self.gun:setCurrentAmmoCount(0)
        self:forceComplete()
        return
    end
    self.character:setMetabolicTarget(Metabolics.LightDomestic)
end

-- The bolt comes back on 'playReloadSound unload'; the cocked flag is never touched here.
function RadArcheryCrossbowUnloadAction:animEvent(event, parameter)
    if event == "playReloadSound" and parameter == "unload" then
        -- Guards against looping animation events arriving after the unload has finished.
        if self.gun:getCurrentAmmoCount() <= 0 then return end
        if not isClient() then
            local bolt = RadArchery.loadedArrow(self.gun)
            RadArchery.stowArrow(self.character, bolt.item)
            self.gun:setCurrentAmmoCount(self.gun:getCurrentAmmoCount() - 1)
            syncHandWeaponFields(self.character, self.gun)
        end
        self.unloadFinished = false
        return
    end

    if event == "unloadFinished" then
        -- Stops the clip playing twice on a server: an MP client never clears isUnloading itself.
        if isClient() then
            self.character:clearVariable("isUnloading")
        end
        if self.gun:getCurrentAmmoCount() <= 0 then
            self.unloadFinished = true
            if isServer() then
                self.netAction:forceComplete()
            end
        end
    end
end

function RadArcheryCrossbowUnloadAction:stop()
    self.gun:setJobDelta(0.0)
    self.character:clearVariable("isUnloading")
    self.character:clearVariable("WeaponReloadType")
    ISBaseTimedAction.stop(self)
end

function RadArcheryCrossbowUnloadAction:perform()
    self.gun:setJobDelta(0.0)
    self.character:clearVariable("isUnloading")
    self.character:clearVariable("WeaponReloadType")
    ISBaseTimedAction.perform(self)
end

-- ORDER MATTERS: the bolt must be back before unloadFinished, or the count guard refuses.
function RadArcheryCrossbowUnloadAction:serverStart()
    self:initVars()
    emulateAnimEventOnce(self.netAction, RadArchery.UnnockReturnMs, "playReloadSound", "unload")
    emulateAnimEventOnce(self.netAction, self.stepMs, "unloadFinished", nil)
end

-- Defined here so Gunworks' unguarded wrapper on the base complete() is never reached.
function RadArcheryCrossbowUnloadAction:complete()
    return true
end
