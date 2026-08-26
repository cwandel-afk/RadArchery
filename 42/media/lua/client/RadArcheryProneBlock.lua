-- You cannot draw a bow lying down.
--
-- With Lethal Stealth installed a prone archer could aim and fire a bow exactly as if standing
-- -- LS's own CheckAllowAttack permits it, because it asks item:isAimedFirearm() and every bow
-- in this mod declares IsAimedFirearm = TRUE. This file takes that back, and doing so is what
-- makes the POSE problem tractable: with aiming suppressed, LS's prone aim, aim-strafe, strafe
-- and fire nodes are all structurally unreachable, so the only node left to solve is the idle
-- one -- which RadArcheryNockedArrow.lua handles with a variable rather than a node.
-- See planning/2026-08-24-prone-bow-design.md.
--
-- WHY TWO LEVERS, when either would nearly do:
--
--   setIgnoreAimingInput  IsoGameCharacter.isAiming() returns false outright whenever this is
--                         set (:14454), and the ranged attack branch is gated on
--                         `this.isAiming() && this.CanAttack()` (IsoPlayer.java:2558). This is
--                         the lever LETHAL STEALTH ITSELF uses to stop prone melee
--                         (LTSProneMovementAimingBehavior.lua), so it is not a new mechanism.
--   setBannedAttacking    The same branch is additionally gated on !this.bannedAttacking
--                         (IsoPlayer.java:2559). It is here because LS writes
--                         setIgnoreAimingInput(false) from its OWN event handlers every time a
--                         prone player stops moving (CheckAimingMoving), so between LS's write
--                         and our next tick there is a one-frame window. bannedAttacking is not
--                         in that fight.
--
-- ACCEPTED SIDE EFFECT: bannedAttacking also gates the melee and shove branches
-- (IsoPlayer.java:2516, :2532), so a prone archer cannot shove while holding a bow. LS
-- otherwise permits that for aimed firearms. Judged consistent with "you cannot fight with a
-- bow lying down" and accepted deliberately -- this is not an oversight, do not "fix" it
-- without revisiting the spec.
--
-- setIsAiming(true) at IsoPlayer.java:2407 is NOT a hole: pressing aim+attack does set the
-- field, but isAiming() is the gate and it consults isIgnoringAimingInput() unconditionally.
--
-- THE BLOCK IS RE-ASSERTED EVERY TICK, not on the rising edge, for the LS-fight reason above.
-- The UN-NOCK is on the rising edge only, because it is a mutation.
--
-- WHY POLL RATHER THAN LISTEN TO Events.OnLTSProneAction: that event does not reach a
-- dedicated server or any observer. LS suppresses it on both -- LTSSyncProneStatesFromClient
-- and LTSSyncProneStatesFromServer both call setPronePosition with ignoreTriggerEvent = true --
-- so it fires only on the archer's own client. Polling a rising edge in OnPlayerUpdate is also
-- what RadArcheryBowAnim.lua and RadArcheryStrainShot.lua already do.

require "RadArcheryProne"
require "RadArcheryUnnock"

-- Debug: set true to trace prone transitions in console.txt; false for release.
local DEBUG = true   -- TEMPORARY: prone diagnosis 2026-08-25, revert to false

-- Per-player, not bare booleans: two local split-screen players can be in different postures
-- on the same tick, and a shared flag would have one player's state drive the other's.
local blocked = {}
local wasProne = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function setBlock(player, on)
    player:setIgnoreAimingInput(on)
    player:setBannedAttacking(on)
end

-- Return the arrow, from wherever this deployment's authority actually lives.
--
--   SINGLE PLAYER  -- we are the authority. Mutate directly, send nothing. Sending would loop
--                     back through SinglePlayerServer.java:198 and the server handler would
--                     un-nock a bow that is already empty.
--   MP CLIENT      -- we are NOT the authority, and unlike muscle strain we must not act
--                     locally "for responsiveness": RadArchery.unnockNow reaches stowArrow,
--                     which instanceItem()s a REAL arrow, and doing that here would conjure one
--                     the server has no record of. Send only. The display arrow clears itself a
--                     moment later, when the server's syncHandWeaponFields drops our copy of
--                     the bow to zero and RadArcheryNockedArrow.sync() sees it.
--   MP SERVER      -- this file never runs (GameServer.java:1453, onlyChecksum = true).
--                     lua/server/RadArcheryProneCommand.lua is the server's half.
local function returnArrow(player, bow)
    if isClient() then
        -- FOUR ARGUMENTS SELECTS THE PLAYER-AWARE OVERLOAD. sendClientCommand is declared at
        -- both (String, String, KahluaTable) and (IsoPlayer, String, String, KahluaTable)
        -- (LuaManager.java:7592, :7613); the three-argument form associates the command with
        -- no player and the server would have nobody to un-nock.
        sendClientCommand(player, RadArchery.ProneCommandModule, RadArchery.ProneCommandName,
                          { bow = bow:getType() })
        if DEBUG then print("[RadArchery] prone: asked the server to un-nock "
            .. tostring(bow:getType())) end
    else
        RadArchery.unnockNow(player, bow)
        if DEBUG then print("[RadArchery] prone: un-nocked " .. tostring(bow:getType())
            .. " (single player)") end
    end
end

local function onPlayerUpdate(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()
    local prone = isBow(primary) and RadArchery.isProne(player)

    if prone then
        setBlock(player, true)
        blocked[player] = true
    elseif blocked[player] then
        -- Falling edge only. Writing false unconditionally every tick would fight LS, which
        -- legitimately sets both while prone with any other weapon.
        setBlock(player, false)
        blocked[player] = false
        if DEBUG then print("[RadArchery] prone: aim restored") end
    end

    if prone and not wasProne[player] and RadArchery.isNocked(primary) then
        returnArrow(player, primary)
    end
    wasProne[player] = prone
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
