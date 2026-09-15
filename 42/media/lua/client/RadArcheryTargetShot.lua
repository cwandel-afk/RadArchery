-- Archery target, client half: marks a bow shot on OnWeaponSwingHitPoint, then decides on the next
-- OnPlayerUpdate, once the engine has counted its own hits. SP applies; an MP client only sends.
-- Why two phases, and why prone's split not strain's: 2026-09-14-archery-target-v3-plan.md.

require "RadArcheryTarget"

-- Debug: set true to trace each detected target shot in console.txt; false for release.
local DEBUG = false

-- Per-player: two split-screen players can fire on the same tick.
local pendingShot = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

-- Fires BEFORE calculateHitInfoList, so getLastHitCount() here is the PREVIOUS shot's. Mark only.
local function onWeaponSwingHitPoint(owner, weapon)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (owner and owner.isLocalPlayer and owner:isLocalPlayer()) then return end
    if not isBow(weapon) then return end
    -- A SHOVE IS NOT A SHOT: the swing sets the shove flag before this event fires.
    if owner.isDoShove and owner:isDoShove() then return end
    if RadArchery.loadedArrow(weapon) == nil then return end

    pendingShot[owner] = weapon:getType()
end

local function onPlayerUpdate(player)
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    -- One-shot: read and clear, so a stale mark can never credit a later frame.
    local bowType = pendingShot[player]
    if bowType == nil then return end
    pendingShot[player] = nil

    -- A zombie, vehicle or character already has this arrow; the target only gets a clean miss.
    if (player:getLastHitCount() or 0) > 0 then return end

    local weapon = player:getPrimaryHandItem()
    if weapon == nil or weapon.getType == nil or weapon:getType() ~= bowType then return end

    local square = RadArchery.raycastForTarget(player, weapon)
    if square == nil then return end

    -- An MP client SENDS only: resolveTargetHit instanceItem()s a real arrow it cannot conjure.
    if isClient() then
        -- FOUR ARGUMENTS selects the player-aware overload; three would credit nobody.
        sendClientCommand(player, RadArchery.TargetCommandModule, RadArchery.TargetCommandName,
                          { x = square:getX(), y = square:getY(), z = square:getZ() })
        if DEBUG then
            print(("[RadArchery] target: asked the server to credit %s at %d,%d,%d")
                :format(bowType, square:getX(), square:getY(), square:getZ()))
        end
    else
        local result = RadArchery.resolveTargetHit(player, weapon, square)
        if DEBUG then
            print("[RadArchery] target: " .. bowType .. " hit (single player) -> "
                .. tostring(result))
        end
    end
end

Events.OnWeaponSwingHitPoint.Add(onWeaponSwingHitPoint)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
