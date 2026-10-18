-- Bow shot, client half: marks it on OnWeaponSwingHitPoint, decides it on the next OnPlayerUpdate
-- three ways -- zombie, target, or a miss that lands. SP applies; an MP client only sends. Two
-- phases: 2026-09-14-archery-target-v3-plan.md; misses: 2026-10-05-missed-arrows-land-plan.md.

require "RadArcheryTarget"
require "RadArcheryMissedArrow"

-- Debug: set true to trace each target shot and miss in console.txt; false for release.
local DEBUG = false

-- Per-player: two split-screen players can fire on the same tick.
local pendingShot = {}

-- Per-player: set when a zombie actually TOOK this shot's arrow, read and cleared with the mark.
local zombieHit = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Launchers[item:getType()] ~= nil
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
    -- A new shot starts unhit: OnHitZombie for it comes after this event (CombatManager.java:637).
    zombieHit[owner] = nil
end

-- ARGUMENT ORDER: (zombie, wielder, bodyPart, weapon). Fires only once the hit roll succeeded.
local function onHitZombie(zombie, wielder, bodyPart, weapon)
    if not (wielder and wielder.isLocalPlayer and wielder:isLocalPlayer()) then return end
    if not isBow(weapon) then return end
    -- A SHOVE IS NOT A SHOT, and a shove never marks one either.
    if wielder.isDoShove and wielder:isDoShove() then return end
    zombieHit[wielder] = true
end

-- A shot that reached neither a zombie nor a target. Same split as the target: SP lands, MP sends.
local function reportMiss(player, weapon)
    if isClient() then
        -- FOUR ARGUMENTS selects the player-aware overload; the server re-derives everything else.
        sendClientCommand(player, RadArchery.MissCommandModule, RadArchery.MissCommandName, {})
        if DEBUG then
            print("[RadArchery] miss: asked the server to land " .. weapon:getType() .. "'s arrow")
        end
    else
        local result = RadArchery.landMissedArrow(player, weapon)
        if DEBUG then
            print("[RadArchery] miss: " .. weapon:getType() .. " (single player) -> "
                .. tostring(result))
        end
    end
end

local function onPlayerUpdate(player)
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    -- One-shot: read and clear, so a stale mark can never credit a later frame.
    local bowType = pendingShot[player]
    if bowType == nil then return end
    pendingShot[player] = nil
    local hitZombie = zombieHit[player]
    zombieHit[player] = nil

    -- NOT getLastHitCount(): it counts a zombie before its hit roll, so a whiff read as a hit.
    if hitZombie then return end

    local weapon = player:getPrimaryHandItem()
    if weapon == nil or weapon.getType == nil or weapon:getType() ~= bowType then return end

    local square = RadArchery.raycastForTarget(player, weapon)
    if square == nil then
        reportMiss(player, weapon)
        return
    end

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

-- Removal by stored reference, so a reload replaces this listener rather than stacking another.
if RadArchery._shotZombieHitHook then
    Events.OnHitZombie.Remove(RadArchery._shotZombieHitHook)
    RadArchery._shotZombieHitHook = nil
end
RadArchery._shotZombieHitHook = onHitZombie
Events.OnHitZombie.Add(RadArchery._shotZombieHitHook)
