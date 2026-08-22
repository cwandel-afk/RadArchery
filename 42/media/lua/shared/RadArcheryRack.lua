-- THE RACK DOOR: pressing 'x' with a bow in hand.
--
-- 'x' is bound to "Rack Firearm" (vanilla shared/keyBinding.lua:84), which fires
-- Events.OnPressRackButton -> ISReloadWeaponAction.OnPressRackButton (:387-406) -> ISRackFirearm.
-- Bows ship HaveChamber = FALSE, so a nocked bow satisfies canRack's no-chamber branch
-- (ISReloadWeaponAction.lua:33-35) and rackBullet takes its `else` at :69-77, which calls
-- removeBullet -- and removeBullet builds the returned item from
-- self.gun:getAmmoType():getItemKey() (ISRackFirearm.lua:82-87).
--
-- THAT IS THE SAME DEFECT RadArcheryUnnockAction WAS WRITTEN TO FIX, THROUGH A SECOND DOOR.
-- Read that file's header: the AmmoType of every bow is permanently the script value
-- radarchery:carved_arrow, because RadArcheryBow.lua stopped rebinding the live AmmoType on
-- 2026-08-13 (see its header for why rebinding could never work on a server). So racking a bow
-- with a hunting arrow nocked handed back a CARVED arrow -- silently, in every deployment,
-- single-player included. Reported and fixed 2026-08-20.
--
-- This file does THREE things, on purpose, because the door has more than one handle.
-- If you are here to delete something, read item 3 first -- it is the one that looks
-- optional and is not.
--
--   1. THE ROUTING. For a bow the rack button queues RadArcheryUnnockAction instead of
--      ISRackFirearm, so 'x' becomes byte-identical to the radial's un-nock slice -- the arrow
--      that is actually nocked, the UnloadBow clip, and RadArchery.BowActionEndMs timing.
--      Without it 'x' also played the wrong ANIMATION: ISRackFirearm:start seeds
--      WeaponReloadType from the item script (:20), and every bow declares handgun, so the
--      character un-nocked a bow using vanilla's UnloadHandgun clip.
--
--   2. THE ITEM SOURCE. ISRackFirearm:removeBullet is corrected for a bow regardless. The
--      routing only covers the key; vanilla reaches the same action from the inventory context
--      menu's "Unload Round From <bow>" (ISInventoryPaneContextMenu.lua:1904-1906) and from the
--      radial's CRack slice (ISFirearmRadialMenu.lua:216-220). Those doors are NOT re-routed --
--      the context-menu one can fire on a bow that is not even in hand -- so the correction is
--      the backstop under all of them at once.
--
--   3. THE JAM ESCAPE, AND IT IS DORMANT BY DESIGN. The routing in (1) has to step aside for a
--      jammed bow and hand it to vanilla, or a jam cannot be cleared at all. Today that branch
--      NEVER RUNS -- all 19 bows ship JamGunChance = 0 and cannot jam -- so it reads like dead
--      code and it is not. It is a guard against a one-character change in a DIFFERENT file
--      (any bow script) silently making this mod unplayable. THE COMMENT DEFENDING IT LIVES
--      INSIDE THE BRANCH, so deleting the branch deletes its own defence: that is why it is
--      also written here, and why tools/arrow-selection-audit.py fails when the branch is gone.
--      If this list ever has only two items again, something was removed that should not have
--      been -- go and read git log for this file before assuming otherwise.
--
-- WHY lua/shared AND NOT lua/client. rackBullet -> removeBullet runs under `if not isClient()`
-- (ISRackFirearm.lua:154-166), i.e. on the SERVER in multiplayer, and a dedicated server loads
-- lua/client with onlyChecksum = true (GameServer.java:1453) -- it never executes. The same trap
-- that put both timed-action classes in lua/shared/TimedActions/ puts this here. The listener
-- swap rides along in the same file: Events.OnPressRackButton is only ever fired by client key
-- input, so registering it server-side is inert, and keeping both halves of the rack story in
-- one file is worth more than shaving a dead listener.
--
-- The server can answer the question because the server is the side that wrote the answer:
-- RadArcheryNockAction:loadAmmo sets RadArchery_loadedArrow inside vanilla's own
-- `if not isClient()` insert branch.

require "TimedActions/ISReloadWeaponAction"
require "TimedActions/ISRackFirearm"
require "TimedActions/RadArcheryUnnockAction"
require "RadArcheryRegistry"
-- Owns WHERE the returned arrow goes. Shared with RadArcheryUnnockAction so this door and that
-- one cannot disagree -- see the note on removeBullet below.
require "RadArcheryQuiverStow"

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

