-- Entering any vehicle with a nocked bow returns the arrow AT ONCE: the queued un-nock would hang
-- on isUnloading exactly as the nock hangs on isLoading, there being no player-vehicle node for
-- either clip. Why this polls rather than listens: the same reason RadArcheryProneBlock.lua does.

require "RadArcheryVehicle"

-- Debug: set true to trace vehicle-entry un-nocks in console.txt; false for release.
local DEBUG = false

-- Per-player: two split-screen players can enter or leave a vehicle on the same tick.
local wasInVehicle = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function onPlayerUpdate(player)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local inVehicle = RadArchery.inVehicle(player)

    -- Rising edge only: every tick would re-ask the server to un-nock an already empty bow.
    if inVehicle and not wasInVehicle[player] then
        local primary = player:getPrimaryHandItem()
        if isBow(primary) and RadArchery.isNocked(primary) then
            RadArchery.vehicleUnnockNow(player, primary)
            if DEBUG then
                print("[RadArchery] vehicle entry: un-nocked " .. tostring(primary:getType()))
            end
        end
    end

    wasInVehicle[player] = inVehicle
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
