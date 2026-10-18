-- THE RACK DOOR: pressing 'x' with a bow in hand, which vanilla answers with the AmmoType and so
-- hands back a carved arrow whatever is nocked. Three things happen here -- the routing, the
-- removeBullet correction, and the DORMANT jam escape that must not be deleted. arrow-nocking.md.

require "TimedActions/ISReloadWeaponAction"
require "TimedActions/ISRackFirearm"
require "TimedActions/RadArcheryUnnockAction"
require "RadArcheryRegistry"
require "RadArcheryHookGuard"
-- Owns WHERE the returned arrow goes, shared so this door and the action cannot disagree.
require "RadArcheryQuiverStow"
-- No cycle: RadArcheryVehicle reaches only Registry, Unnock and QuiverStow, none of which is this.
require "RadArcheryVehicle"
-- The crossbow's unload door; it requires RadArcheryCrossbow, which owns the shared helper.
require "TimedActions/RadArcheryCrossbowUnloadAction"

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

-- Puts back what checkReloading just stomped (IsoPlayer.java:3534) -- twin of Reload's helper.
local function reassertBowAnim(player, gun)
    local anim = RadArchery.BowReloadAnim[gun:getType()]
    if anim then
        player:setVariable("WeaponReloadType", anim)
    end
end

-- THE ONE PLACE THAT STARTS AN UN-NOCK. The ammo guard matters (arrow-nocking.md).
function RadArchery.unnock(character, bow)
    if not (character and bow) then return end
    if bow:getCurrentAmmoCount() <= 0 then return end
    -- Seated, the queued action would hang on isUnloading the way the nock hangs on isLoading.
    if RadArchery.inVehicle(character) then
        RadArchery.vehicleUnnockNow(character, bow)
        return
    end
    ISTimedActionQueue.add(RadArcheryUnnockAction:new(character, bow))
end

-- 2. THE ITEM SOURCE. Routed through the shared installer -- see arrow-nocking.md.
local function removeBulletBow(callThrough, self)
    -- The crossbow too: its AmmoType is always the Fletched Bolt, whatever is loaded.
    if not (isBow(self.gun) or RadArchery.isCrossbow(self.gun)) then
        return callThrough(self)
    end

    local arrow = RadArchery.loadedArrow(self.gun)
    RadArchery.stowArrow(self.character, arrow and arrow.item or "Base.RadCarvedArrow")
end

RadArchery.installTableHook("removeBullet", ISRackFirearm, "removeBullet", removeBulletBow)

-- 1. THE ROUTING. REASSIGNING OnPressRackButton IS A SILENT NO-OP -- Events.Add stored the VALUE.
local function installRackHook()
    -- Idempotent by stored reference, never a boolean guard: /reloadalllua re-adds vanilla's.
    if RadArchery._rackHook then
        Events.OnPressRackButton.Remove(RadArchery._rackHook)
        RadArchery._rackHook = nil
    end

    local vanilla = ISReloadWeaponAction and ISReloadWeaponAction.OnPressRackButton
    if not vanilla then
        -- Install NOTHING rather than half of it -- both listeners would rack AND un-nock.
        print("[RadArchery] rack hook NOT installed: ISReloadWeaponAction.OnPressRackButton was "
            .. "not found, so vanilla's listener could not be removed. 'x' still returns the "
            .. "nocked arrow, but un-nocks using the handgun clip. A game patch probably renamed "
            .. "that function.")
        RadArchery.recordHookStatus("OnPressRackButton",
            "NOT installed: ISReloadWeaponAction.OnPressRackButton was not found.")
        return
    end

    Events.OnPressRackButton.Remove(vanilla)

    -- Vanilla's guards in vanilla's order, minus the select-fire branch, unreachable for a bow.
    RadArchery._rackHook = function(player, gun, shift)
        -- Crossbow: mid-step -> swallow, restore the step's clip; loaded -> unload; else nothing.

        if RadArchery.isCrossbow(gun) then
            local phase = RadArchery.crossbowPhase(player)
            if phase then
                player:setVariable("WeaponReloadType", RadArchery.CrossbowReloadAnim[phase])
                return
            end
            if ISReloadWeaponAction.disableReloading then return end
            if RadArchery.crossbowItemState(gun) == "loaded" then
                RadArchery.crossbowUnload(player, gun)
            end
            return
        end

        if not isBow(gun) then

            return vanilla(player, gun, shift)
        end

        -- A JAMMED BOW GOES BACK TO VANILLA. DORMANT, NOT DEAD -- item 3 of the header.
        if gun:isJammed() then
            return vanilla(player, gun, shift)
        end

        -- MID-NOCK/UN-NOCK swallow: x must do nothing visible while ours runs (arrow-nocking.md).
        local loading = player:getVariableBoolean("isLoading")
            or RadArchery.actionQueued(player, RadArchery.NockActionType)
        local unloading = player:getVariableBoolean("isUnloading")
            or RadArchery.actionQueued(player, RadArchery.UnnockActionType)
        if loading or unloading then
            reassertBowAnim(player, gun)
            return
        end

        if ISReloadWeaponAction.disableReloading then return end

        -- canRack rather than a bare ammo test, to stay on vanilla's footing.
        if not ISReloadWeaponAction.canRack(gun) then return end

        RadArchery.unnock(player, gun)
    end

    Events.OnPressRackButton.Add(RadArchery._rackHook)
    RadArchery.recordHookStatus("OnPressRackButton", "installed.")
end

installRackHook()
