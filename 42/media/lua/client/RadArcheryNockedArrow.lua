-- Nocked arrow in the off-hand.
--
-- While a bow has an arrow nocked, show that arrow in the character's off-hand so it tracks the
-- Bip01_Prop2 bone through every animation. The displayed arrow matches the loaded one.
--
-- WHY THIS TAKES A HAND SLOT RATHER THAN A MODEL OVERRIDE:
-- ModelManager draws the secondary hand only when getSecondaryHandItem() is non-null AND a
-- DIFFERENT OBJECT from the primary (ModelManager.java:707). With a bow equipped, vanilla puts the
-- same bow instance in both hands, so Bip01_Prop2 is never drawn. IsoGameCharacter has
-- overrideSecondaryHandModel, which would do this render-only with no equip state involved, but it
-- is a public field with no setter and PZ's Lua exposer binds methods only; the reflection globals
-- that could reach it (getClassField / getClassFieldVal) all throw unless Core.debug
-- (LuaManager.java:6588-6610). That door is closed -- do not go looking for it again.
--
-- WHY THE Weapon VARIABLE IS FORCED:
-- WeaponType.getWeaponType returns FIREARM only when `inv1 == inv2 && inv1.isTwoHandWeapon()`
-- (WeaponType.java:105-109) -- an IDENTITY check. The instant our arrow occupies the off-hand the
-- bow evaluates to HANDGUN and the "Weapon" anim variable becomes "handgun", at which point ALL 16
-- bow nodes fail their `Weapon == firearm` gate and the whole Bob_RadBow_* suite silently reverts
-- to vanilla handgun animations. Forcing it back works because "Weapon" is a bound variable backed
-- by the plain field weaponT (IsoPlayer.java:3812-3818); the engine recomputes it only on hand-item
-- changes, BaseAction start/stop, save load and teleport -- never per tick. Same "let vanilla set
-- it, then override" lever RadArcheryBowReload.lua uses for WeaponReloadType.
--
-- Known, accepted: direct WeaponType.getWeaponType() callers still see HANDGUN. Only two matter --
-- calculateCombatSpeed() x0.77 (IsoGameCharacter.java:10340, melee path only, so it applies solely
-- if you melee with the bow) and retained vehicle steering while aiming (IsoPlayer.java:4372).
--
-- This file is the SOLE owner of the off-hand slot and of the "Weapon" variable. Nothing else in
-- the mod touches either. Data-driven by RadArchery.BowArrows[*].nockedDisplay; a third arrow needs
-- no change HERE -- this file is mesh-agnostic. (If its mesh origin differs from the existing two,
-- it may need its own attachment Bip01_Prop2 tuning on its model block in
-- RadArcheryNockedArrows.txt; that is a script-side concern this handler never touches.) Run
-- tools/nocked-arrow-audit.py after editing the registry -- a bad name here fails silently.

require "RadArcheryRegistry"
require "RadArcheryAnimVars"
require "RadArcheryOffHand"
require "RadArcheryProne"

-- Debug: set true to trace off-hand swaps in console.txt; false for release.
local DEBUG = true   -- TEMPORARY: prone diagnosis 2026-08-25, revert to false

local FIRING_VAR = "RadArcheryFiring"
local SHOT_VAR   = "RadArcheryBowShot"
local WEAPON_VAR = RadArchery.AnimVars.Weapon
local WEAPON_BOW = "firearm"

