-- Server half of the archery target: re-validates a client's claimed hit, resolves it on the
-- server's copy. The server never sees the shot, so it re-runs the geometry and rate-limits.
-- lua/server runs everywhere, hence isServer(). See 2026-09-14-archery-target-v3-plan.md.

require "RadArcheryTarget"
require "RadArcheryQuiverStow"

-- Debug: set true to trace each accepted and rejected command in console.txt; false for release.
local DEBUG = false

-- Per-player, in getTimestampMs() milliseconds: when this player's last hit was credited.
local lastCreditedAt = {}

-- Perks.Archery is nil when perks.txt failed to parse; getPerkLevel(nil) would throw.
local function archeryLevel(character)
    if Perks and Perks.Archery then
        return character:getPerkLevel(Perks.Archery)
    end
    return 0
end

local function reject(player, why)
    if DEBUG then
        print("[RadArchery] target hit REJECTED for " .. tostring(player:getUsername())
            .. ": " .. why)
    end
end

-- tostring, never %d: these came off the wire and need not be integers.
local function where(x, y, z)
    return tostring(x) .. "," .. tostring(y) .. "," .. tostring(z)
end

-- isServer() is the second lock on a door the client half already holds (lethal-stealth.md).
local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.TargetCommandModule then return end
    if command ~= RadArchery.TargetCommandName then return end
    if not isServer() then return end
    if player == nil then return end

    -- The bow and the arrow come from the server's own copy; the wire names neither.
    local weapon = player:getPrimaryHandItem()
    if weapon == nil or weapon.getType == nil or RadArchery.Launchers[weapon:getType()] == nil then
        return reject(player, "not holding a bow or crossbow")

    end
    local arrow = RadArchery.loadedArrow(weapon)
    if arrow == nil then
        return reject(player, "no arrow resolvable on " .. weapon:getType())
    end

    local x, y, z = args and args.x, args and args.y, args and args.z
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
        return reject(player, "malformed square " .. where(x, y, z))
    end
    local claimed = player:getCell():getGridSquare(x, y, z)
    if RadArchery.findTargetOnSquare(claimed) == nil then
        return reject(player, "no archery target at " .. where(x, y, z))
    end

    -- The SERVER's raycast, from the server's view of position and facing, must land there too.
    local served = RadArchery.raycastForTarget(player, weapon)
    if served == nil or served:getX() ~= claimed:getX() or served:getY() ~= claimed:getY()
            or served:getZ() ~= claimed:getZ() then
        return reject(player, "claimed " .. where(x, y, z) .. " but the server's raycast "
            .. (served and ("landed on " .. where(served:getX(), served:getY(), served:getZ()))
                or "found no target"))
    end

    -- No faster than this archer could really nock; bowNockMs is the one copy of that curve.
    local floorMs = RadArchery.bowNockMs(weapon:getType(), archeryLevel(player),
        player:getMoodles():getMoodleLevel(MoodleType.PANIC),
        RadArchery.wornQuiver(player) ~= nil) or 500
    local now = getTimestampMs()
    local last = lastCreditedAt[player]
    if last ~= nil and now - last < floorMs then
        return reject(player, "rate limit: " .. tostring(now - last)
            .. " ms since the last credit, floor " .. tostring(math.floor(floorMs)) .. " ms")
    end
    lastCreditedAt[player] = now

    local result = RadArchery.resolveTargetHit(player, weapon, claimed)

    if DEBUG then
        print("[RadArchery] target hit (server) " .. weapon:getType() .. " for "
            .. tostring(player:getUsername()) .. " -> " .. tostring(result))
    end
end

-- Removal by stored reference: a boolean guard would credit every hit twice, server-side.
if RadArchery._targetCommandHook then
    Events.OnClientCommand.Remove(RadArchery._targetCommandHook)
    RadArchery._targetCommandHook = nil
end

RadArchery._targetCommandHook = onClientCommand
Events.OnClientCommand.Add(RadArchery._targetCommandHook)

if isServer() then
    print("[RadArchery] archery target installed: clients' target hits are re-checked and "
        .. "resolved on the server's copy.")
end
