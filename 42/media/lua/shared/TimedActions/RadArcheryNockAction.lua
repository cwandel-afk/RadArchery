-- Nock a chosen arrow into a bow -- RadArchery's replacement for vanilla's "load rounds" path.
--
-- WHY THIS CLASS EXISTS. A weapon has exactly one AmmoType, and that field is neither synced
-- (SyncHandWeaponFieldsPacket carries no ammoType, :29-70) nor saved (HandWeapon.save writes
-- none, :1612-1730). RadArchery needs six arrows on one bow. Until 2026-08-13 the mod rebound
-- the LIVE AmmoType from client Lua, which works in single-player and cannot work on a server:
-- ISReloadWeaponAction:serverStart -> initVars looks the ammo up by getAmmoType():getItemKey()
-- (:123-126) against the SERVER's copy of the bow, which still holds the script value, finds
-- nothing, and forceCompletes (:167-169). Only carved arrows ever loaded. Single-player never
-- runs serverStart, which is why it never reproduced locally.
--
-- The chosen arrow rides across as a CONSTRUCTOR PARAMETER instead. NetTimedAction.set walks the
-- named parameters of new() and serialises the same-named field off the action object (:41-52);
-- the server rebuilds the action by calling RadArcheryNockAction.new(...) with them (:150-168).
-- No packet of our own, and no ordering to get wrong.
--
-- THREE THINGS HERE ARE LOAD-BEARING AND EVERY ONE OF THEM FAILS SILENTLY:
--   * This file is in lua/shared/, NOT lua/client/. NetTimedAction.parse resolves the class
--     server-side with LuaManager.get(type) (:150); a client-only class leaves action = null and
--     the reload simply never happens on the server.
--   * The derive() name must match the global name, because NetTimedAction.set reads the type
--     off the metatable's "Type" field (:38), which ISBaseObject:derive is what sets.
--   * new()'s parameter `arrowType` must have the same name as the field `o.arrowType`. The
--     serialiser pairs them BY NAME. Rename one and nil crosses to the server: multiplayer
--     breaks, single-player does not, and nothing is logged.
-- tools/arrow-selection-audit.py checks all three.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
-- setBowNockSpeed reads the worn quiver. RadArcheryQuiverStow requires the registry, so the
-- registry cannot require it back -- the dependency is named here instead of left to load order.
require "RadArcheryQuiverStow"

RadArcheryNockAction = ISReloadWeaponAction:derive("RadArcheryNockAction")

function RadArcheryNockAction:new(character, gun, arrowType)
    local o = ISReloadWeaponAction.new(self, character, gun)
    o.arrowType = arrowType
    return o
end

-- Find the CHOSEN arrow rather than the bow's AmmoType. This one substitution is the entire
-- multiplayer fix: both sides hold self.arrowType, so the server's lookup finds the same arrow
-- the player picked. Everything else matches vanilla initVars (ISReloadWeaponAction.lua:118-132)
-- exactly -- same getItemCountRecurse, same getSomeType, same self.bullets / self.ammoCount
-- contract -- so update() and loadAmmo() need no change to their arithmetic.
function RadArcheryNockAction:initVars()
    -- NOCK SPEED IS OURS, NOT THE RELOADING PERK'S. Vanilla setReloadSpeed computes
    -- 0.8 + Perks.Reloading * 0.10 (:81), so a character who never touched a bow but maxed the
    -- FIREARMS reloading skill nocked arrows 2.25x faster than a maxed archer. Same defect
    -- archery-skill-aiming.md fixed for accuracy, arriving through a different door.
    --
    -- This runs on BOTH sides -- start() calls it on the client, serverStart() on the server --
    -- so each host computes from its own copy and they agree, because perk levels and worn items
    -- are synced. It must run before setActionAnim (:56-57): AnimLayer.startLiveNodeTracks samples
    -- ReloadSpeed when the track starts (:913), not continuously.
    --
    -- Falls back to vanilla for anything not in RadArchery.BowNockMs. Inert beats confidently
    -- wrong; tools/bow-reload-audit.py is what catches a missing bow.
    -- THE DURATION IS KEPT, NOT RECOMPUTED. serverStart needs the same figure, and deriving it
    -- a second time there would read Perks.Archery raw -- outside setBowNockSpeed's nil-perk
    -- guard. Perks.Archery is dropped whenever 42/media/perks.txt fails to parse, with only a
    -- debug-log warning (CustomPerks.java:98-123), and getPerkLevel(nil) throws. One derivation,
    -- both users, one guard.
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

    if not self.arrowType then return end

    local inv = self.character:getInventory()
    local ammoCount = math.min(inv:getItemCountRecurse(self.arrowType),
                               self.gun:getMaxAmmo() - self.gun:getCurrentAmmoCount())
    if ammoCount <= 0 then return end

    local bullets = inv:getSomeType(self.arrowType, ammoCount)
    if bullets and not bullets:isEmpty() then
        self.bullets = bullets
        self.ammoCount = ammoCount
    end