-- "Our display arrow is in the off-hand THIS TICK." Read only by the two masking-layer
-- shadow nodes, maskingleft/offhandmask_bow.xml and maskingright/primaryhandmask_bow.xml, which
-- exist to stop another mod's hand mask from re-posing Bip01_Prop1/Bip01_Prop2 -- the bones
-- the bow and the arrow hang from. See those files for the full mechanism.
--
-- It is deliberately NOT the same thing as RadArcheryRangedType == bow. That says "a bow is
-- in the primary hand", which is also true when the player has put something else entirely
-- in the off-hand (Fancy Handwork's Ctrl+hotbar does exactly that). In that case sync()
-- below leaves the slot alone -- it is not ours -- and the other mod's grip for that item is
-- its own business, so the shadow nodes must not fire. This variable is true only while we
-- actually hold the slot, which is precisely when the pose belongs to us.
--
-- A STRING, not a BOOL, matching RadArcheryBowAnim.lua's RadArcheryRangedType. setVariable is
-- overloaded on (String,String), (String,boolean) and (String,float) at the same arity, and
-- the string form is the one proven in this codebase; this mod has been bitten twice by
-- Kahlua picking the wrong overload silently (ItemContainer.AddItem, IsoPlayer.isLocalPlayer).
local NOCKED_VAR = RadArchery.AnimVars.Nocked

-- When we last WROTE the prone sentinel for each player, in getTimestampMs() milliseconds.
-- Per-player for the same split-screen reason as every other table in this mod's handlers.
local proneWrittenAt = {}

-- Write the prone Weapon sentinel, at most once per RadArchery.ProneResyncMs.
--
-- ============================ WHY THIS IS NOT COMPARE-THEN-SET ============================
-- Every other setVariable in this file is guarded on the value having changed, and this one
-- deliberately is not. Do not "tidy" it into line with the others.
--
-- setVariable emits a VariableSync packet when it is CALLED -- the branch is
-- `GameClient.client && this instanceof IsoPlayer && isLocalPlayer() && syncedVariables
-- .contains(key)` (IsoGameCharacter.java:13070-13072) -- and Weapon is in that set, registered
-- by lua/shared/RadArcheryAnimVars.lua. There is no "resend the current value" call.
--
-- Meanwhile every OTHER client recomputes Weapon on its own copy of this player at
-- IsoGameCharacter.java:4155 on any hand-item change, and the header above lists BaseAction
-- start/stop, save load and teleport as further triggers. Hand-item changes are mirrored here
-- and so heal within a tick. The others cannot be shown to be bounded the same way. With a
-- change-guard, an observer clobbered by one of them would never be corrected: our copy
-- already reads the sentinel, so we never call setVariable, so nothing is ever re-sent, and
-- that player watches a prone rifleman until they stand up.
--
-- An unconditional re-assert bounds that to RadArchery.ProneResyncMs from ANY cause, for one
-- small packet per second per prone archer. tools/prone-audit.py fails if a change-guard is
-- reintroduced.
--
-- Elapsed milliseconds rather than a tick count: OnPlayerUpdate fires per frame
-- (getTimestampMs is System.currentTimeMillis, LuaManager.java:7870-7873), so a frame counter
-- would make the packet rate track the player's framerate instead of the guarantee. A player
-- who has never been written gets the sentinel immediately, on the tick they go down.
--
-- TWO WRITES, AND THE SECOND IS NOT AN OPTIMISATION OF THE FIRST. The heartbeat below bounds a
-- REMOTE observer's staleness and must stay unconditional. The repair after it bounds the LOCAL
-- player's, and exists because a heartbeat alone leaves a window as wide as ProneResyncMs.
--
-- Measured 2026-08-25, going prone with a NOCKED bow (console.txt, frames 1443-1503):
--
--   f:1443  proneResync writes the sentinel
--   f:1443  Lethal Stealth's prone timed action reaches its restore loop, calls
--           setPrimaryHandItem(bow), and REJECTS our display arrow -- "Item
--           Base.NockedArrowHunting is not valid to equip while prone" -- so the off-hand is
--           left empty. setPrimaryHandItem ends by recomputing Weapon
--           (IsoGameCharacter.java:4155); a bow with an EMPTY off-hand fails
--           WeaponType.getWeaponType's `inv1 == inv2` identity test and comes back HANDGUN.
--   f:1444  Weapon reads "handgun"
--   .. 59 frames, ~1s: LTS_Idle_prone_handgun on Bob_AimPronePistol, plus Fancy Handwork's
--           Bob_FH_Hgun claiming the right hand. The reported "handgun hold and the LS crawl".
--   f:1503  next heartbeat, sentinel restored
--
-- The collision is NOT random. LS's restore runs a fixed delay after the prone action starts and
-- the heartbeat starts on the prone rising edge, so they land on the same frame every time --
-- which is why this reproduced on every attempt while the un-nocked case looked perfect.
--
-- The mod cannot avoid this clobber the way it avoids its own: offHandPlan deliberately leaves
-- the slot alone while prone precisely so IT never triggers the recompute, but LS's
-- setPrimaryHandItem is outside this mod entirely.
local function proneResync(player)
    local now = getTimestampMs()
    local last = proneWrittenAt[player]

    -- THE HEARTBEAT. Unconditional by construction -- reached on elapsed time alone, never on
    -- the value having changed. setVariable emits a VariableSync packet when it is CALLED
    -- (IsoGameCharacter.java:13070-13072), so this re-send is the only thing bounding an
    -- observer whose engine recomputed Weapon on its own copy. See
    -- .claude/rules/animation-variable-sync.md; tools/prone-audit.py pins its shape.
    if last == nil or now - last >= RadArchery.ProneResyncMs then
        player:setVariable(WEAPON_VAR, RadArchery.ProneWeaponValue)
        proneWrittenAt[player] = now
        if DEBUG then
            print("[RadArchery] prone " .. WEAPON_VAR .. " -> " .. RadArchery.ProneWeaponValue)
        end
        return
    end

    -- THE REPAIR. Only ADDS writes -- it can never suppress the heartbeat above, which has
    -- already returned by the time control reaches here. That direction matters: extra
    -- setVariable calls cost one packet and make an observer FRESHER, so this is safe for the
    -- invariant the heartbeat protects, whereas guarding the heartbeat on the value would
    -- silently stop re-sending. Do not merge the two.
    if player:getVariableString(WEAPON_VAR) ~= RadArchery.ProneWeaponValue then
        player:setVariable(WEAPON_VAR, RadArchery.ProneWeaponValue)
        proneWrittenAt[player] = now
        if DEBUG then
            print("[RadArchery] prone " .. WEAPON_VAR .. " repaired -> "
                .. RadArchery.ProneWeaponValue)
        end
    end
end

-- Set of display item full types, for "is this ours?" tests.
local isDisplayType = {}

for _, e in pairs(RadArchery.BowArrows) do
    if e.nockedDisplay then
        isDisplayType[e.nockedDisplay] = true
    end
end

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function isDisplayItem(item)
    return item ~= nil and item.getFullType ~= nil and isDisplayType[item:getFullType()] == true
end

-- The display item the bow's nocked arrow calls for, or nil. Reads the arrow through the shared
-- resolver rather than off the weapon's AmmoType, which no longer identifies anything.
local function wantedDisplayType(weapon)
    local arrow = RadArchery.loadedArrow(weapon)
    return arrow and arrow.nockedDisplay or nil
end

-- True across the release frame. RadArcheryBowFireSound.lua reads the same two variables: the fire
-- node sets RadArcheryBowShot at TimePc 0.15, the same frame as its AttackCollisionCheck. Hiding on
-- this cue rather than on ammo reaching 0 makes the arrow leave the hand on the frame the projectile
-- spawns instead of a tick later. If you retune the shot frame, that node moves both this and the
-- thwip together.
local function isMidRelease(player)
    return player:getVariableString(FIRING_VAR) == "true"
       and player:getVariableString(SHOT_VAR) == "true"
end

local function sync(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary   = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    local ours      = isDisplayItem(secondary)

    local wantType = nil
    if isBow(primary) and primary:getCurrentAmmoCount() > 0 and not isMidRelease(player) then
        wantType = wantedDisplayType(primary)
    end

    -- What is in the off-hand, resolved to one of four kinds so that the decision below is pure
    -- string logic and can be tested offline (luajit tools/offhand-test.lua). Anything that is
    -- not ours, not the bow and not empty belongs to somebody else -- another mod, some path we
    -- did not foresee -- and that slot is left completely alone, including the Weapon override,
    -- which would be both meaningless and rude there.
    --
    -- RadArchery.offHandPlan owns the decision and its header owns the reasoning; in particular
    -- why an EMPTY slot under a bow is a state this handler must be able to recover from.
    local kind = "foreign"
    if ours then
        kind = "ours"
    elseif secondary == nil then
        kind = "empty"
    elseif secondary == primary then
        kind = "bow"
    end

    local claimable = RadArchery.offHandClaimable(kind)

    -- Lying down with a bow. The bow must stop reading as a firearm, so that every
    -- weapon-specific Lethal Stealth prone node fails its `Weapon == firearm` gate and LS's
    -- own UN-gated base wins instead -- LTS_Idle_prone on Bob_PronePosition rather than
    -- LTS_Idle_prone_rifle on Bob_AimProneRifle. That is the whole prone pose fix: no node of
    -- ours, no clip of ours, and no reference to an LS asset name.
    -- See planning/2026-08-24-prone-bow-design.md section 5.
    --
    -- Gated on `claimable` for the same reason the firearm override below is: if another mod
    -- owns the off-hand slot, the slot and the variable are not ours to touch. That case does
    -- not produce the reported bug anyway -- a foreign off-hand item makes
    -- WeaponType.getWeaponType report "handgun" (WeaponType.java:105-109, an identity check),
    -- so LS poses the player with its handgun prone node, not its rifle one.
    local prone = isBow(primary) and claimable and RadArchery.isProne(player)

    local plan = RadArchery.offHandPlan(isBow(primary), wantType, kind, prone)

    if plan == "claim" then
        if not ours or secondary:getFullType() ~= wantType then
            local display = instanceItem(wantType)
            if display then
                player:setSecondaryHandItem(display)
                if DEBUG then print("[RadArchery] off-hand arrow -> " .. wantType) end
            end
        end
        -- setSecondaryHandItem ENDS by writing Weapon from WeaponType.getWeaponType
        -- (IsoGameCharacter.java:4155), which reports "handgun" while our arrow holds the slot.
        -- Compare-then-set, never an unconditional per-tick write -- same discipline as
        -- RadArcheryBowAnim.lua's lastSet cache.
        if not prone and player:getVariableString(WEAPON_VAR) ~= WEAPON_BOW then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] forced " .. WEAPON_VAR .. " -> " .. WEAPON_BOW) end
        end
    elseif plan == "restore" then
        -- Restore the true grip. With the bow still in hand this re-establishes the vanilla
        -- two-hand hold; once it has been unequipped primary is nil and this clears the slot.
        -- Either way setSecondaryHandItem recomputes Weapon correctly on its own, so we do NOT
        -- force it here. It also calls resetEquippedHandsModels() (IsoGameCharacter.java:4154),
        -- which is why this handler never calls that itself.
        --
        -- This also fires for an off-hand emptied by SOMEBODY ELSE, which is the 2026-08-25 bug:
        -- Lethal Stealth's prone transition removes both hand items and puts back only what its
        -- isHandEquippableValid accepts, which our display arrow is not. Without this the bow sat
        -- in a one-handed grip forever and read as a handgun to WeaponType.getWeaponType.
        player:setSecondaryHandItem(primary)
        if DEBUG then print("[RadArchery] off-hand -> " .. tostring(primary and primary:getType())
            .. " (was " .. kind .. ")") end
    end

    -- The prone sentinel and its falling edge. Both live AFTER the branches above so they see
    -- the settled off-hand state, and both are the last word on WEAPON_VAR.
    if prone then
        proneResync(player)
    elseif proneWrittenAt[player] ~= nil then
        -- Standing up. The sentinel must be taken back explicitly: the engine recomputes
        -- Weapon only on hand-item changes, action start/stop, save load and teleport (see the
        -- header), so getting to your feet on its own would leave the sentinel written -- and
        -- then ALL 19 bow nodes fail their `Weapon == firearm` gate and the archer silently
        -- reverts to vanilla rifle animations. This is the exact defect class the mod's
        -- carve-outs exist to avoid, arrived at from the other direction.
        proneWrittenAt[player] = nil
        if isBow(primary) and claimable then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] prone ended, " .. WEAPON_VAR .. " -> "
                .. WEAPON_BOW) end
        end
    end

    -- Published AFTER the branches and read back off the character rather than inferred from
    -- wantType/claimable, so it states what is actually in the slot and cannot drift from it
    -- if instanceItem() returned nil above. Compare-then-set, same discipline as WEAPON_VAR.
    local nocked = isDisplayItem(player:getSecondaryHandItem()) and "true" or "false"
    if player:getVariableString(NOCKED_VAR) ~= nocked then
        player:setVariable(NOCKED_VAR, nocked)
        if DEBUG then print("[RadArchery] " .. NOCKED_VAR .. " -> " .. nocked) end
    end
end

local function onEquip(player, item)
    sync(player)
end

local function onPlayerUpdate(player)
    sync(player)
end

-- Leak guard. dropHandItems() (IsoGameCharacter.java:12003) force-drops BOTH hand items into the
-- world and would strand a display arrow on the ground as a pickup-able fake item. It is reachable
-- from a fall above a light one (IsoGameCharacter.java:2508), tripping over a fence (:14522), a
-- botched sprint-vault landing (ClimbOverFenceState.java:359) and death (IsoPlayer.java:6607).
-- Every dropped item fires onItemFall, so catch ours there and delete the world item. The next
-- sync() re-creates a fresh one if the bow is somehow still nocked -- after a fence trip it will
-- not be, because the bow was dropped too.
local function onItemFall(item)
    if not isDisplayItem(item) then return end
    local world = item:getWorldItem()
    if world then
        local square = world:getSquare()
        if square then square:transmitRemoveItemFromSquare(world) end
    end
    if DEBUG then print("[RadArchery] discarded dropped off-hand arrow") end
end

Events.onItemFall.Add(onItemFall)

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
