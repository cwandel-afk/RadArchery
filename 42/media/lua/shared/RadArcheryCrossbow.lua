-- The crossbow's shared half: its state off the item, the in-flight phase, the cock strain, and
-- the shot listener that clears the cocked flag on EVERY host. The crossbow is NOT a bow: it is
-- in RadArchery.Launchers, never in RadArchery.Bows. Plan: 2026-10-18-crossbow-plan.md.

-- Vanilla's onShoot must be registered first, so its ammo sync lands before ours.
require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
require "RadArcheryStrain"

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

-- One completed cock's strain. Archery never applies: strainCockImpulse passes it as 0.
function RadArchery.applyCockStrain(character, crossbowType)
    local _, strength = RadArchery.strainPerkLevels(character)
    if strength == nil then return 0 end
    return RadArchery.applyBowStrainAmount(character,
        RadArchery.strainCockImpulse(crossbowType, strength))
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
