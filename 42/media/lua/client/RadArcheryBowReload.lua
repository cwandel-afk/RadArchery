-- Bow-only reload ("nock") animation.
--
-- B42 picks the reload CLIP from the "WeaponReloadType" animation variable, matched against the
-- reload anim nodes in media/AnimSets/player/actions/ (see vanilla LoadHandgun.xml). There is no
-- per-weapon reload-anim field on the item script -- the clip<->type mapping is data in those
-- AnimSet XMLs -- so we add our own node (LoadBow.xml, matched on WeaponReloadType == "bownock",
-- playing a placeholder clip) and, here, redirect bows to it.
--
-- Bows deliberately keep WeaponReloadType = handgun on their item script: the reload LOGIC
-- (ISReloadWeaponAction timing, ammo insertion, server sync) reads that enum via
-- gun:getWeaponReloadType() and is left completely unchanged. We override ONLY the anim variable --
-- the single string the animation graph reads to choose a clip -- after the vanilla start() has set
-- it to "handgun". Net effect: identical reload mechanics, but bows play the nock clip while vanilla
-- pistols still match LoadHandgun.xml.
--
-- Data-driven by RadArchery.BowReloadAnim in RadArcheryRegistry.lua; add a future bow there and it is
-- picked up automatically with no change to this file.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"

-- Debug: set true to trace the redirect in console.txt; false for release.
local DEBUG = false

local original_start = ISReloadWeaponAction.start

function ISReloadWeaponAction:start()
    original_start(self)

    local gun = self.gun
    local gunType = gun and gun:getType()
    local reloadAnim = gunType and RadArchery.BowReloadAnim[gunType]
    if DEBUG then
        print(string.format("[RadArchery] bow reload start: gun=%s reloadAnim=%s",
            tostring(gunType), tostring(reloadAnim)))
    end
    if reloadAnim then
        -- Overrides the "handgun" value vanilla start() just set. The reload logic never re-reads
        -- this variable, so only the played clip changes.
        self:setAnimVariable("WeaponReloadType", reloadAnim)
    end
end
