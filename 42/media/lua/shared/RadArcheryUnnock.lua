-- Taking the arrow off a bow's string DIRECTLY -- no timed action, no animation.
--
-- Extracted from RadArcheryUnequip.lua on 2026-08-24, unchanged, because a second door now
-- needs it: going prone with Lethal Stealth installed. See
-- planning/2026-08-24-prone-bow-design.md section 6.
--
-- ============================ WHY THERE ARE TWO UN-NOCKS ============================
-- RadArchery.unnock (lua/shared/RadArcheryRack.lua) QUEUES RadArcheryUnnockAction -- the
-- player-facing un-nock, with its clip and its 467 ms timer. That is the right door for the
-- radial slice and for the rack key.
--
-- RadArchery.unnockNow (here) mutates immediately. It is the right door when there is no
-- animation to play and no player intent to honour: a bow leaving the hand, a bow arriving
-- already nocked from a previous session, and a player lying down.
--
-- FOR PRONE THE QUEUED DOOR IS NOT MERELY WRONG, IT IS BLOCKED. Lethal Stealth overwrites
-- ISTimedActionQueue.add (LTSProneTimedActionsController.lua) and denies any action whose Type
-- is absent from RET_LTS.validTimedActionsOnPronePositionTypes -- the default for an unlisted
-- action is deny, and neither RadArcheryNockAction nor RadArcheryUnnockAction is in that table.
-- Queueing while prone silently enqueues nothing and says "I can't do this".
--
-- The two names differ by four letters, which is a hazard; each header points at the other.
--
-- lua/shared, NOT lua/client: RadArcheryProneCommand.lua and RadArcheryUnequip.lua both call
-- this from the authoritative host, which in multiplayer is the SERVER, and a dedicated server
-- loads lua/client with onlyChecksum = true (GameServer.java:1453) and never executes it.

require "RadArcheryRegistry"
-- Owns WHERE the returned arrow goes -- the worn quiver first, the main inventory as a
-- fallback. Shared with RadArcheryUnnockAction and ISRackFirearm:removeBullet so that every
-- way an arrow leaves a bow puts it in the same place. See that file's header.
require "RadArcheryQuiverStow"

-- "Is there an arrow on this bow's string, as far as THIS host is concerned?" Guards the
-- method as well as the value: a non-weapon reaching here would otherwise be a hard error, and
-- this runs on the server for every hand change every player makes.
function RadArchery.isNocked(bow)
    return bow ~= nil and bow.getCurrentAmmoCount ~= nil and bow:getCurrentAmmoCount() > 0
end

-- Empty `bow` and give the arrow back. Returns true if the bow ended up empty.
--
-- THE AMMO COUNT IS ZEROED ONLY IF THE ARROW ACTUALLY LANDED SOMEWHERE. stowArrow returns the
-- container it used, or nil when instanceItem could not build the arrow at all -- a broken
-- registry entry, which the audits are supposed to make impossible. Zeroing regardless would
-- delete the arrow to tidy up a state the player cannot see, and this mod's rule is that a
-- failure must leave the loud symptom rather than a quiet loss.
--
-- RadArchery_loadedArrow is deliberately NOT cleared. The key is the bow's memory of what was
-- last nocked in it and RadArchery.loadedArrow documents both of its readings; the ammo count
-- is what says "an arrow is on the string", and that is the field being corrected here.
--
-- CALLERS MUST BE THE AUTHORITATIVE HOST. stowArrow instanceItem()s a real arrow, so calling
-- this on an MP client conjures one the server has no record of. Both callers gate on
-- `not isClient()` or send a command instead; do not add one that does neither.
function RadArchery.unnockNow(character, bow)
    local arrow = RadArchery.loadedArrow(bow)
    local landed = RadArchery.stowArrow(character, arrow and arrow.item or "Base.CarvedArrow")
    if landed == nil then
        print("[RadArchery] unnockNow: could not rebuild the nocked arrow for "
            .. tostring(bow:getType()) .. ", so the bow was left nocked rather than eating it")
        return false
    end

    bow:setCurrentAmmoCount(0)
    -- Push the emptied bow to the owning client. syncHandWeaponFields is a no-op unless
    -- GameServer.server (LuaManager.java:10252-10256), so single player pays nothing; without
    -- it an MP client keeps its own copy at 1 and goes on drawing the off-hand arrow for a bow
    -- the server has already emptied.
    syncHandWeaponFields(character, bow)
    if RadArchery.Debug then
        print("[RadArchery] unnockNow: un-nocked " .. tostring(bow:getType()))
    end
    return true
end
