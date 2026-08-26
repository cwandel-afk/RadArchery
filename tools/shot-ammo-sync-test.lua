-- Offline reproduction of the MULTIPLAYER ammo-count divergence that made a bow unreloadable
-- after it lost a point of durability.
--
--   luajit tools/shot-ammo-sync-test.lua
--
-- Reported 2026-08-26 and confirmed with a tester: "when the bow loses durability you become
-- unable to reload until you unequip it and re-equip it". Single player never reproduces it.
--
-- ================================ WHAT THIS FILE MODELS ================================
--
-- Two hosts, one bow, and the exact packet order Build 42 produces for one shot that both hits
-- a zombie and rolls a condition loss. Every step below is a file:line in the shipped game, not
-- a guess; the whole point of this test is that the bug is a SEQUENCE, and a sequence can be
-- replayed offline where a real server cannot.
--
--   1. The client fires. ISReloadWeaponAction.onShoot runs on BOTH hosts, but the decrement is
--      wrapped in `if not isClient()` (ISReloadWeaponAction.lua:509-513), so the CLIENT's copy
--      of the bow stays at 1. The server's drops to 0 and it pushes that down with
--      syncHandWeaponFields (:527).
--
--   2. The zombie hit packet leaves the client from INSIDE CombatManager's hit loop
--      (CombatManager.java:1139), i.e. BEFORE the condition-loss block at :1186-1189. That is
--      what makes step 3 land after step 1 on the server, deterministically rather than as a
--      race.
--
--   3. The condition loss runs, client-side only -- attackCollisionCheck is reached solely via
--      SwipeStatePlayer.java:289, gated on IsoPlayer.isLocalPlayer. damageCheck ->
--      reduceCondition (InventoryItem.java:4791-4794) -> syncItemFields() sends a
--      SyncItemFieldsPacket, and that packet carries currentAmmoCount
--      (SyncItemFieldsPacket.java:57, :127).
--
--   4. The server applies it blindly: processServer does `item.setCurrentAmmoCount(...)`
--      (SyncItemFieldsPacket.java:520, verified against projectzomboid.jar, not only the
--      decompile). The client's stale 1 OVERWRITES the server's correct 0.
--
--   5. Nothing corrects it. processServer only rebroadcasts for a container whose getParent()
--      is null -- a floor container -- and a player inventory has a parent. So the client sits
--      at 0, the server sits at 1, and no further packet reconciles them.
--
-- The consequence is RadArcheryNockAction:initVars, which runs server-side inside serverStart:
-- `maxAmmo - currentAmmoCount` is `1 - 1 = 0`, so self.bullets is never set and serverStart
-- forceCompletes the action. The nock silently never happens, every time, forever -- until an
-- unequip sends the bow through RadArcheryUnequip's DOOR 1, which zeroes the count server-side
-- and hands the phantom arrow back. That is precisely the reported "unequip and re-equip".
--
-- ============================== WHAT IS BEING ASSERTED ==============================
--
-- Part 1 replays the sequence WITHOUT the mod's correction and asserts the divergence, so the
-- defect itself is pinned rather than described. If a future vanilla patch removes the
-- `if not isClient()` guard this part starts failing, which is the correct alarm.
--
-- Part 2 replays it WITH RadArchery.ammoAfterShot driving a client-side decrement and asserts
-- the two hosts converge and the nock is admitted. The decision function is the REAL one out of
-- the registry -- a second copy of it here would be one more thing to forget.
--
-- Part 3 covers the corners of ammoAfterShot itself, because it mirrors vanilla's guard block
-- and a mirror that drifts is worse than no mirror: it would decrement a bow the server did not.
--
-- THIS CANNOT SEE MULTIPLAYER. It proves the arithmetic and the ordering, not that the packet
-- arrives. tools/shot-ammo-sync-audit.py owns the wiring; a real server owns the rest.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-56s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-56s %s", label, tostring(got)))
    end
