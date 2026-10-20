-- Server half of missed arrows landing: the client says only "I missed"; the server re-derives the
-- bow, the arrow, the line and both rolls from its own copy. lua/server runs everywhere, hence
-- isServer(). Exploit ceiling and design: 2026-10-05-missed-arrows-land-plan.md.

require "RadArcheryMissedArrow"
require "RadArcheryTarget"
require "RadArcheryQuiverStow"

-- Debug: set true to trace each accepted and rejected command in console.txt; false for release.
local DEBUG = false

-- Per-player, in getTimestampMs() milliseconds: when this player's last missed arrow landed.
local lastLandedAt = {}

-- Perks.Archery is nil when perks.txt failed to parse; getPerkLevel(nil) would throw.
local function archeryLevel(character)
    if Perks and Perks.Archery then
        return character:getPerkLevel(Perks.Archery)
    end
    return 0
end

local function reject(player, why)
    if DEBUG then
        print("[RadArchery] missed arrow REJECTED for " .. tostring(player:getUsername())
            .. ": " .. why)
    end
end

-- isServer() is the second lock on a door the client half already holds (lethal-stealth.md).
local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.MissCommandModule then return end
    if command ~= RadArchery.MissCommandName then return end
    if not isServer() then return end
    if player == nil then return end

    -- The bow and the arrow come from the server's own copy; the wire names neither.
    local weapon = player:getPrimaryHandItem()
    if weapon == nil or weapon.getType == nil or RadArchery.Launchers[weapon:getType()] == nil then
        return reject(player, "not holding a bow or crossbow")

    end
    if RadArchery.loadedArrow(weapon) == nil then
        return reject(player, "no arrow resolvable on " .. weapon:getType())
    end

    -- A shot at a target belongs to the target command: one shot never lands as both.
    if RadArchery.raycastForTarget(player, weapon) ~= nil then
        return reject(player, "the server's raycast finds an archery target on this line")
    end

    -- No faster than this archer could really nock; bowNockMs is the one copy of that curve.
    local floorMs = RadArchery.bowNockMs(weapon:getType(), archeryLevel(player),
        player:getMoodles():getMoodleLevel(MoodleType.PANIC),
        RadArchery.wornQuiver(player) ~= nil) or 500
    local now = getTimestampMs()
    local last = lastLandedAt[player]
    if last ~= nil and now - last < floorMs then
        return reject(player, "rate limit: " .. tostring(now - last)
            .. " ms since the last landing, floor " .. tostring(math.floor(floorMs)) .. " ms")
    end
    lastLandedAt[player] = now

    local result = RadArchery.landMissedArrow(player, weapon)

    if DEBUG then
        print("[RadArchery] missed arrow (server) " .. weapon:getType() .. " for "
            .. tostring(player:getUsername()) .. " -> " .. tostring(result))
    end
end

-- Removal by stored reference: a boolean guard would land every missed arrow twice, server-side.
if RadArchery._missCommandHook then
    Events.OnClientCommand.Remove(RadArchery._missCommandHook)
    RadArchery._missCommandHook = nil
end

RadArchery._missCommandHook = onClientCommand
Events.OnClientCommand.Add(RadArchery._missCommandHook)

if isServer() then
    print("[RadArchery] missed-arrow landing installed: clients' misses are re-walked and "
        .. "landed on the server's copy.")
end