-- THE ONE PLACE THAT STARTS AN UN-NOCK. Both doors call this: the radial slice, via
-- RadArcheryArrowSelect.unnock, and the rack button below. Two copies of these two lines would
-- be two things to keep in step, and this mod's whole failure history is things that drifted
-- apart quietly.
--
-- The ammo guard is not decoration: RadArcheryUnnockAction inherits vanilla's animEvent count
-- check (ISUnloadBulletsFromFirearm.lua:60-64), and queueing an un-nock on an empty bow leaves
-- an action that returns nothing while the character plays the clip.
function RadArchery.unnock(character, bow)
    if not (character and bow) then return end
    if bow:getCurrentAmmoCount() <= 0 then return end
    ISTimedActionQueue.add(RadArcheryUnnockAction:new(character, bow))
end

-- ---------------------------------------------------------------------------
-- 2. The item source.
-- ---------------------------------------------------------------------------
-- Captured ONCE. /reloadalllua re-runs vanilla's ISRackFirearm.lua before this file, restoring
-- the original, and `/reloadlua "RadArcheryRack.lua"` re-runs this file while our wrapper is
-- installed. The `or` keeps the first capture in both cases, so the wrapper can never end up
-- wrapping itself -- which would recurse until the stack blew, on a keypress.
RadArchery._vanillaRemoveBullet = RadArchery._vanillaRemoveBullet or ISRackFirearm.removeBullet

-- Firearms are handed straight back to vanilla. Nothing in this file may change how a firearm
-- racks.
--
-- The bow branch is vanilla's body (:82-87) with TWO substitutions: the item key comes from the
-- bow's modData instead of its AmmoType, and the destination comes from RadArchery.stowArrow
-- instead of being the main inventory unconditionally. Same substitutions, same reasons and same
-- fallback as RadArcheryUnnockAction:animEvent -- the two must agree, because they are the two
-- ways one arrow comes back out of one bow. Sharing stowArrow is what makes the second of them
-- agree by construction rather than by inspection.
function ISRackFirearm:removeBullet()
    if not isBow(self.gun) then
        return RadArchery._vanillaRemoveBullet(self)
    end

    local arrow = RadArchery.loadedArrow(self.gun)
    RadArchery.stowArrow(self.character, arrow and arrow.item or "Base.CarvedArrow")
end