end

-- Record WHICH arrow is in the bow, in the same breath as the ammo count.
--
-- ORDER MATTERS: the key is set BEFORE delegating, because the syncHandWeaponFields call inside
-- vanilla's loadAmmo (:244) is what carries modData down to the client
-- (SyncHandWeaponFieldsPacket:97, 219-227). Set it afterwards and the client does not learn what
-- it is holding until the next sync, if one ever comes.
--
-- In multiplayer vanilla gates the insertion `if not isClient()` (:199), so this runs
-- server-side, which is exactly what is wanted -- the server is the side whose modData survives.
-- The key is never cleared; see RadArchery.loadedArrow for the two readings it carries.
function RadArcheryNockAction:loadAmmo()
    if self.arrowType then
        self.gun:getModData().RadArchery_loadedArrow = self.arrowType
    end
    ISReloadWeaponAction.loadAmmo(self)
end

-- WATCHDOG. See 2026-09-04-bow-nock-freeze-watchdog-plan.md for the full chain this guards
-- against: a missing/unregistered Bob_RadReload_Bow clip means loadFinished never arrives, and
-- nothing else in the engine time-bounds a single-player client for that at all (getDuration()
-- is permanently -1, so BaseAction.finished() can never become true on its own). This converts
-- that permanent freeze into a failed nock a few seconds later, on every deployment, using
-- nothing but a wall-clock timestamp -- it does not know or care WHY loadFinished didn't
-- arrive, which is deliberate: it is a backstop against this documented engine failure mode,
-- not a fix for one specific cause of it.
--
-- isLoading is the same guard the animEvent handlers key on: once loadAmmo() (or a real
-- forceComplete/forceStop) has run, isLoading is already false and this has nothing to do.
-- Checked every tick rather than once, so a watchdog that already fired cannot fire twice for
-- the same action.
function RadArcheryNockAction:update()
    ISReloadWeaponAction.update(self)
    if self._radArcheryWatchdogStart
            and self.character:getVariableBoolean("isLoading")
            and RadArchery.nockWatchdogExpired(self._radArcheryWatchdogStart, self.nockMs) then
        print("[RadArchery] WARNING: nock watchdog fired for "
            .. tostring(self.gun and self.gun:getType())
            .. " -- loadFinished never arrived within "
            .. tostring((self.nockMs or 1000) + RadArchery.NockWatchdogMarginMs)
            .. " ms, aborting the reload instead of leaving the character stuck in it")
        self._radArcheryWatchdogStart = nil
        self:forceStop()
    end
end

-- Bows keep WeaponReloadType = handgun on the item script so the reload LOGIC stays vanilla;
-- only the anim variable is redirected, which is what selects
-- AnimSets/player/actions/LoadBow.xml. This absorbs what lua/client/RadArcheryBowReload.lua did
-- by wrapping the vanilla action -- unnecessary now that bows have an action class of their own,
-- and better here, where it cannot affect a firearm.
function RadArcheryNockAction:start()
    ISReloadWeaponAction.start(self)
    self._radArcheryWatchdogStart = getTimestampMs()
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end

