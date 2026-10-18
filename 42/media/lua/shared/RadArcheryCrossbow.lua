-- The crossbow's shared half: its state off the item, the in-flight phase, the cock strain, and
-- the shot listener that clears the cocked flag on EVERY host. The crossbow is NOT a bow: it is
-- in RadArchery.Launchers, never in RadArchery.Bows. Plan: 2026-10-18-crossbow-plan.md.

-- Vanilla's onShoot must be registered first, so its ammo sync lands before ours.
require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
require "RadArcheryStrain"
require "RadArcheryVehicle"

-- Ammo wins over the flag, as crossbowState decides, so a bad save can never be unfireable.
function RadArchery.crossbowItemState(item)
    local md = item:getModData()
    return RadArchery.crossbowState(md[RadArchery.CrossbowCockedKey] == true,
                                    item:getCurrentAmmoCount())
end

-- Which step is in flight: the anim flags first, then the queue (between queue and start).
function RadArchery.crossbowPhase(player)
    if player == nil then return nil end
    if player:getVariableBoolean("isRacking") then return "cock" end
    if player:getVariableBoolean("isLoading") then return "load" end
    if player:getVariableBoolean("isUnloading") then return "unload" end
    local types = RadArchery.CrossbowActionTypes
    if RadArchery.actionQueued(player, types.cock) then return "cock" end
    if RadArchery.actionQueued(player, types.load) then return "load" end
    if RadArchery.actionQueued(player, types.unload) then return "unload" end
    return nil
end

-- THE ONE PLACE THAT QUEUES AN UNLOAD; the action global resolves at CALL time (it requires us).
function RadArchery.crossbowUnload(character, gun)
    if not (character and gun) then return end
    if gun:getCurrentAmmoCount() <= 0 then return end
    -- Seated, the queued action would hang on isUnloading, as the bow's un-nock does.
    if RadArchery.inVehicle(character) then
        HaloTextHelper.addBadText(character, getText("IGUI_RadArchery_NoCrossbowInVehicle"))
        return
    end
    ISTimedActionQueue.add(RadArcheryCrossbowUnloadAction:new(character, gun))
end

-- One completed cock's strain. Archery never applies: strainCockImpulse passes it as 0.
function RadArchery.applyCockStrain(character, crossbowType)
    local _, strength = RadArchery.strainPerkLevels(character)
    if strength == nil then return 0 end
    return RadArchery.applyBowStrainAmount(character,
        RadArchery.strainCockImpulse(crossbowType, strength), nil,
        RadArchery.CrossbowStrainParts, RadArchery.CrossbowStrainPartsOffHand)
end

-- EVERY host: an MP client left cocked hands the flag back on the condition-loss sync.
local function onWeaponSwingHitPoint(owner, weapon)
    if not RadArchery.isCrossbow(weapon) then return end
    if owner ~= nil and owner.isDoShove ~= nil and owner:isDoShove() then return end
    weapon:getModData()[RadArchery.CrossbowCockedKey] = false
    if not isClient() then
        syncHandWeaponFields(owner, weapon)
    end
end

-- Removal by stored reference, so /reloadlua replaces the listener instead of doubling it.
if RadArchery._crossbowShotHook then
    Events.OnWeaponSwingHitPoint.Remove(RadArchery._crossbowShotHook)
end
RadArchery._crossbowShotHook = onWeaponSwingHitPoint
Events.OnWeaponSwingHitPoint.Add(RadArchery._crossbowShotHook)
