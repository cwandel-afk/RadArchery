-- A BOW THAT IS NOT IN YOUR HAND DOES NOT HOLD AN ARROW -- AND ONE ARRIVING IN IT DOES NOT
-- EITHER.
--
-- Taking a nocked bow out of the primary hand returns the arrow and empties the bow, the same
-- way the un-nock action and the rack door do. A bow that arrives in the hand already carrying
-- one is emptied for the same reason: that arrow is stale state saved by an earlier session,
-- and no nock clip ever played for it. Added 2026-08-21; the arrival half the same day, after
-- the departure half alone was shown on a real server to fix every case except the first bow
-- equipped after a restart. See DOOR 1 / DOOR 2 in the handler.
--
-- WHY. Before this, a nocked bow kept getCurrentAmmoCount() == 1 across an unequip, and
-- re-equipping it put the character back in a state the mod's animation nodes cannot select
-- from: lua/client/RadArcheryNockedArrow.lua only claims the off-hand from OnPlayerUpdate and
-- OnEquipPrimary, so for the frames between the bow arriving in the hand and that handler
-- claiming the slot, the bow is a two-hand firearm with ammo and no display arrow -- vanilla's
-- rifle nodes need only `Weapon == firearm`, which every client computes for itself, and they
-- win. Reported 2026-08-21 as "vanilla animations get used when you equip a bow that is already
-- nocked". Removing the state removes the race outright, which is worth more than widening the
-- handler: there is no correct animation for "nocked bow that was just picked up", because the
-- nock clip never played.
--
-- It is also the honest behaviour. An arrow held on the string by a bow in a backpack is not a
-- thing, and the arrow was invisible to the player while it was there -- it did not show in the
-- quiver, could not be counted, and could not be crafted with.
--
-- THIS FILE IS lua/shared AND THE MUTATION IS GATED ON `not isClient()`, for the same reason
-- RadArcheryQuiverStow.lua is: the ammo count is the authoritative host's to change. In
-- multiplayer that host is the SERVER, and a dedicated server loads lua/client with
-- onlyChecksum = true (GameServer.java:1453) and never executes it. The event does reach the
-- server: EquipPacket.processServer calls setPrimaryHandItem on the server's own copy of the
-- player (EquipPacket.java:171-176), and setPrimaryHandItem triggers OnEquipPrimary
-- unconditionally once the item actually changes (IsoGameCharacter.java:3689-3720). The same
-- guard is what keeps this inert on an MP client, where OnEquipPrimary also fires for REMOTE
-- players via EquipPacket.processClient -- acting there would try to hand a second arrow to
-- somebody else's character out of our own client's copy of the world.
--
-- THE EVENT CARRIES THE NEW ITEM, NOT THE OLD ONE. triggerEvent("OnEquipPrimary", this,
-- leftHandItem) fires AFTER `this.leftHandItem = leftHandItem` (IsoGameCharacter.java:3718-3720),
-- so by the time Lua runs there is no way left to ask what was being held. Hence the table below.
-- Do not "simplify" this by scanning the inventory for a nocked bow instead: unequipping by
-- dragging the bow straight from the hand into a backpack moves the item and clears the hand in
-- an order this file does not control, so a scan of the main inventory can miss the very bow it
-- was called about. Remembering the object is order-independent.

require "RadArcheryRegistry"
-- Owns WHERE the returned arrow goes -- the worn quiver first, the main inventory as a fallback.
-- Shared with RadArcheryUnnockAction and ISRackFirearm:removeBullet so that all three ways an
-- arrow leaves a bow put it in the same place. See that file's header.
require "RadArcheryQuiverStow"

-- The bow each character currently holds, or nothing.
--
-- BOUNDED, not a cache: an entry exists only while that character's primary hand holds a bow,
-- and the first line of the handler clears it the moment anything else is equipped. The residual
-- case is a player who disconnects mid-draw, which strands one entry -- one dead IsoPlayer and
-- one dead bow -- until the server restarts. That is deliberate: the alternatives are a logout
-- event that does not exist in all three deployments, or storing the marker in the bow's modData,
-- which would persist the state into the save file and defeat the whole point of this file.
local lastBow = {}

-- "Is there an arrow on this bow's string, as far as THIS host is concerned?" Guards the method
-- as well as the value: a non-weapon reaching here would otherwise be a hard error, and this
-- runs on the server for every hand change every player makes.
local function nocked(bow)
    return bow ~= nil and bow.getCurrentAmmoCount ~= nil and bow:getCurrentAmmoCount() > 0
end

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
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
-- last nocked in it and RadArchery.loadedArrow documents both of its readings; the ammo count is
-- what says "an arrow is on the string", and that is the field being corrected here.
local function unnock(character, bow)
    local arrow = RadArchery.loadedArrow(bow)
    local landed = RadArchery.stowArrow(character, arrow and arrow.item or "Base.CarvedArrow")
    if landed == nil then
        print("[RadArchery] unequip: could not rebuild the nocked arrow for "
            .. tostring(bow:getType()) .. ", so the bow was left nocked rather than eating it")
        return false
    end

    bow:setCurrentAmmoCount(0)
    -- Push the emptied bow to the owning client. syncHandWeaponFields is a no-op unless
    -- GameServer.server (LuaManager.java:10252-10256), so single player pays nothing; without it
    -- an MP client keeps its own copy at 1 and goes on drawing the off-hand arrow for a bow the
    -- server has already emptied.
    syncHandWeaponFields(character, bow)
    if RadArchery.Debug then
        print("[RadArchery] unequip: un-nocked " .. tostring(bow:getType()))
    end
    return true
end

local function onEquipPrimary(character, item)
    if character == nil then return end

    local previous = lastBow[character]
    lastBow[character] = isBow(item) and item or nil

    -- The archer's own client is not the side that owns the ammo count; see the header.
    if isClient() then return end

    -- DOOR 1 -- a bow LEAVING the hand. The original case: taking a nocked bow out of the
    -- primary hand returns the arrow. Proven working on a real server, six unequips for six.
    if previous ~= nil and previous ~= item and nocked(previous) then
        unnock(character, previous)
    end

    -- DOOR 2 -- a bow ARRIVING in the hand ALREADY nocked. This is stale state from a PREVIOUS
    -- SESSION, and it is the half that made the bug survive the first fix.
    --
    -- InventoryItem.save writes currentAmmoCount whenever it is non-zero (:1774-1776) and load
    -- restores it (:2102), so nocked-ness persists across a save, a relog and a server restart.
    -- Door 1 can only ever prevent a bow ENTERING that state during a session; it is powerless
    -- against a bow that was already in it when the session began, because the mutation happened
    -- in a session that is over. That is exactly the reported symptom -- broken the first time
    -- after a restart, flawless every time after -- and it is what the server log showed:
    --     OnEquipPrimary new=CompoundBowGreen(ammo=1) remembered-previous=nil
    -- the bow walked into the hand already holding an arrow, with no unequip to have caught it.
    --
    -- A bow can never legitimately arrive here with ammo on it. The nock action only loads a bow
    -- that is ALREADY in the hand, and putting it there does not call setPrimaryHandItem, so no
    -- equip event fires across a nock. Ammo present on arrival therefore always means stale.
    --
    -- Un-nocking rather than trying to honour it is the same judgement the header makes for the
    -- pickup case: there is no correct animation for a nocked bow that was just equipped, because
    -- the nock clip never played for it. The arrow is not lost -- it goes back through stowArrow,
    -- the same door as the other three.
    if isBow(item) and item ~= previous and nocked(item) then
        unnock(character, item)
    end
end

Events.OnEquipPrimary.Add(onEquipPrimary)
