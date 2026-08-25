-- Server half of the prone un-nock: returns the arrow on the server's authoritative copy of
-- the bow when a client reports that its player has gone prone.
--
-- lua/client/RadArcheryProneBlock.lua detects the prone rising edge and sends
-- RadArchery.ProneCommandName; this applies it.
--
-- UNLIKE MUSCLE STRAIN, THE CLIENT DOES NOT ALSO APPLY IT LOCALLY, and the difference is that
-- an arrow is an ITEM rather than a stat. RadArchery.unnockNow reaches RadArchery.stowArrow,
-- which instanceItem()s a real arrow; running that on an MP client would conjure one the
-- server has no record of. So on a client the handler sends and nothing else, and the visual
-- correction arrives for free: syncHandWeaponFields drops the client's copy of the bow to zero
-- and RadArcheryNockedArrow.sync() releases the off-hand display arrow on its next tick.
--
-- lua/server IS EXECUTED IN ALL THREE DEPLOYMENTS -- GameLoadingState.java:150 loads it
-- unconditionally, MP clients included, and GameServer.java:1454 loads it on the server. So
-- this file runs on an MP client too, where it must do nothing; see the isServer() guard.
-- (lua/client, by contrast, is loaded with onlyChecksum = true on a dedicated server,
-- GameServer.java:1453, which is why the prone detection cannot live there.)
--
-- Server-side print output reaches console.txt only once a world is loaded -- lua/server runs
-- on world load, not at the main menu -- so look for the install line below among the WorldGen
-- warnings, not at the top of the file.

require "RadArcheryProne"
require "RadArcheryUnnock"

-- Debug: set true to trace each applied command in console.txt; false for release.
local DEBUG = false

-- WHY THIS HANDLER REFUSES TO RUN ANYWHERE BUT A REAL SERVER.
--
-- sendClientCommand LOOPS BACK IN SINGLE PLAYER. The player-aware overload routes through
-- SinglePlayerClient -> SinglePlayerServer, which triggers OnClientCommand locally
-- (SinglePlayerServer.java:198) -- so in single player a sent command WOULD reach this handler,
-- and since single player has exactly one bow it would un-nock a bow the client half has
-- already emptied, handing the player a second arrow out of nothing.
--
-- The client half is what actually prevents that: it sends only under isClient(). This guard is
-- the second lock on the same door, and it is cheap. Do not remove it on the grounds that the
-- client "already checks" -- that reasoning is exactly how the two halves drift apart.
--
-- isServer() returns GameServer.server verbatim (LuaManager.java:3921-3934), so it is true on a
-- dedicated server and false on an MP client, which is the split this needs.
local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.ProneCommandModule then return end
    if command ~= RadArchery.ProneCommandName then return end
    if not isServer() then return end
    if player == nil then return end

    -- NOTHING FROM THE WIRE IS TRUSTED. args.bow is whatever the client chose to send, so it is
    -- checked against the registry rather than passed through. What a forged command would buy
    -- an attacker is having their OWN arrow taken off their OWN bow, so this is consistency
    -- rather than security -- but it is also what makes an out-of-date client visible in the
    -- log instead of silently mis-firing.
    local bowType = args and args.bow
    if type(bowType) ~= "string" or RadArchery.Bows[bowType] == nil then
        if DEBUG then
            print("[RadArchery] prone un-nock REJECTED: " .. tostring(bowType)
                .. " is not a known bow.")
        end
        return
    end

    -- The player must actually be holding that bow, and it must actually be nocked. Both drop
    -- the genuine case of a command arriving a tick after the player swapped or fired, which
    -- would otherwise hand back an arrow that was never on the string.
    local primary = player:getPrimaryHandItem()
    if primary == nil or primary.getType == nil or primary:getType() ~= bowType then
        if DEBUG then
            print("[RadArchery] prone un-nock IGNORED: player is not holding " .. bowType)
        end
        return
    end
    if not RadArchery.isNocked(primary) then
        if DEBUG then
            print("[RadArchery] prone un-nock IGNORED: " .. bowType .. " is already empty.")
        end
        return
    end

    -- The server's own view of the posture, not the client's word for it. LS keeps
    -- md.ret_lts_acostado up to date server-side through its own sync commands, and
    -- RadArchery.isProne reads it there. If LS is not installed on the server this is false and
    -- the command is refused -- which is correct: without LS nobody can be prone.
    if not RadArchery.isProne(player) then
        if DEBUG then
            print("[RadArchery] prone un-nock IGNORED: the server does not think "
                .. tostring(player:getUsername()) .. " is prone.")
        end
        return
    end

    -- unnockNow returns false when the arrow could not be placed anywhere, and in that case it
    -- deliberately leaves the bow loaded rather than deleting the arrow to tidy up. Report what
    -- happened, not that it was called: a trace that says "un-nocked" when nothing moved is the
    -- failure mode this codebase is built to design against, DEBUG-gated or not.
    local returned = RadArchery.unnockNow(player, primary)

    if DEBUG then
        print("[RadArchery] prone un-nock (server) " .. bowType .. " for "
            .. tostring(player:getUsername())
            .. (returned and " -- arrow returned" or " -- FAILED, bow left loaded"))
    end
end

-- Removal by stored reference, never a boolean "already installed" guard. /reloadlua re-runs
-- this file, and a guard that made us skip would leave the previous closure registered
-- alongside the new one -- every prone would then return two arrows, on the server only, which
-- is precisely the kind of defect that survives single-player testing. Remove on an
-- unregistered listener is a no-op, so this is safe on first load.
--
-- /reloadlua takes a filename: /reloadlua "RadArcheryProneCommand.lua". A bare /reloadlua is a
-- silent no-op, and neither form reloads scripts, perks.txt or the sandbox options -- those
-- parse at startup only.
if RadArchery._proneCommandHook then
    Events.OnClientCommand.Remove(RadArchery._proneCommandHook)
    RadArchery._proneCommandHook = nil
end

RadArchery._proneCommandHook = onClientCommand
Events.OnClientCommand.Add(RadArchery._proneCommandHook)

if isServer() then
    print("[RadArchery] prone un-nock installed: a player going prone with a nocked bow has "
        .. "the arrow returned on the server's copy.")
end
