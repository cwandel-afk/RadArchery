-- Crossbow-only reload animation.
--
-- B42 picks the reload CLIP from the "WeaponReloadType" animation variable, matched against
-- the reload anim nodes in media/AnimSets/player/actions/ (see vanilla LoadHandgun.xml).
-- There is no per-weapon reload-anim field on the item script, and the clip<->type mapping
-- is data in those AnimSet XMLs -- so we add our own node (LoadCrossbow.xml, matched on
-- WeaponReloadType == "crossbow", playing clip Bob_Reload_Crossbow) and, here, redirect the
-- crossbow to it.
--
-- The crossbow deliberately keeps WeaponReloadType = handgun on its item script: the reload
-- LOGIC (ISReloadWeaponAction timing, ammo insertion, server sync) reads that enum via
-- gun:getWeaponReloadType() and is left completely unchanged. We override ONLY the anim
-- variable -- the single string the animation graph reads to choose a clip -- after the
-- vanilla start() has set it to "handgun". Net effect: identical reload mechanics, but the
-- crossbow plays our clip while vanilla pistols still match LoadHandgun.xml.
--
-- Data-driven by RadArchery.Crossbows[...].reloadAnim in RadArcheryRegistry.lua; add a future
-- crossbow there and it is picked up automatically with no change to this file.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"

-- Debug: set true to trace the redirect in console.txt; false for release.
local DEBUG = false

local original_start = ISReloadWeaponAction.start

function ISReloadWeaponAction:start()
    original_start(self)

    local gun = self.gun
    local gunType = gun and gun:getType()
    local profile = gunType and RadArchery.Crossbows[gunType]
    if DEBUG then
        print(string.format("[RadArchery] reload start: gun=%s profile=%s reloadAnim=%s",
            tostring(gunType), tostring(profile ~= nil), tostring(profile and profile.reloadAnim)))
    end
    if profile and profile.reloadAnim then
        -- Overrides the "handgun" value vanilla start() just set (line 51 of the base action).
        -- The reload logic never re-reads this variable, so only the played clip changes.
        self:setAnimVariable("WeaponReloadType", profile.reloadAnim)
        if DEBUG then
            print("[RadArchery] reload: set WeaponReloadType anim var -> " .. profile.reloadAnim
                .. " (char reads: " .. tostring(self.character:getVariableString("WeaponReloadType")) .. ")")
        end
    end
end
