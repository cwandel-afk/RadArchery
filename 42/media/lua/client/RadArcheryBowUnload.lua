-- Bow-only UNLOAD ("un-nock") animation. Mirror of RadArcheryBowReload.lua for the unload path.
--
-- Un-nocking a directly-loaded firearm runs ISUnloadBulletsFromFirearm, whose start() sets the
-- "WeaponReloadType" anim variable (to the gun's script value -- "handgun" for bows) and
-- "isUnloading" = true, then plays the Reload action anim. The animation graph picks the unload
-- CLIP by matching those variables against the Unload* nodes in media/AnimSets/player/actions/.
-- We add our own node (UnloadBow.xml, matched on WeaponReloadType == "bownock" AND isUnloading --
-- it is a self-contained copy of LoadBow.xml that plays the same clip REVERSED via m_AnimReverse;
-- both currently play Bob_Reload_Crossbow as a stand-in until Bob_RadBow_Reload is authored)
-- and here redirect bows
-- to it, exactly as RadArcheryBowReload.lua does for the reload path.
--
-- Bows keep WeaponReloadType = handgun on their item script, so the unload LOGIC (ammo removal,
-- timing, server sync in ISUnloadBulletsFromFirearm) is left completely unchanged. We override ONLY
-- the anim variable after vanilla start() has set it to "handgun". Net effect: identical unload
-- mechanics, but bows play the reload clip in reverse while vanilla pistols still match UnloadHandgun.
--
-- Data-driven by the same RadArchery.BowReloadAnim used for reload: the "bownock" value selects BOTH
-- LoadBow.xml (isLoading) and UnloadBow.xml (isUnloading), which differ only on that discriminator.

require "TimedActions/ISUnloadBulletsFromFirearm"
require "RadArcheryRegistry"

-- Debug: set true to trace the redirect in console.txt; false for release.
local DEBUG = true

local original_start = ISUnloadBulletsFromFirearm.start

function ISUnloadBulletsFromFirearm:start()
    original_start(self)

    local gun = self.gun
    local gunType = gun and gun:getType()
    local reloadAnim = gunType and RadArchery.BowReloadAnim[gunType]
    if DEBUG then
        print(string.format("[RadArchery] bow unload start: gun=%s reloadAnim=%s",
            tostring(gunType), tostring(reloadAnim)))
    end
    if reloadAnim then
        -- Overrides the "handgun" value vanilla start() just set. The unload logic never re-reads
        -- this variable, so only the played clip changes.
        self:setAnimVariable("WeaponReloadType", reloadAnim)
    end
end
