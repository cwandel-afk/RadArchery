-- Un-nock the arrow from a bow, giving back the arrow that is ACTUALLY in it.
--
-- Vanilla's ISUnloadBulletsFromFirearm builds the returned item from
-- self.gun:getAmmoType():getItemKey() (:75), inside a block gated `if not isClient()` (:73) --
-- so on a server it runs against the server's copy of the bow, whose AmmoType is permanently
-- the script value. Unloading a nocked hunting arrow handed back a carved one. A downgrade
-- rather than a duplication, but wrong, and it was live.
--
-- The server wrote RadArchery_loadedArrow during the nock, so the server can read it back here.
--
-- Same lua/shared/ requirement as RadArcheryNockAction -- see that file's header for why a
-- client-only timed-action class silently no-ops on a server.

require "TimedActions/ISUnloadBulletsFromFirearm"
-- initVars below falls back to ISReloadWeaponAction.setReloadSpeed for anything that is not a
-- bow. Vanilla leaves that cross-file dependency to load order; naming it here means a
-- reordering cannot turn it into a nil-index at world load. serverStart no longer calls
-- getReloadTime -- see its comment for why re-adding it would halve every un-nock.
require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
-- Owns WHERE the returned arrow goes -- the worn quiver ahead of the main inventory. Shared
-- with the rack door (RadArcheryRack.lua) so the two ways an arrow leaves a bow agree.
require "RadArcheryQuiverStow"

RadArcheryUnnockAction = ISUnloadBulletsFromFirearm:derive("RadArcheryUnnockAction")

function RadArcheryUnnockAction:new(character, gun)
    return ISUnloadBulletsFromFirearm.new(self, character, gun)
end

-- THE SILENT ONE. ISUnloadBulletsFromFirearm:initVars is exactly
-- `ISReloadWeaponAction.setReloadSpeed(self.character, false)` (:33-35), so without this
-- override the un-nock keeps the Reloading FIREARMS perk's speed while the nock uses the
-- Archery curve. The two share one clip and one pair of timing constants, so they would fall
-- out of step with each other -- and nothing is logged, in either deployment.
--
-- Same duration as the nock: UnloadBow.xml plays Bob_RadReload_Bow reversed off the same
-- ReloadSpeed variable, so this costs no second constant.
function RadArcheryUnnockAction:initVars()
    -- Kept rather than recomputed, for the reason RadArcheryNockAction:initVars spells out:
    -- serverStart needs the same figure, and re-deriving it there would read Perks.Archery
    -- outside setBowNockSpeed's nil-perk guard.
    local nockMs = RadArchery.setBowNockSpeed(self.character, self.gun)
    if nockMs == nil then
        -- LOUD ON PURPOSE, and not behind RadArchery.Debug. Reaching here means a weapon in
        -- the bow nock path is absent from RadArchery.BowNockMs, so it silently nocks at the
        -- vanilla RELOADING firearms perk instead of Archery -- the whole defect this feature
        -- exists to remove, wearing the face of a feature that simply does not work. It is
        -- also unreachable while tools/bow-reload-audit.py passes, which is exactly why it
        -- must announce itself rather than wait to be noticed: nothing on screen distinguishes
        -- a bow nocking on the wrong perk from one nocking on the right one.
        print("[RadArchery] WARNING: " .. tostring(self.gun and self.gun:getType()) ..
              " is not in RadArchery.BowNockMs -- nocking at the vanilla Reloading speed")
        ISReloadWeaponAction.setReloadSpeed(self.character, false)
    end
    self.nockMs = nockMs
end

-- WATCHDOG. Twin of RadArcheryNockAction's -- see that file's comment and
-- 2026-09-04-bow-nock-freeze-watchdog-plan.md for the mechanism. Keyed on isUnloading /
-- unloadFinished instead of isLoading / loadFinished, since UnloadBow.xml plays the same clip
-- reversed and schedules its own event under a different variable name.
function RadArcheryUnnockAction:update()
    ISUnloadBulletsFromFirearm.update(self)
    if self._radArcheryWatchdogStart
            and self.character:getVariableBoolean("isUnloading")
            and RadArchery.nockWatchdogExpired(self._radArcheryWatchdogStart, self.nockMs) then
        print("[RadArchery] WARNING: un-nock watchdog fired for "
            .. tostring(self.gun and self.gun:getType())
            .. " -- unloadFinished never arrived within "
            .. tostring((self.nockMs or 2300) + RadArchery.NockWatchdogMarginMs)
            .. " ms, aborting the un-nock instead of leaving the character stuck in it")
        self._radArcheryWatchdogStart = nil
        self:forceStop()
    end
end

-- Redirects the unload CLIP to UnloadBow.xml, which is LoadBow.xml's twin discriminated on
-- isUnloading and played reversed. Absorbs lua/client/RadArcheryBowUnload.lua, exactly as
-- RadArcheryNockAction:start absorbs RadArcheryBowReload.lua.
function RadArcheryUnnockAction:start()
    ISUnloadBulletsFromFirearm.start(self)
    self._radArcheryWatchdogStart = getTimestampMs()
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end

