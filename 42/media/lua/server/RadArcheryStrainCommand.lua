-- Server half of bow muscle strain: applies the strain to the server's authoritative copy of
-- the player when their client reports a shot.
--
-- lua/client/RadArcheryStrainShot.lua detects the release and sends
-- RadArchery.StrainCommandName; this applies it. The client half also strains its OWN copy, so
-- the player sees the Pain moodle immediately -- the two copies are separate BodyDamage objects
-- and are reconciled by wholesale replacement rather than addition, never summed. The full
-- reasoning is in the client file; read it before changing either.
--
-- WHY THE SERVER COPY MATTERS AT ALL, given the client already shows the moodle: the server's is
-- the one that persists. A dedicated server periodically saves its own IsoPlayer
-- (NetworkPlayerManager -> ServerPlayerDB) and hands those bytes back at the next login, so
-- strain that exists only on the client evaporates on relog. It is also the copy every
-- server-side consumer of arm pain reads.
--
-- lua/server IS EXECUTED IN ALL THREE DEPLOYMENTS -- GameLoadingState.java:150 loads it
-- unconditionally, MP clients included, and GameServer.java:1454 loads it on the server. So this
-- file runs on an MP client too, where it must do nothing; see the isServer() guard below.
-- (lua/client, by contrast, is loaded with onlyChecksum = true on a dedicated server,
-- GameServer.java:1453, which is why the shot detection cannot live there.)
--
-- Server-side print output reaches console.txt only once a world is loaded -- lua/server runs on
-- world load, not at the main menu -- so look for the install line below among the WorldGen
-- warnings, not at the top of the file.

require "RadArcheryStrain"

-- Debug: set true to trace each applied command in console.txt; false for release.
local DEBUG = false

-- WHY THIS HANDLER REFUSES TO RUN ANYWHERE BUT A REAL SERVER.
--
-- sendClientCommand LOOPS BACK IN SINGLE PLAYER. The player-aware overload routes through
-- SinglePlayerClient -> SinglePlayerServer, which triggers OnClientCommand locally
-- (SinglePlayerServer.java:198) -- so in single player a sent command WOULD reach this handler
-- and, since single player has exactly one BodyDamage, would strain the same arms the client
-- half already strained. Double strain, invisible, and only in single player.
--
-- The client half is what actually prevents that: it sends only under isClient(). This guard is
-- the second lock on the same door, and it is cheap. Do not remove it on the grounds that the
-- client "already checks" -- that reasoning is exactly how the two halves drift apart.
--
-- isServer() returns GameServer.server verbatim (LuaManager.java:3921-3934), so it is true on a
-- dedicated server and false on an MP client, which is the split this needs.
local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.StrainCommandModule then return end
    if command ~= RadArchery.StrainCommandName then return end
    if not isServer() then return end
    if player == nil then return end

    -- NOTHING FROM THE WIRE IS TRUSTED. args.bow is whatever the client chose to send, so it is
    -- checked against the registry rather than passed through: RadArchery.strainPerShot would
    -- return 0 for an unknown type anyway, but validating here is what makes a modified or
    -- out-of-date client visible in the log instead of silently strain-free.
    local bowType = args and args.bow
    if type(bowType) ~= "string" or RadArchery.Bows[bowType] == nil then
        if DEBUG then
            print("[RadArchery] bow strain command REJECTED: " .. tostring(bowType)
                .. " is not a known bow.")
        end
        return
    end

    -- The wielder must actually be holding that bow. Without this, a client could send the
    -- command at any time naming any bow -- although note what that would buy an attacker is
    -- MORE fatigue for themselves, so this is consistency rather than security. It also drops
    -- the genuine case of a command arriving a tick after the player swapped weapons.
    local primary = player:getPrimaryHandItem()
    if primary == nil or primary.getType == nil or primary:getType() ~= bowType then
        if DEBUG then
            print("[RadArchery] bow strain command IGNORED: player is not holding " .. bowType)
        end
        return
    end

    local applied = RadArchery.applyBowStrain(player, bowType)

    if DEBUG then
        print("[RadArchery] bow strain (server) " .. bowType .. " -> "
            .. string.format("%.3f", applied) .. " per arm part for "
            .. tostring(player:getUsername()))
    end
end

-- Removal by stored reference, never a boolean "already installed" guard. /reloadlua re-runs
-- this file, and a guard that made us skip would leave the previous closure registered
-- alongside the new one -- every shot would then strain twice, on the server only, which is
-- precisely the kind of defect that survives single-player testing. Remove on an unregistered
-- listener is a no-op, so this is safe on first load.
--
-- /reloadlua takes a filename: /reloadlua "RadArcheryStrainCommand.lua". A bare /reloadlua is a
-- silent no-op, and neither form reloads the bow scripts or the sandbox options -- those parse
-- at startup only.
if RadArchery._strainCommandHook then
    Events.OnClientCommand.Remove(RadArchery._strainCommandHook)
    RadArchery._strainCommandHook = nil
end

RadArchery._strainCommandHook = onClientCommand
Events.OnClientCommand.Add(RadArchery._strainCommandHook)

if isServer() then
    print("[RadArchery] bow strain installed: shots reported by clients strain the server's "
        .. "copy of the archer's arms.")
end
