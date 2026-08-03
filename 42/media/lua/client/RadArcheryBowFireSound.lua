-- Bow fire sound.
--
-- The bow's engine SwingSound is nulled (SwingSound = null on the bow item scripts) because the
-- engine plays SwingSound at the START of the fire animation, not at the release. Instead we play
-- the release "thwip" from here, timed to the actual loose.
--
-- The bow fire node (AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml) plays the release clip
-- Bob_RadBow_Release masked to the upper body, so firing composes over locomotion instead of
-- rooting the player. It fires the shot (projectile + this sound cue) near the start of that clip
-- and brackets it with two anim variables this handler reads:
--   RadArcheryFiring   = true for the whole clip (Start..End) -- gates us to an actual fire
--   RadArcheryBowShot  = false at Start, true at TimePc 0.10 -- marks the release moment
-- On the rising edge of (firing AND shot) we play the clip once. Gating on RadArcheryFiring means a
-- stale RadArcheryBowShot==true left over between shots (or on re-equip) never spuriously replays.
--
-- IMPORTANT: CrossbowFire is a custom file= clip (scripts/sounds/radarchery_sounds.txt ->
-- media/sound/CrossbowFire.ogg). Custom file= clips must be played with character:playSoundLocal(),
-- NOT the world-emitter character:playSound() path, which does not reliably resolve mod clips --
-- same reason RadArcheryReloadSound.lua and RadArcheryLight.lua use playSoundLocal. playSoundLocal is
-- local player feedback and does not itself draw zombies; the shot's SoundRadius handles attraction.
--
-- Local player only. Data-driven by RadArchery.Bows (a new bow needs no change here).

require "RadArcheryRegistry"

-- Debug: set true to trace each trigger in console.txt; false for release.
local DEBUG = false

local FIRING_VAR = "RadArcheryFiring"
local SHOT_VAR = "RadArcheryBowShot"
local BOW_FIRE_SOUND = "CrossbowFire"

-- Local-player-only edge flag: true once we've played the clip for the current shot.
local playedThisShot = false

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

local function onPlayerUpdate(player)
    if player ~= getPlayer() then return end

    local primary = player:getPrimaryHandItem()
    local shot = isBow(primary)
        and player:getVariableString(FIRING_VAR) == "true"
        and player:getVariableString(SHOT_VAR) == "true"

    if shot and not playedThisShot then
        player:playSoundLocal(BOW_FIRE_SOUND)
        playedThisShot = true
        if DEBUG then print("[RadArchery] bow fire sound -> " .. BOW_FIRE_SOUND) end
    elseif not shot then
        playedThisShot = false
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