end

-- --------------------------------------------------------------------------------------
-- The two hosts. Deliberately dumb: a bow is its ammo count, a host is a copy of it. Anything
-- richer would start modelling the engine instead of the sequence.
-- --------------------------------------------------------------------------------------

local MAX_AMMO   = 1   -- every bow ships MaxAmmo = 1
local PER_SHOT   = 1   -- no bow declares AmmoPerShoot, so the engine default of 1 applies
local RACK_AFTER = false -- no bow declares RackAfterShoot either

local function newBow(ammo)
    return { ammo = ammo }
end

-- ISReloadWeaponAction.onShoot, faithfully including the guard that is the root cause.
-- `client` is what isClient() returns on that host.
local function vanillaOnShoot(bow, client)
    if bow.ammo >= PER_SHOT and not client then
        bow.ammo = bow.ammo - PER_SHOT
    end
end

-- SyncItemFieldsPacket.processServer, the one field that matters here.
local function applySyncItemFields(serverBow, clientBow)
    serverBow.ammo = clientBow.ammo
end

-- syncHandWeaponFields: the server's copy, pushed down.
local function applySyncHandWeaponFields(clientBow, serverBow)
    clientBow.ammo = serverBow.ammo
end

-- RadArcheryNockAction:initVars, the arithmetic that decides whether an MP nock happens at all.
-- Returns the number of arrows the action will load; 0 means serverStart forceCompletes.
local function nockableCount(serverBow, arrowsCarried)
    local n = MAX_AMMO - serverBow.ammo
    if arrowsCarried < n then n = arrowsCarried end
    if n < 0 then n = 0 end
    return n
end

-- One shot that hits a zombie and rolls a condition loss, replayed in engine order.
-- `correct` is whether the mod's client-side correction is installed.
--
-- THE LATENCY IS THE BUG, so it is modelled rather than collapsed. Steps 1-3 all happen inside
-- ONE client frame -- CombatManager.attackCollisionCheck triggers OnWeaponSwingHitPoint at :634
-- and reaches the condition loss at :1188 without yielding -- so the SyncItemFields packet is
-- BUILT from the client's count at that instant. The server's syncHandWeaponFields answer is a
-- full round trip away and cannot have arrived yet. Collapsing that (applying the server's reply
-- to the client before snapshotting) hides the defect completely: the snapshot comes out 0 and
-- the replay looks healthy. It is the single easiest way to get this file wrong.
local function replayShot(correct)
    local clientBow = newBow(1)
    local serverBow = newBow(1)

    -- ---- one client frame -------------------------------------------------------------
    -- 1. OnWeaponSwingHitPoint on the client (CombatManager.java:634). Vanilla skips the
    --    decrement here; the mod's handler is what puts it back.
    vanillaOnShoot(clientBow, true)
    if correct then
        local after = RadArchery.ammoAfterShot(clientBow.ammo, PER_SHOT, RACK_AFTER)
        if after ~= nil then clientBow.ammo = after end
    end

    -- 2. The hit packet leaves from inside the hit loop (CombatManager.java:1139).
    local hitPacketSent = true

    -- 3. The condition loss, later in the same call (CombatManager.java:1186-1189) ->
    --    reduceCondition (InventoryItem.java:4791-4794) -> syncItemFields(). The packet is a
    --    SNAPSHOT of the client's count taken here.
    local syncItemFieldsSnapshot = clientBow.ammo

    -- ---- the server, in the order the two packets arrive -------------------------------
    -- 4. The hit packet: network/fields/hit/Player.java:143 triggers OnWeaponSwingHitPoint on
    --    the server, whose onShoot DOES decrement, and ends in syncHandWeaponFields (:527).
    local handWeaponReply
    if hitPacketSent then
        vanillaOnShoot(serverBow, false)
        handWeaponReply = serverBow.ammo
    end

    -- 5. The SyncItemFields packet, applied blindly (SyncItemFieldsPacket.java:520).
    applySyncItemFields(serverBow, { ammo = syncItemFieldsSnapshot })

    -- ---- back on the client ------------------------------------------------------------
    -- 6. The server's reply lands. Note it carries the count from step 4, not step 5: the
    --    server had already sent it before the client's packet arrived, which is why nothing
    --    ever tells the client its own copy and the server's have parted company.
    if handWeaponReply ~= nil then
        applySyncHandWeaponFields(clientBow, { ammo = handWeaponReply })
    end

    return clientBow, serverBow
