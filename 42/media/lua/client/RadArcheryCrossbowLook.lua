-- The crossbow's held look follows its state on EVERY client. The owner writes the look index to a
-- SYNCED anim variable; each client sets its copy's model index (cocked or not) AND puts that
-- look's bolt on the rail, per client, never networked (animation-variable-sync.md, crossbow.md).

require "RadArcheryRegistry"
require "RadArcheryAnimVars"
require "RadArcheryCrossbow"

local tonumber = tonumber
local isClient = isClient
local getOnlinePlayers = getOnlinePlayers
local instanceItem = instanceItem
local LOOK = RadArchery.AnimVars.CrossbowLook
local LOCATION = RadArchery.CrossbowBoltLocation

-- Every index the owner can write, from the registry; precomputed so a tick allocates no string.
local LOOK_STRING = { [0] = "0", [1] = "1" }
for _, row in pairs(RadArchery.CrossbowBolts) do
    LOOK_STRING[row.lookIndex] = tostring(row.lookIndex)
end

-- Per player: the value this client last wrote, so the packet goes out only on a change.
local written = {}
local pollTick = 0
local boltItems = {}

-- Built once per player per bolt, never per tick; a string to instanceItem (3 one-arg overloads).
local function boltItem(player, row)
    local perPlayer = boltItems[player]
    if perPlayer == nil then
        perPlayer = {}
        boltItems[player] = perPlayer
    end
    local item = perPlayer[row.item]
    if item == nil then
        item = instanceItem(row.item)
        perPlayer[row.item] = item
    end
    return item
end

-- Diff the engine's own list; never setAttachedItem/removeAttachedItem, both SEND (crossbow.md).
local function applyBolt(player, row)
    if not RadArchery.boltDisplayReady then return false end
    local want = nil
    if row ~= nil then
        want = boltItem(player, row)
        if want == nil then
            print("[RadArchery] bolt display: cannot build " .. tostring(row.item))
            return false
        end
    end
    if player:getAttachedItem(LOCATION) == want then return false end
    player:getAttachedItems():setItem(LOCATION, want)
    return true
end

-- `index` is the LOOK; single-arity setModelIndex(int) gets the MODEL (uncocked or cocked) only.
local function applyLook(player, item, index)
    local model = RadArchery.crossbowModelIndex(index)
    if model == nil then return end
    local changed = false
    if item:getModelIndex() ~= model then
        item:setModelIndex(model)
        changed = true
    end
    if applyBolt(player, RadArchery.crossbowBoltByLookIndex(index)) then changed = true end
    if changed then player:resetEquippedHandsModels() end
end

-- Not a crossbow in hand: take any bolt off. Skipped for a player we never showed one on.
local function clearBolt(player)
    if boltItems[player] == nil then return end
    if applyBolt(player, nil) then player:resetEquippedHandsModels() end
end

-- OWNER. The arity-0 INSTANCE isLocalPlayer: getPlayer() is player 0 only.
local function ownerUpdate(player)
    if not (player and player.isLocalPlayer and player:isLocalPlayer()) then return end
    local primary = player:getPrimaryHandItem()
    if not RadArchery.isCrossbow(primary) then
        clearBolt(player)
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
            else
                clearBolt(p)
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

-- An SP corpse copies the attached list (IsoDeadBody.java:326); OnCharacterDeath fires before that.
local function onCharacterDeath(character)
    if boltItems[character] ~= nil then applyBolt(character, nil) end
end
if RadArchery._crossbowLookDeathHook then
    Events.OnCharacterDeath.Remove(RadArchery._crossbowLookDeathHook)
end
RadArchery._crossbowLookDeathHook = onCharacterDeath
Events.OnCharacterDeath.Add(RadArchery._crossbowLookDeathHook)
