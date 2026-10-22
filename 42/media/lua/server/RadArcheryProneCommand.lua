-- Server half of the prone un-nock: returns the arrow on the server's authoritative copy of the
-- bow. Unlike muscle strain the client does NOT also apply it -- an arrow is an item, not a stat.
-- lua/server runs in all three deployments, hence the isServer() guard. See lethal-stealth.md.

require "RadArcheryProne"
require "RadArcheryUnnock"

-- Debug: set true to trace each applied command in console.txt; false for release.
local DEBUG = false

-- isServer() is the second lock on a door the client half already holds (lethal-stealth.md).
local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.ProneCommandModule then return end
    if command ~= RadArchery.ProneCommandName then return end
    if not isServer() then return end
    if player == nil then return end

    -- Nothing from the wire is trusted; validating makes a stale client visible in the log.
    local bowType = args and args.bow
    if type(bowType) ~= "string" or not RadArchery.isBowLikeType(bowType) then
        if DEBUG then
            print("[RadArchery] prone un-nock REJECTED: " .. tostring(bowType)
                .. " is not a known bow.")
        end
        return
    end

    -- Both drop a command that arrived a tick after the player swapped or fired.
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

    -- The SERVER's view of the posture, not the client's word for it. No LS there means no prone.
    if not RadArchery.isProne(player) then
        if DEBUG then
            print("[RadArchery] prone un-nock IGNORED: the server does not think "
                .. tostring(player:getUsername()) .. " is prone.")
        end
        return
    end

    -- unnockNow returns false when the arrow could not be placed; report which, not that it ran.
    local returned = RadArchery.unnockNow(player, primary)

    if DEBUG then
        print("[RadArchery] prone un-nock (server) " .. bowType .. " for "
            .. tostring(player:getUsername())
            .. (returned and " -- arrow returned" or " -- FAILED, bow left loaded"))
    end
end

-- Removal by stored reference: a boolean guard would return two arrows per prone, server-side.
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
