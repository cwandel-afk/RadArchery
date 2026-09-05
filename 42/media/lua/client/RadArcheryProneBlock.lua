-- You cannot draw a bow lying down: aiming is suppressed with two levers, and a nocked arrow is
-- returned on the prone rising edge. Suppressing the aim is also what makes the pose tractable.
-- Why two levers, what it costs and why this polls rather than listens: lethal-stealth.md.

require "RadArcheryProne"
require "RadArcheryUnnock"

-- Debug: set true to trace prone transitions in console.txt; false for release.
local DEBUG = false

-- Per-player: two split-screen players can be in different postures on the same tick.
local blocked = {}
local wasProne = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function setBlock(player, on)
    player:setIgnoreAimingInput(on)
    player:setBannedAttacking(on)
end

-- An MP client SENDS only: unnockNow instanceItem()s a real arrow it has no right to conjure.
local function returnArrow(player, bow)
    if isClient() then
        -- FOUR ARGUMENTS selects the player-aware overload; three would un-nock nobody.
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
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()
    local prone = isBow(primary) and RadArchery.isProne(player)

    if prone then
        setBlock(player, true)
        blocked[player] = true
    elseif blocked[player] then
        -- Falling edge only: writing false every tick would fight LS, which sets both legitimately.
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