end

-- --------------------------------------------------------------------------------------
print("== Part 1: the defect, un-corrected ==")
-- --------------------------------------------------------------------------------------

local c1, s1 = replayShot(false)
check("client's copy after the shot", c1.ammo, 0)
check("server's copy after the shot -- RESURRECTED", s1.ammo, 1)
check("arrows the server will nock (0 == forceComplete)", nockableCount(s1, 6), 0)

-- The unequip door is what the player discovered on their own: it zeroes the count
-- server-side (RadArcheryUnnock.lua, RadArchery.unnockNow) and the nock is admitted again.
s1.ammo = 0
check("after an unequip/re-equip, arrows nockable again", nockableCount(s1, 6), 1)

-- --------------------------------------------------------------------------------------
print("")
print("== Part 2: the same sequence, corrected ==")
-- --------------------------------------------------------------------------------------

local c2, s2 = replayShot(true)
check("client's copy after the shot", c2.ammo, 0)
check("server's copy after the shot", s2.ammo, 0)
check("the two hosts agree", c2.ammo == s2.ammo, true)
check("arrows the server will nock", nockableCount(s2, 6), 1)
check("with no arrows carried, still nothing to nock", nockableCount(s2, 0), 0)

-- --------------------------------------------------------------------------------------
print("")
print("== Part 3: ammoAfterShot mirrors vanilla's guard block ==")
-- --------------------------------------------------------------------------------------
-- nil means "leave the count alone", which is what vanilla's own else-path does. Returning 0
-- instead of nil for these would be a silent behaviour change on any weapon reaching here.

check("a nocked bow spends its arrow",        RadArchery.ammoAfterShot(1, 1, false), 0)
check("an empty bow is left alone",           RadArchery.ammoAfterShot(0, 1, false), nil)
-- isRackAfterShoot() weapons are decremented by ISRackFirearm, not by onShoot
-- (ISReloadWeaponAction.lua:499-500). Mirroring that branch would double-spend the ammo.
check("a rack-after-shoot weapon is skipped", RadArchery.ammoAfterShot(1, 1, true), nil)
-- AmmoPerShoot > 1 exists in vanilla (a shotgun's setAmmoPerShoot(3)); no bow uses it, but the
-- mirror has to behave the same way vanilla does if one ever did.
check("perShot larger than the count",        RadArchery.ammoAfterShot(2, 3, false), nil)
check("perShot exactly the count",            RadArchery.ammoAfterShot(3, 3, false), 0)
check("perShot below the count",              RadArchery.ammoAfterShot(5, 3, false), 2)
-- The handler runs on every OnWeaponSwingHitPoint the local player produces, so garbage must
-- be inert rather than an error -- this is the same discipline strainPerShot follows.
check("a nil count is inert",                 RadArchery.ammoAfterShot(nil, 1, false), nil)
check("a nil perShot is inert",               RadArchery.ammoAfterShot(1, nil, false), nil)
check("a zero perShot is inert",              RadArchery.ammoAfterShot(1, 0, false), nil)
check("a negative perShot is inert",          RadArchery.ammoAfterShot(1, -1, false), nil)

print("")
if failures == 0 then
    print("PASS -- the corrected sequence converges and the guard block matches vanilla")
    os.exit(0)
else
    print(string.format("FAIL -- %d check(s) failed", failures))
    os.exit(1)
end