-- STOP THE NOCK ANIMATION PLAYING TWICE ON A SERVER.
--
-- Vanilla puts its ENTIRE loadFinished branch behind `if not isClient()` (:199), because on a
-- server the ammo is the server's business. The side effect is that an MP client reaches the end
-- of the nock clip and does nothing at all: isLoading is never cleared and the action is not
-- completed. Single-player clears isLoading inside loadAmmo (:248) at that exact moment, which
-- is why this never reproduced locally -- the same shape of blind spot as the AmmoType bug in
-- the header above.
--
-- What the graph does with those leftovers, all verified against projectzomboid.jar:
--   1. LoadBow.xml sets m_EarlyTransitionOut, so LiveAnimNode.addMainTrack arms
--      triggerOnNonLoopedAnimFadeOutEvent (:351-359) and the clip's End event fires one
--      blend-out early (AnimationTrack.java:425-431).
--   2. Delivering it flips that node's transitioningOut flag (LiveAnimNode.java:531-538,
--      enabled by default -- Animation.java:12).
--   3. AnimLayer.findLiveNode refuses to reuse a transitioningOut node (:889-905), so
--      getOrCreateLiveNode allocates a fresh one and startLiveNodeTracks replays the clip from
--      zero (:875-887) -- because LoadBow's conditions ALL still pass, isLoading among them.
--   4. The replay runs until the server finally completes the action, which is why the fix is
--      not just matching serverStart's timer to the clip: shortening the server timer alone
--      leaves a 200 ms stub of a second nock. This is the half that actually stops it.
--
-- RadArcheryUnnockAction:animEvent is the same fix on the same clip, keyed on isUnloading.
--
-- Clearing isLoading breaks condition 3 -- the node cannot be re-entered, so there is no second
-- clip. Ammo is deliberately NOT touched: the server still owns the insert, and the action still
-- ends when the server completes the netAction. This only ends the ANIMATION, on the client,
-- at the same instant single-player already ends it.
function RadArcheryNockAction:animEvent(event, parameter)
    ISReloadWeaponAction.animEvent(self, event, parameter)
    if event == 'loadFinished' and isClient() then
        self.character:clearVariable("isLoading")
    end
end

-- Complete the nock when the CLIP ends, not at vanilla's hardcoded 1000 ms (:180).
--
-- NOT WRAPPED IN ISReloadWeaponAction.getReloadTime, and that is the whole point. bowNockMs
-- returns the REAL duration in milliseconds; getReloadTime divides by ReloadSpeed (:69-72),
-- which would halve every nock. Vanilla needs that divide because its constants are speed-1.0
-- durations. Ours are not.
--
-- The client reaches the same instant by a different road: the node plays at ReloadSpeed, set
-- in initVars, and AnimationTrack fires the end event one blend-out early
-- (:425-431). Because bowNockSpeed DERIVES the speed from this duration, the two land on the
-- same millisecond at every skill level -- see its comment for the algebra. The arrangement
-- this replaced agreed only at speed 1.0.
--
-- Faithful to vanilla serverStart (:163-182) apart from the duration. The ejectSpentRounds and
-- `not self.bullets -> forceComplete` guard are what make an MP nock terminate at all when the
-- chosen arrow cannot be found server-side; dropping either would hang the action.
function RadArcheryNockAction:serverStart()
    self:initVars()
    if isServer() then
        self:ejectSpentRounds()
        if not self.bullets then
            self.netAction:forceComplete()
        end
    end
    -- self.nockMs was derived by initVars on the line above. It is nil only for a bow missing
    -- from RadArchery.BowNockMs, which tools/bow-reload-audit.py fails on -- so the fallback is
    -- unreachable while that audit passes, and exists so an unlisted bow nocks at vanilla speed
    -- rather than hanging the player on a loadFinished that never arrives. Vanilla's own figure
    -- (ISReloadWeaponAction.lua:180) is the right one there: initVars gave that bow vanilla's
    -- ReloadSpeed, so vanilla's timing contract is the one its clip is playing under.
    emulateAnimEvent(self.netAction, self.nockMs or 1000, "loadFinished", nil)
