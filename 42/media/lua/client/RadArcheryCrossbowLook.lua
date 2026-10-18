-- The crossbow's held look follows its state on EVERY client. The owner derives the look index
-- and writes it to a SYNCED anim variable; each client applies it to its own copy of that
-- player's crossbow with setModelIndex + resetEquippedHandsModels (animation-variable-sync.md).

require "RadArcheryRegistry"
require "RadArcheryAnimVars"
require "RadArcheryCrossbow"

local tonumber = tonumber
local isClient = isClient
local getOnlinePlayers = getOnlinePlayers
local LOOK = RadArchery.AnimVars.CrossbowLook

-- Every index the owner can write, from the registry; precomputed so a tick allocates no string.
local LOOK_STRING = { [0] = "0", [1] = "1" }
for _, row in pairs(RadArchery.CrossbowBolts) do
    LOOK_STRING[row.lookIndex] = tostring(row.lookIndex)
end

-- Per player: the value this client last wrote, so the packet goes out only on a change.
local written = {}
local pollTick = 0

-- Single-arity setModelIndex(int); the reset queues ModelManager.ResetEquippedNextFrame.
local function applyLook(player, item, index)
    if item:getModelIndex() ~= index then
        item:setModelIndex(index)
        player:resetEquippedHandsModels()
    end
end

-- OWNER. The arity-0 INSTANCE isLocalPlayer: getPlayer() is player 0 only.
local function ownerUpdate(player)
    if not (player and player.isLocalPlayer and player:isLocalPlayer()) then return end
    local primary = player:getPrimaryHandItem()
    if not RadArchery.isCrossbow(primary) then
        if written[player] ~= nil and written[player] ~= "" then
            player:setVariable(LOOK, "")
            written[player] = ""
        end
        return
    end

    local index = RadArchery.crossbowLookIndex(RadArchery.crossbowItemState(primary),
                                               RadArchery.loadedArrow(primary))
    local value = LOOK_STRING[index]
    if value ~= nil and written[player] ~= value then
        player:setVariable(LOOK, value)
        written[player] = value
    end
    applyLook(player, primary, index)
end

local function onEquipPrimary(player, item)
    ownerUpdate(player)
end

-- OBSERVER. OnPlayerUpdate never fires for a remote player, so this polls; MP client only.
local function observerTick()
    if not isClient() then return end
    pollTick = pollTick + 1
    if pollTick < RadArchery.CrossbowLookPollTicks then return end
    pollTick = 0

    local players = getOnlinePlayers()
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if not p:isLocalPlayer() then
            local item = p:getPrimaryHandItem()
            if RadArchery.isCrossbow(item) then
                local index = tonumber(p:getVariableString(LOOK))
                if index ~= nil and LOOK_STRING[index] ~= nil then
                    applyLook(p, item, index)
                end
            end
        end
    end
end

-- Removal by stored reference, so /reloadlua replaces the listeners instead of doubling them.
if RadArchery._crossbowLookOwnerHook then
    Events.OnPlayerUpdate.Remove(RadArchery._crossbowLookOwnerHook)
end
if RadArchery._crossbowLookEquipHook then
    Events.OnEquipPrimary.Remove(RadArchery._crossbowLookEquipHook)
end
if RadArchery._crossbowLookTickHook then
    Events.OnTick.Remove(RadArchery._crossbowLookTickHook)
end
RadArchery._crossbowLookOwnerHook = ownerUpdate
RadArchery._crossbowLookEquipHook = onEquipPrimary
RadArchery._crossbowLookTickHook = observerTick
Events.OnPlayerUpdate.Add(RadArchery._crossbowLookOwnerHook)
Events.OnEquipPrimary.Add(RadArchery._crossbowLookEquipHook)
Events.OnTick.Add(RadArchery._crossbowLookTickHook)
