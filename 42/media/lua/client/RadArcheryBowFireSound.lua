-- The bow thwip. Every bow sets SwingSound = null: the engine would route it through the
-- world-emitter path, which does not resolve custom file= clips, and fire it at the clip start
-- rather than on the release frame. Local player only. See animation-clips.md.

require "RadArcheryRegistry"

-- Debug: set true to trace each trigger in console.txt; false for release.
local DEBUG = false

local FIRING_VAR = "RadArcheryFiring"
local SHOT_VAR = "RadArcheryBowShot"
local BOW_FIRE_SOUND = "BowRelease"

-- Edge flag, keyed per player so one split-screen shot cannot suppress or double the other.
local playedThisShot = {}

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

local function onPlayerUpdate(player)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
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