-- Only the ammo-returning branch is replaced; every other event is handed straight back to
-- vanilla. The body below is vanilla's (ISUnloadBulletsFromFirearm.lua:60-87) with ONE
-- substitution -- the item key comes from the bow's modData instead of its AmmoType. It has to
-- be copied rather than delegated-and-corrected, because delegating would add the wrong item
-- first and there is no clean way to take it back.
--
-- The `count` logic is kept faithful to vanilla even though every bow has MaxAmmo = 1 and
-- InsertAllBulletsReload = FALSE, so it always resolves to a single pass. Divergence here would
-- be a trap for whoever adds a multi-shot bow.
function RadArcheryUnnockAction:animEvent(event, parameter)
    if event ~= 'playReloadSound' or parameter == 'ejectAmmoStart' then
        ISUnloadBulletsFromFirearm.animEvent(self, event, parameter)

        -- STOP THE UN-NOCK ANIMATION PLAYING TWICE ON A SERVER. The twin of
        -- RadArcheryNockAction:animEvent, on the same clip, keyed on isUnloading instead of
        -- isLoading -- read that comment for the graph chain that replays the node.
        --
        -- Vanilla only sets unloadFinished once the bow reads empty (:88-94), and on an MP
        -- client the count does not reach zero until the server's sync lands. So the client
        -- reaches the end of the clip with the arrow still nominally nocked, does nothing,
        -- leaves isUnloading set, and the graph starts the clip over. That second pass is what
        -- was being seen; it ends only because the sync has arrived by the time IT finishes.
        --
        -- Clearing the variable ends the ANIMATION at the point single-player already ends it.
        -- The action itself still waits for the server, and the arrow is still returned
        -- server-side -- the block below is untouched.
        if event == 'unloadFinished' and isClient() then
            self.character:clearVariable("isUnloading")
        end
        return
    end

    -- Guards against looping animation events arriving after the unload has finished. Vanilla
    -- notes the same thing at :60-64, which is why this is not a PlaySound.
    if self.gun:getCurrentAmmoCount() <= 0 then return end

    if self.gun:getEjectAmmoSound() then
        self.character:playSound(self.gun:getEjectAmmoSound())
    end

    local count = 1
    if self.gun:isInsertAllBulletsReload() then
        count = self.gun:getCurrentAmmoCount()
    end

    if not isClient() then
        local arrow = RadArchery.loadedArrow(self.gun)
        local itemKey = arrow and arrow.item or "Base.CarvedArrow"
        while self.gun:getCurrentAmmoCount() > 0 do
            -- stowArrow owns the create, the destination and the MP sync together -- a worn
            -- quiver first, the main inventory otherwise. Read its header before splitting any
            -- of those three apart again; in particular it hands AddItem the OBJECT and
            -- confirms the add by counting, both of which used to be spelled out here.
            --
            -- The ammo count drops whether or not an arrow came back, exactly as before. A
            -- destination that refuses the arrow is not a reason to leave the bow nocked with
            -- the clip already played -- that would re-arm the animEvent guard at :89 and hang
            -- the action.
            RadArchery.stowArrow(self.character, itemKey)
            self.gun:setCurrentAmmoCount(self.gun:getCurrentAmmoCount() - 1)
            syncHandWeaponFields(self.character, self.gun)
            count = count - 1
            if count == 0 then break end
        end
    end

    self.unloadFinished = false
end

-- Match the server's timers to the clip instead of vanilla's 500 / 2300 ms
-- (ISUnloadBulletsFromFirearm.lua:37-41). 2300 against a 667 ms animation was the widest gap
-- in the mod, and every millisecond of it was a window for the graph to replay the un-nock.
--
-- NEITHER duration goes through getReloadTime any more. bowNockMs returns the real duration,
-- and UnnockReturnMs is a fixed "as good as immediately" stand-in for the single-player
-- behaviour of returning the arrow at m_Time = Start -- it is not a scaled figure, so scaling
-- it would only push it toward the completion it has to beat.
--
-- Faithful to vanilla serverStart apart from the two durations. Order matters and is not
-- arbitrary: the arrow has to be back in the inventory before unloadFinished is emulated, or
-- the count guard at :89 refuses to complete and the action waits for the next repeat.
function RadArcheryUnnockAction:serverStart()
    self:initVars()
    -- Same contract as the nock: initVars derived it, and the fallback is vanilla's own figure
    -- (ISUnloadBulletsFromFirearm.lua:40) for a bow the curve does not cover.
    emulateAnimEvent(self.netAction, RadArchery.UnnockReturnMs, "playReloadSound", nil)
    emulateAnimEvent(self.netAction, self.nockMs or 2300, "unloadFinished", nil)
end

-- The twin of RadArcheryNockAction:complete -- read that comment for the whole mechanism.
--
-- Gunworks wraps ISUnloadBulletsFromFirearm:complete with the same unguarded
-- Animations.CallAnimate (AnimationsHooks.lua:101-105), so an un-nock finishing also triggers the
-- synthetic setPrimaryHandItem(nil) hand swap and the spurious OnEquipPrimary pair.
--
-- No arrow is lost here the way it is on the nock -- by the time this runs the bow is already
-- empty, so RadArcheryUnequip's doors find nothing to return -- but the swap still rips the
-- off-hand out from under lua/client/RadArcheryNockedArrow.lua and fires two bogus equip events
-- for every un-nock. Vanilla ISUnloadBulletsFromFirearm:complete is likewise exactly
-- `return true` (:47-49), so closing the same door here costs nothing.
function RadArcheryUnnockAction:complete()
    return true
end
