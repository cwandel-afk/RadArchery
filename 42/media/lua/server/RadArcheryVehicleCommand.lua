-- Server half of the vehicle un-nock: returns the arrow on the server's authoritative copy of the
-- bow, for both the entry poller and the manual doors. lua/server runs in all three deployments,
-- hence the isServer() guard. See arrow-nocking.md.

require "RadArcheryVehicle"

-- Debug: set true to trace each applied command in console.txt; false for release.
local DEBUG = false

-- isServer() is the second lock on a door RadArcheryVehicle.vehicleUnnockNow already holds.
local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.VehicleCommandModule then return end
    if command ~= RadArchery.VehicleCommandName then return end
    if not isServer() then return end
    if player == nil then return end

    -- Nothing from the wire is trusted; validating makes a stale client visible in the log.
    local bowType = args and args.bow
    if type(bowType) ~= "string" or not RadArchery.isBowLikeType(bowType) then
        if DEBUG then
            print("[RadArchery] vehicle un-nock REJECTED: " .. tostring(bowType)
                .. " is not a known bow.")
        end
        return
    end

    -- Both drop a command that arrived a tick after the player swapped or fired.
    local primary = player:getPrimaryHandItem()
    if primary == nil or primary.getType == nil or primary:getType() ~= bowType then
        if DEBUG then
            print("[RadArchery] vehicle un-nock IGNORED: player is not holding " .. bowType)
        end
        return
    end
    if not RadArchery.isNocked(primary) then
        if DEBUG then
            print("[RadArchery] vehicle un-nock IGNORED: " .. bowType .. " is already empty.")
        end
        return
    end

    -- The SERVER's view of the seat, not the client's word for it; vehicles are its own state.
    if not RadArchery.inVehicle(player) then
        if DEBUG then
            print("[RadArchery] vehicle un-nock IGNORED: the server does not think "
                .. tostring(player:getUsername()) .. " is in a vehicle.")
        end
        return
    end

    -- unnockNow returns false when the arrow could not be placed; report which, not that it ran.
    local returned = RadArchery.unnockNow(player, primary)

    if DEBUG then
        print("[RadArchery] vehicle un-nock (server) " .. bowType .. " for "
            .. tostring(player:getUsername())
            .. (returned and " -- arrow returned" or " -- FAILED, bow left loaded"))
    end
end

-- Removal by stored reference: a boolean guard would return two arrows per entry, server-side.
if RadArchery._vehicleCommandHook then
    Events.OnClientCommand.Remove(RadArchery._vehicleCommandHook)
    RadArchery._vehicleCommandHook = nil
end

RadArchery._vehicleCommandHook = onClientCommand
Events.OnClientCommand.Add(RadArchery._vehicleCommandHook)

if isServer() then
    print("[RadArchery] vehicle un-nock installed: a player entering a vehicle (or racking / "
        .. "un-nocking while seated) with a nocked bow has the arrow returned on the server's "
        .. "copy.")
end
