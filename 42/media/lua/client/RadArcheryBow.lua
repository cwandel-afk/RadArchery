-- Bow behaviour the engine does not provide on its own: the hunting-arrow damage bonus.
-- Reset-then-apply on every tick -- reset Min/MaxDamage to the bow's script base, then add the
-- nocked arrow's bonus. Switching arrows cleanly restores the base.
-- Data-driven by RadArchery.Bows / .BowArrows in RadArcheryRegistry.lua.
--
-- ARROW RECOVERY USED TO LIVE HERE AND MUST NOT COME BACK. It moved to
-- lua/server/RadArcheryRecovery.lua on 2026-08-17 because lua/client is not executed on a
-- dedicated server at all -- GameServer loads it with onlyChecksum = true
-- (GameServer.java:1453) -- so recovery never rolled there, while the copy it rolled on the MP
-- client was thrown away by the server's DeadZombiePacket. Recovery was 0% on every server.
-- The full engine trace is in the header of that file. Anything that has to CREATE AN ITEM
-- THAT SURVIVES belongs in lua/server, guarded on `not isClient()`.
--
-- What is left here is client-only on purpose: setMinDamage/setMaxDamage are per-tick tweaks
-- to the local copy of the weapon that the local hit resolution reads, and they create nothing.
--
-- THIS FILE NO LONGER TOUCHES THE WEAPON'S AmmoType, and must not start again. Until 2026-08-13
-- it rebound the live AmmoType to whichever arrow the player carried, which is why servers could
-- only ever load carved arrows: the field is in neither SyncHandWeaponFieldsPacket (:29-70) nor
-- HandWeapon.save (:1612-1730), so the server's copy of the bow kept the script value and the
-- reload action's server-side ammo lookup found nothing. The nocked arrow now travels on
-- RadArcheryNockAction and lives in the bow's modData; ask RadArchery.loadedArrow for it.
-- The AmmoType.get / ResourceLocation.of resolution this file used to carry went with it.

require "RadArcheryRegistry"

local function isBow(weapon)
    return weapon and weapon.getType and RadArchery.Bows[weapon:getType()] ~= nil
end

local function syncBow(weapon)
    if not isBow(weapon) then return end

    local script = weapon:getScriptItem()
    if not script then return end

    local active = RadArchery.loadedArrow(weapon)
    weapon:setMinDamage(script:getMinDamage() + (active and active.minBonus or 0.0))
    weapon:setMaxDamage(script:getMaxDamage() + (active and active.maxBonus or 0.0))
end

local function onEquip(player, item)
    syncBow(item)
end

local function onPlayerUpdate(player)
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end
    syncBow(player:getPrimaryHandItem())
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
