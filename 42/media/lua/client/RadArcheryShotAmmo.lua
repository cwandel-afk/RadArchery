-- SPEND THE ARROW ON THE CLIENT'S OWN COPY OF THE BOW, THE INSTANT THE SHOT GOES.
--
-- Added 2026-08-26. Fixes: "when the bow loses durability you become unable to reload until you
-- unequip it and re-equip it" -- multiplayer only, confirmed with a tester.
--
-- ================================== THE BUG ==================================
--
-- Vanilla does not decrement an MP client's copy of the weapon when it fires.
-- ISReloadWeaponAction.onShoot (:509-513) wraps the subtraction in `if not isClient()`, because
-- the ammo count is the server's to own; the server decrements and pushes the result down with
-- syncHandWeaponFields (:527). So for one round trip the client's bow still reads "nocked".
--
-- That window is harmless right up until the same shot rolls a point of condition loss, at
-- which point the client hands its stale copy to the server as though it were the truth:
--
--   CombatManager.attackCollisionCheck runs ONLY on the shooter's client -- its one call site
--   is SwipeStatePlayer.java:289, gated on IsoPlayer.isLocalPlayer. At :1186-1189 it runs
--   `weapon.checkSyncItemFields(weapon.damageCheck(...))` for any non-melee weapon, damageCheck
--   -> reduceCondition ends in syncItemFields() (InventoryItem.java:4791-4794), and the
--   SyncItemFieldsPacket it sends carries currentAmmoCount (:57, :127). processServer applies
--   it with no reconciliation at all: `item.setCurrentAmmoCount(this.currentAmmoCount)`
--   (:520, read out of projectzomboid.jar, not only the decompile).
--
-- THE ORDER IS DETERMINISTIC, NOT A RACE. The zombie hit packet leaves the client from INSIDE
-- the hit loop at CombatManager.java:1139, i.e. before the condition-loss block at :1186. The
-- server therefore runs its own onShoot first (network/fields/hit/Player.java:143 triggers
-- OnWeaponSwingHitPoint there) and drops to 0 -- and then the client's packet puts it back to 1.
--
-- NOTHING EVER CORRECTS IT. SyncItemFieldsPacket.processServer only rebroadcasts when
-- containerId.getContainer().getParent() == null -- a floor container -- and a player inventory
-- has a parent. The client sits at 0 and the server sits at 1 for the rest of the session.
--
-- The symptom follows from RadArcheryNockAction:initVars, which runs server-side inside
-- serverStart: `getMaxAmmo() - getCurrentAmmoCount()` is `1 - 1`, self.bullets is never set,
-- and serverStart forceCompletes the action. Every nock after that is a silent no-op -- the
-- exact failure class CLAUDE.md says this codebase exists to design against. Unequipping is the
-- only escape because RadArcheryUnequip's DOOR 1 sees the server's phantom nock, zeroes the
-- count and syncs it; the tester's "unequip and re-equip" was them finding that door by hand.
-- (It also hands them a real arrow they never nocked, which is how the diagnosis was confirmed.)
--
-- ================================== THE FIX ==================================
--
-- Put the client's copy where the server is about to put its own, one frame earlier, so the
-- snapshot the condition-loss packet takes is already correct. The packet is Java with no Lua
-- hook on it, so the staleness is the only reachable layer -- and vanilla's design on this path
-- treats a client's item fields as authoritative, which means the client's copy must simply
-- never be wrong.
--
-- THIS IS NOT A NEW OPINION ABOUT WHO OWNS THE AMMO COUNT. RadArcheryUnequip.lua and
-- RadArcheryQuiverStow.lua both say the authoritative host owns it and both gate their mutations
-- on `not isClient()`; they DECIDE something. This decides nothing. It computes the value the
-- server is independently computing from the same inputs by the same rule -- which is why the
-- rule lives in RadArchery.ammoAfterShot as a mirror of vanilla's guard block rather than as a
-- bare subtraction here, and why this file is the mirror image of those two:
--
--     those files        `if isClient() then return end`   -- only the authority may decide
--     this file          `if not isClient() then return end` -- only a client is ever stale
--
-- In single player and on a dedicated server vanilla has already done it, and running here
-- would spend the arrow twice.
--
-- WHY OnWeaponSwingHitPoint AND NOT OnPlayerAttackFinished OR AN ANIM VARIABLE. It has to land
-- before CombatManager.java:1188 in the same call, and OnWeaponSwingHitPoint is triggered at
-- :634 of that very method -- inside it, ahead of the hit loop and well ahead of the condition
-- loss. It is also the event vanilla's own onShoot uses, so both run off one cue with one
-- ordering to reason about: ours is registered later and therefore runs second, after vanilla
-- has taken its `if not isClient()` branch. The rising-edge anim variables that
-- RadArcheryStrainShot.lua and RadArcheryBowFireSound.lua key on are a tick of the player
-- update, which is too late.
--
-- WHY BOWS ONLY. Every firearm in the game has the same divergence; a rifle simply survives it,
-- because losing one round off a magazine of thirty changes nothing a player can reach. Only
-- MaxAmmo = 1 turns it into a dead weapon. Widening this to all ranged weapons would put the
-- mod in the middle of every gun mod's reload for no benefit -- the same reason
-- RadArcheryArrowSelect.lua hands non-bows straight back to vanilla in every wrapper.
--
-- lua/client, NOT lua/shared: the guard is `isClient()`, so the file has nothing to do on the
-- two hosts that would load a shared file for a different reason. A dedicated server loads
-- lua/client with onlyChecksum = true (GameServer.java:1453) and never executes it, which is
-- exactly right here.
--
-- tools/shot-ammo-sync-test.lua replays the packet sequence with and without this handler.
-- tools/shot-ammo-sync-audit.py owns the wiring, and re-derives vanilla's `if not isClient()`
-- guard from the installed game so that a patch which fixes this upstream fails loudly here
-- instead of leaving us spending the arrow twice. NEITHER CAN SEE MULTIPLAYER: verify on a real
-- server -- shoot a zombie until the bow loses a point of condition, then reload without
-- touching the hand slots.

