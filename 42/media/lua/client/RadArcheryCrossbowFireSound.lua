-- The crossbow's release sound, for the shooter only (playSoundLocal, the same class as the bows'
-- BowRelease). The shot's world noise still comes from the script's SoundRadius. One event per
-- shot, so no edge flag is needed. See animation-clips.md for why SwingSound = null.

require "RadArcheryRegistry"

local function onWeaponSwingHitPoint(owner, weapon)
    if not RadArchery.isCrossbow(weapon) then return end
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (owner and owner.isLocalPlayer and owner:isLocalPlayer()) then return end
    if owner:isDoShove() then return end
    owner:playSoundLocal(RadArchery.CrossbowFireSound)
end

-- Removal by stored reference, so /reloadlua replaces the listener instead of doubling it.
if RadArchery._crossbowFireSoundHook then
    Events.OnWeaponSwingHitPoint.Remove(RadArchery._crossbowFireSoundHook)
end
RadArchery._crossbowFireSoundHook = onWeaponSwingHitPoint
Events.OnWeaponSwingHitPoint.Add(RadArchery._crossbowFireSoundHook)
