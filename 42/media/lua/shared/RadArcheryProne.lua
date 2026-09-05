-- The mod's ONE contact point with Lethal Stealth (RET_LTS named nowhere else, or every
-- LS-less install throws once a frame), plus the constants the prone feature's three halves
-- must agree on. See lethal-stealth.md.

require "RadArcheryRegistry"

RadArchery.ProneCommandModule = "RadArchery"
RadArchery.ProneCommandName   = "proneUnnock"

-- The Weapon sentinel written while prone. Its ENTIRE JOB IS TO MATCH NOTHING (lethal-stealth.md).
RadArchery.ProneWeaponValue = "radarcheryprone"

-- Sentinel re-send interval in ELAPSED MS, never a frame count: OnPlayerUpdate is per frame.
RadArchery.ProneResyncMs = 1000

-- "Is this character lying down, per Lethal Stealth?" False, never an error, when LS is absent.
function RadArchery.isProne(character)
    if character == nil then return false end
    if RET_LTS == nil or RET_LTS.isPronePosition == nil then return false end
    return RET_LTS.isPronePosition(character) and true or false
end