require "RadArcheryRegistry"

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function onWeaponSwingHitPoint(player, weapon)
    -- Only a client is ever stale; see THE FIX above. This is the whole deployment split.
    if not isClient() then return end

    if not isBow(weapon) then return end

    -- getPlayer() only ever returns player 0, so comparing against it silently excludes
    -- split-screen player 2. Use the ARITY-0 INSTANCE method, never the static
    -- IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same arity on
    -- (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already cost this
    -- mod two releases. Same wording as RadArcheryNockedArrow.lua's sync(), deliberately.
    if not (player and player.isLocalPlayer and player:isLocalPlayer()) then return end

    -- Vanilla exempts the debug unlimited-ammo cheat before it ever reaches the subtraction
    -- (:489-491), so the server will not have decremented and neither may we.
    if getDebug() and player:isUnlimitedAmmo() then return end

    local after = RadArchery.ammoAfterShot(weapon:getCurrentAmmoCount(),
                                           weapon:getAmmoPerShoot(),
                                           weapon:isRackAfterShoot())
    if after == nil then return end

    -- A plain local write. setCurrentAmmoCount sends nothing (InventoryItem.java:4208-4210), so
    -- this costs no traffic and cannot fight the server: the next syncHandWeaponFields sets the
    -- count absolutely rather than relatively, so a lost shot packet still settles correctly.
    weapon:setCurrentAmmoCount(after)

    if RadArchery.Debug then
        print("[RadArchery] shot: local ammo -> " .. tostring(after)
              .. " on " .. tostring(weapon:getType()))
    end
end

Events.OnWeaponSwingHitPoint.Add(onWeaponSwingHitPoint)
