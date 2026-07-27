-- Bow fire movement lock.
--
-- Roots the local player for the duration of the bow FIRE animation, then frees movement so they can
-- resume whatever they were doing. The full-body bow fire node
-- (AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml) brackets its clip with SetVariable events
-- RadArcheryFiring=true (clip Start) / =false (clip End). This handler reads that variable each tick
-- and toggles setBlockMovement.
--
-- Never-strand guarantees: we only ever clear a block WE set (weBlockedMovement), we release on any
-- tick the player is not firing a bow, AND a safety tick-cap (MAX_LOCK_TICKS) force-releases even if
-- the End event is somehow missed (interruption, unequip mid-fire, death). Local player only.
--
-- Mirrors the movement-lock API proven by the earlier (removed) RadArcheryBowAim.lua.

require "RadArcheryRegistry"

-- Debug: set true to trace lock/release in console.txt; false for release.
local DEBUG = false

local FIRING_VAR = "RadArcheryFiring"
-- OnPlayerUpdate runs every frame, so this cap must stay ABOVE the fire clip's frame count or it
-- would pre-empt the normal End-event release mid-shot. Bob_BowFire is ~2.5s (~360 frames @144fps);
-- 600 leaves margin up to ~240fps. It is only a never-strand fallback; the primary release is
-- RadArcheryFiring=false at the clip End (guaranteed, since m_EarlyTransitionOut=false plays it fully).
local MAX_LOCK_TICKS = 600

local weBlockedMovement = false
local lockedTicks = 0

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

local function onPlayerUpdate(player)
    if player ~= getPlayer() then return end

    local primary = player:getPrimaryHandItem()
    local firing = isBow(primary) and player:getVariableString(FIRING_VAR) == "true"

    if firing and not weBlockedMovement then
        player:setBlockMovement(true)
        weBlockedMovement = true
        lockedTicks = 0
        if DEBUG then print("[RadArchery] bow fire: movement blocked") end
    elseif weBlockedMovement then
        lockedTicks = lockedTicks + 1
        if (not firing) or lockedTicks > MAX_LOCK_TICKS then
            player:setBlockMovement(false)
            weBlockedMovement = false
            if DEBUG then print("[RadArchery] bow fire: movement released (ticks=" .. lockedTicks .. ")") end
        end
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
