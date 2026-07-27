-- Crossbow-only UNLOAD animation. Mirror of RadArcheryCrossbowReload.lua for the unload path.
--
-- Unloading a directly-loaded firearm runs ISUnloadBulletsFromFirearm, whose start() sets the
-- "WeaponReloadType" anim variable (to the gun's script value -- "handgun" for the crossbow) and
-- "isUnloading" = true, then plays the Reload action anim. The animation graph picks the unload
-- CLIP by matching those variables against the Unload* nodes in media/AnimSets/player/actions/.
-- We add our own node (UnloadCrossbow.xml, matched on WeaponReloadType == "crossbow" AND
-- isUnloading) and here redirect the crossbow to it -- exactly as the reload redirect does.
--
-- The crossbow keeps WeaponReloadType = handgun on its item script, so the unload LOGIC
-- (ammo removal, timing, server sync in ISUnloadBulletsFromFirearm) is left completely
-- unchanged. We override ONLY the anim variable after vanilla start() has set it to "handgun".
-- Net effect: identical unload mechanics, but the crossbow plays UnloadCrossbow (the reload
-- clip reversed via m_AnimReverse) while vanilla pistols still match UnloadHandgun.xml.
--
-- Data-driven by the same RadArchery.Crossbows[...].reloadAnim used for reload: the "crossbow"
-- value selects BOTH LoadCrossbow.xml (isLoading) and UnloadCrossbow.xml (isUnloading), which
-- differ only on that load/unload discriminator. Add a future crossbow's reloadAnim once and it
-- is picked up by both this file and RadArcheryCrossbowReload.lua with no code change.

require "TimedActions/ISUnloadBulletsFromFirearm"
require "RadArcheryRegistry"

-- Debug: set true to trace the redirect in console.txt; false for release.
local DEBUG = false

local original_start = ISUnloadBulletsFromFirearm.start

function ISUnloadBulletsFromFirearm:start()
    original_start(self)

    local gun = self.gun
    local gunType = gun and gun:getType()
    local profile = gunType and RadArchery.Crossbows[gunType]
    if DEBUG then
        print(string.format("[RadArchery] unload start: gun=%s profile=%s reloadAnim=%s",
            tostring(gunType), tostring(profile ~= nil), tostring(profile and profile.reloadAnim)))
    end
    if profile and profile.reloadAnim then
        -- Overrides the "handgun" value vanilla start() just set. The unload logic never
        -- re-reads this variable, so only the played clip changes.
        self:setAnimVariable("WeaponReloadType", profile.reloadAnim)
        if DEBUG then
            print("[RadArchery] unload: set WeaponReloadType anim var -> " .. profile.reloadAnim
                .. " (char reads: " .. tostring(self.character:getVariableString("WeaponReloadType")) .. ")")
        end
    end
end
