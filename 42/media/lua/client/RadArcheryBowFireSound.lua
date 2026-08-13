-- Bow fire sound.
--
-- Every bow sets SwingSound = null on its item script and routes the thwip through here instead.
-- Two independent reasons, both still true: the engine fires SwingSound through the world-emitter
-- path, which does not reliably resolve custom file= clips, and it fires it at the START of the
-- fire animation rather than at a chosen frame.
--
-- The bow fire node (AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml) plays the release clip
-- Bob_RadBow_Release masked to the upper body, so firing composes over locomotion instead of
-- rooting the player. It brackets the shot with two anim variables this handler reads:
--   RadArcheryFiring   = true for the whole clip (Start..End) -- gates us to an actual fire
--   RadArcheryBowShot  = false at Start, true at TimePc 0.15 -- the release moment
-- That 0.15 is the same frame as the node's AttackCollisionCheck, so the thwip and the arrow
-- leaving are one event. If you retune the shot frame, move this cue with it. Firing on frame 1
-- was tried and read as slightly early. Expect about one extra tick of latency on top, since this
-- handler polls from OnPlayerUpdate rather than being driven by the event directly.
-- On the rising edge of (firing AND shot) we play the clip once. Gating on RadArcheryFiring means a
-- stale RadArcheryBowShot==true left over between shots (or on re-equip) never spuriously replays,
-- and the =false at Start is what re-arms this edge so rapid fire keeps making noise.
--
-- IMPORTANT: BowRelease is a custom file= clip (scripts/sounds/radarchery_sounds.txt ->
-- media/sound/BowReleaseSound.ogg). Custom file= clips must be played with character:playSoundLocal(),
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
local BOW_FIRE_SOUND = "BowRelease"

-- Edge flag: true once we've played the clip for the current shot. Keyed per player, not a bare
-- boolean, because two local split-screen players can both be mid-shot on the same tick; a shared
-- flag would have one player's rising edge suppress the other's (a missed thwip) or one player's
-- falling edge re-arm the other's already-played shot (a doubled thwip). Same per-player keying as
-- RadArcheryBowAnim.lua's lastSet.
local playedThisShot = {}

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

local function onPlayerUpdate(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()
    local shot = isBow(primary)
        and player:getVariableString(FIRING_VAR) == "true"
        and player:getVariableString(SHOT_VAR) == "true"

    if shot and not playedThisShot[player] then
        player:playSoundLocal(BOW_FIRE_SOUND)
        playedThisShot[player] = true
        if DEBUG then print("[RadArchery] bow fire sound -> " .. BOW_FIRE_SOUND) end
    elseif not shot then
        playedThisShot[player] = false
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
