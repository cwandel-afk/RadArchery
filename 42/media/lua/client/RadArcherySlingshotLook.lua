-- The slingshot's held mesh follows its owner's AIM, Rest through a release or reload, everywhere.
-- The owner writes 0 (Rest) or 1 (Drawn) to a SYNCED anim variable and each client sets its copy's
-- model index. Observers apply on the equip event and poll: OnPlayerUpdate skips remote players.

require "RadArcheryRegistry"
require "RadArcheryAnimVars"

local isClient = isClient
local getOnlinePlayers = getOnlinePlayers
local LOOK = RadArchery.AnimVars.SlingshotLook
local REST = RadArchery.SlingshotLooks.rest
-- "true" for the length of a release clip; written by the FirearmSingle_*.xml nodes.
local FIRING_VAR = "RadArcheryFiring"
-- "Reload" while a nock or un-nock runs; BaseAction.setActionAnim writes it, stop clears it.
local ACTION_VAR = "PerformingAction"

-- Debug: set true to trace look changes in console.txt; false for release.
local DEBUG = false

-- Precomputed so a tick allocates no string; the owner writes only these values.
local LOOK_STRING = {}
for _, index in pairs(RadArchery.SlingshotLooks) do LOOK_STRING[index] = tostring(index) end

-- Per player: the value this client last wrote (owner only), and the item whose index it last set.
local written = {}
local shown = {}
local pollTick = 0

-- Rebuild only on a real change: the engine's setIsAiming queues no hand-model rebuild of its own.
local function applyLook(player, item, index)
    shown[player] = item
    if item:getModelIndex() == index then return end
    item:setModelIndex(index)
    player:resetEquippedHandsModels()
    if DEBUG then print("[RadArchery] slingshot look -> " .. index) end
end

-- A slingshot out of the hand goes back to Rest; no rebuild, the engine rebuilds for the new item.
local function release(player)
    local item = shown[player]
    if item == nil then return end
    shown[player] = nil
    if item:getModelIndex() ~= REST then item:setModelIndex(REST) end
end

-- OWNER. The arity-0 INSTANCE isLocalPlayer: getPlayer() is player 0 only.
local function ownerUpdate(player)
    if not (player and player.isLocalPlayer and player:isLocalPlayer()) then return end
    local primary = player:getPrimaryHandItem()
    if not RadArchery.isSlingshot(primary) then
        release(player)
        if written[player] ~= nil and written[player] ~= "" then
            player:setVariable(LOOK, "")
            written[player] = ""
        end
        return
    end
    if shown[player] ~= nil and shown[player] ~= primary then release(player) end

    local busy = player:getVariableString(FIRING_VAR) == "true"
        or player:getVariableString(ACTION_VAR) == "Reload"
    local index = RadArchery.slingshotLookIndex(player:isAiming(), busy)
    local value = LOOK_STRING[index]
    if written[player] ~= value then
        player:setVariable(LOOK, value)
        written[player] = value
        if DEBUG then print("[RadArchery] " .. LOOK .. " -> " .. value) end
    end
    applyLook(player, primary, index)
end

-- OBSERVER. Reads the synced variable off the remote player; an unset variable is Rest.
local function observe(player, item)
    if shown[player] ~= nil and shown[player] ~= item then release(player) end
    applyLook(player, item, RadArchery.slingshotLookFromVar(player:getVariableString(LOOK)))
end

-- Fires for a remote player on an MP client, BEFORE the engine's queued hand rebuild.
local function onEquipPrimary(player, item)
    if player == nil or player.isLocalPlayer == nil then return end
    if player:isLocalPlayer() then ownerUpdate(player) return end
    if not isClient() then return end
    if RadArchery.isSlingshot(item) then observe(player, item) else release(player) end
end

-- OnPlayerUpdate never fires for a remote player, so the aim edges are polled; MP client only.
local function observerTick()
    if not isClient() then return end
    pollTick = pollTick + 1
    if pollTick < RadArchery.SlingshotLookPollTicks then return end
    pollTick = 0
    local players = getOnlinePlayers()
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if not p:isLocalPlayer() then
            local item = p:getPrimaryHandItem()
            if RadArchery.isSlingshot(item) then observe(p, item) else release(p) end
        end
    end
end

-- Removal by stored reference, so /reloadlua replaces the listeners instead of doubling them.
if RadArchery._slingshotLookOwnerHook then
    Events.OnPlayerUpdate.Remove(RadArchery._slingshotLookOwnerHook)
end
if RadArchery._slingshotLookEquipHook then
    Events.OnEquipPrimary.Remove(RadArchery._slingshotLookEquipHook)
end
if RadArchery._slingshotLookTickHook then
    Events.OnTick.Remove(RadArchery._slingshotLookTickHook)
end
RadArchery._slingshotLookOwnerHook = ownerUpdate
RadArchery._slingshotLookEquipHook = onEquipPrimary
RadArchery._slingshotLookTickHook = observerTick
Events.OnPlayerUpdate.Add(RadArchery._slingshotLookOwnerHook)
Events.OnEquipPrimary.Add(RadArchery._slingshotLookEquipHook)
Events.OnTick.Add(RadArchery._slingshotLookTickHook)