-- ---------------------------------------------------------------------------
-- 1. The routing.
-- ---------------------------------------------------------------------------
-- REASSIGNING ISReloadWeaponAction.OnPressRackButton WOULD BE A SILENT NO-OP. Vanilla registers
-- it with Events.OnPressRackButton.Add(ISReloadWeaponAction.OnPressRackButton) at
-- ISReloadWeaponAction.lua:541, and Add stores the FUNCTION VALUE as it was at that moment.
-- Overwriting the field afterwards leaves the event holding the original: the reassignment reads
-- as installed, nothing errors, and 'x' still racks. The listener has to be swapped by
-- reference, which is the same discipline RadArcheryXP.lua's install() uses on OnWeaponHitXp.
local function installRackHook()
    -- Idempotent under /reloadlua, and deliberately NOT guarded on an "already installed"
    -- boolean: /reloadalllua re-runs vanilla's ISReloadWeaponAction.lua too, which re-adds its
    -- own listener. A guard that made us skip would leave vanilla registered alongside our
    -- wrapper and 'x' would un-nock AND rack. Removing by stored reference has neither problem;
    -- Remove on a listener that is not registered is a no-op.
    if RadArchery._rackHook then
        Events.OnPressRackButton.Remove(RadArchery._rackHook)
        RadArchery._rackHook = nil
    end

    local vanilla = ISReloadWeaponAction and ISReloadWeaponAction.OnPressRackButton
    if not vanilla then
        -- Install NOTHING rather than half of it. Adding our listener without being able to
        -- remove vanilla's would leave both registered, and a bow would un-nock and rack on one
        -- keypress. The removeBullet correction above is unaffected and still returns the right
        -- arrow through every door, so this degrades to "the animation is wrong", not to the bug.
        print("[RadArchery] rack hook NOT installed: ISReloadWeaponAction.OnPressRackButton was "
            .. "not found, so vanilla's listener could not be removed. 'x' still returns the "
            .. "nocked arrow, but un-nocks using the handgun clip. A game patch probably renamed "
            .. "that function.")
        return
    end

    Events.OnPressRackButton.Remove(vanilla)

    -- VANILLA'S GUARDS, IN VANILLA'S ORDER (:387-406), with one branch deliberately not
    -- reproduced: the `shift and gun:isSelectFire()` fire-mode cycle at :388-392.
    -- HandWeapon.isSelectFire is `fireModePossibilities.size() > 1` (verified against
    -- projectzomboid.jar), and all 19 bows declare FireModePossibilities = Single, so that
    -- branch is structurally unreachable for a bow -- not silently dropped.
    RadArchery._rackHook = function(player, gun, shift)
        if not isBow(gun) then
            return vanilla(player, gun, shift)
        end

        -- A JAMMED BOW GOES BACK TO VANILLA, AND WITHOUT THIS IT IS UNRECOVERABLE.
        -- This is item 3 of the three in the file header. DO NOT DELETE IT.
        --
        -- DORMANT ON PURPOSE, AND NOT DEAD CODE. All 19 bows ship JamGunChance = 0, so
        -- isJammed() is false today and this branch never runs. Every reason to delete it is
        -- therefore true and irrelevant: it is unreachable, it is untested in play, and it
        -- guards a state the mod does not currently produce. It stays because the day somebody
        -- raises that field in a bow script -- as happened on 2026-08-21 -- the trap below arms
        -- itself instantly and silently, and the symptom it produces is indistinguishable from
        -- the bug that was being hunted at the time. tools/arrow-selection-audit.py fails if
        -- this branch is removed, precisely because it reads as deletable; if that audit is
        -- telling you about a jammed-bow branch, THIS is the code it wants back.
        --
        -- checkJam runs AFTER the shot's ammo decrement (ISReloadWeaponAction.lua:509-520), so a
        -- bow always jams EMPTY. Both of the player's keys then dead-end:
        --   * 'R' -> BeginAutomaticReload takes its no-magazine branch and returns at
        --     `if gun:isJammed() then return end` (:358-360). Nothing happens.
        --   * 'x' -> here. canRack answers TRUE on the jam (:21-23), but RadArchery.unnock
        --     refuses an empty bow, so the hook queues NOTHING. Nothing happens.
        -- The only doors left are the radial's Unjam slice and the inventory context menu --
        -- which is EXACTLY the "cannot reload, hold R and it comes back" report this was
        -- investigated under. Enabling JamGunChance without this line manufactures that symptom.
        --
        -- Vanilla's ISRackFirearm is the right destination and not merely a fallback: bows are
        -- HaveChamber = FALSE, so rackBullet takes its else branch (:69-77), which skips
        -- removeBullet while jammed and ends in an unconditional setJammed(false). One press,
        -- one clear, no roll, and no arrow conjured. checkUnJam's dice only ever apply to
        -- chambered weapons (:48-53).
        --
        -- ACCEPTED WART: this plays vanilla's UnloadHandgun clip, because ISRackFirearm:start
        -- seeds WeaponReloadType from the item script (:20) and every bow declares handgun. That
        -- is the animation defect the routing below exists to avoid, tolerated here because a
        -- jam is rare and being able to clear it beats it looking right.
        if gun:isJammed() then
            return vanilla(player, gun, shift)
        end

        if ISReloadWeaponAction.disableReloading then return end

        -- canRack rather than a bare ammo test, to stay on vanilla's footing. Past the jam
        -- branch above it reduces to "an arrow is nocked": HaveChamber = FALSE removes all three
        -- chamber branches, and ManuallyRemoveSpentRounds = FALSE means spent rounds never
        -- accumulate.
        if not ISReloadWeaponAction.canRack(gun) then return end

        -- Vanilla cancels an in-progress load when you press rack (:402-404). Its
        -- `not gun:isRoundChambered()` half is constantly true for a chamberless bow, so this is
        -- the same condition. Pressing 'x' mid-nock therefore cancels the nock: the queue is
        -- cleared, and RadArchery.unnock then finds the bow still empty and queues nothing. The
        -- arrow is not lost -- RadArcherySelect.nock only moves it to the main inventory, and it
        -- does not enter the bow until loadAmmo.
        if player:getVariableBoolean("isLoading") then
            ISTimedActionQueue.clear(player)
        end

        RadArchery.unnock(player, gun)
    end

    Events.OnPressRackButton.Add(RadArchery._rackHook)
end

installRackHook()