end

-- KEEP OTHER MODS' FIREARM-RELOAD COSMETICS OFF THE BOW. Added 2026-08-22.
--
-- THE BUG THIS FIXES. With Gunworks Framework (SWMG) + Guns of Marz installed, pressing R nocked
-- an arrow and then instantly un-nocked it: the animation played, no arrow reached the off-hand,
-- and the bow read empty and could not be fired. Reported after 1.5, reproduced in SINGLE PLAYER.
-- Traced with a probe that logged ammo either side of every method:
--
--     loadAmmo AFTER   ammo=1/1        <- our nock succeeded
--     complete ENTER   ammo=1/1
--     EQUIP new=nil       secondary=NockedArrowHunting
--     EQUIP new=CarvedBow secondary=nil
--     complete EXIT    ammo=0/1        <- something emptied the bow inside complete()
--
-- The chain. Gunworks wraps ISReloadWeaponAction:complete (AnimationsHooks.lua:24-31) and calls
-- Animations.CallAnimate unconditionally. CallAnimate has two halves (Animations.lua:106-109) and
-- only the FIRST is guarded: CallAnimationFunction returns early for a weapon it has not
-- registered, but CallSyncHandWeaponFields has no guard at all and runs for every ranged weapon
-- in the game. It does setPrimaryHandItem(nil) -> setSecondaryHandItem(nil) ->
-- setPrimaryHandItem(weapon) -> setSecondaryHandItem(weapon) to force a model refresh.
--
-- setPrimaryHandItem fires OnEquipPrimary (IsoGameCharacter.java:3689-3720), and RadArchery
-- rightly treats a bow leaving the hand as reason to return its arrow -- see the DOOR 1 / DOOR 2
-- comments in lua/shared/RadArcheryUnequip.lua. Those doors cannot tell a synthetic hand swap
-- from a real one, so the mod un-nocked the arrow it had just nocked, one line after nocking it.
--
-- WHY OVERRIDE RATHER THAN GUARD THE UNEQUIP DOORS. The doors are correct; the reload finishing
-- is simply not a hand change and our action has no business on a firearm-cosmetics hook. Vanilla
-- ISReloadWeaponAction:complete is exactly `return true` (:188-190), so this override is
-- byte-faithful and loses nothing -- there is no vanilla behaviour to preserve here.
--
-- WHY IT MUST BE A DEFINITION ON THIS CLASS, NOT A CAPTURED ORIGINAL. RadArcheryNockAction is a
-- derive() of ISReloadWeaponAction, so an undefined method resolves through the metatable AT CALL
-- TIME and reaches whatever the last-loading mod left on the base table. That is why the bug is
-- load-order INDEPENDENT and why reordering the mods does not fix it: whether RadArchery loads
-- before or after Gunworks, the lookup still lands on Gunworks' wrapper. Capturing the original
-- into a local at file scope would "work" only while RadArchery loads first, and would silently
-- re-break the moment it did not. Defining the method here ends the lookup at this table for
-- every load order and every wrapping mod, present or future.
--
-- Gunworks is not doing anything unreasonable; it simply cannot know a bow is on its hook. Its
-- own equip listener is protected from the same swap by a GW_SkipEquipRestoreCount marker it sets
-- in MarkSkipEquipRestore -- proof that the synthetic events are known to be disruptive.
--
-- tools/arrow-selection-audit.py fails if this override is removed.
function RadArcheryNockAction:complete()
    return true
end
