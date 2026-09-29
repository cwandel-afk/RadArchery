-- Arrow Repair's client half: the Repair option, the one-action-per-arrow queue, and the result
-- tally. lua/client, never run on a server (GameServer.java:1453) -- the roll is not here.

require "TimedActions/ISTimedActionQueue"
require "RadArcheryRegistry"
require "TimedActions/RadArcheryArrowRepairAction"
require "RadArcheryArrowRepairModal"

-- batchId -> { character, total, repaired, destroyed, refused, actions }. Local: never networked.
local batches = {}
local batchCounter = 0

-- A number, not a string: it crosses the wire as a double and must compare exactly on return.
local function newBatchId()
    batchCounter = (batchCounter + 1) % 1000
    return getTimestampMs() * 1000 + batchCounter
end

local function finishBatch(batchId)
    local batch = batches[batchId]
    if batch == nil then return end
    batches[batchId] = nil
    RadArchery.ArrowRepairModal.finish(batchId)
    HaloTextHelper.addText(batch.character,
        getText("IGUI_RadArcheryRepair_Result", batch.repaired, batch.destroyed))
end

-- ONE tally for both paths, so single player and MP cannot count a result differently.
local function recordResult(args)
    local batch = args and batches[args.batchId]
    if batch == nil then
        if RadArchery.Debug then
            print("[RadArchery] arrow repair: result for unknown batch "
                  .. tostring(args and args.batchId))
        end
        return
    end
    local success = nil
    if args.refused then
        batch.refused = batch.refused + 1
    elseif args.success then
        batch.repaired = batch.repaired + 1
        success = true
    else
        batch.destroyed = batch.destroyed + 1
        success = false
    end
    RadArchery.ArrowRepairModal.updateResult(args.batchId, success)
    if batch.repaired + batch.destroyed + batch.refused >= batch.total then
        finishBatch(args.batchId)
    end
end

-- The single-player door RadArcheryArrowRepairAction:complete() calls directly.
RadArchery.reportArrowRepairResult = recordResult

-- Any interruption ends the batch as Cancel does; vanilla's stop() already emptied the queue.
RadArchery.onArrowRepairStopped = finishBatch

-- Queues one action per REAL broken arrow in the clicked container, never counting items[1].
function RadArchery.queueArrowRepair(character, representative, materialType, wantCount)
    local container = representative and representative:getContainer()
    if container == nil or RadArchery.arrowRepairMaterialCost(materialType) == nil then
        return nil
    end

    local fullType = representative:getFullType()
    local chosen = {}
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        if #chosen >= wantCount then break end
        local item = items:get(i)
        if item:getFullType() == fullType then table.insert(chosen, item) end
    end
    if #chosen == 0 then return nil end

    local batchId = newBatchId()
    local batch = { character = character, total = 0, repaired = 0, destroyed = 0, refused = 0,
                    actions = {} }
    -- ISWidgetHandCraftControl:startHandcraft's shape: one queued action per unit of work.
    for _, item in ipairs(chosen) do
        local action = RadArcheryArrowRepairAction:new(character, item, materialType, batchId)
        -- add() refuses silently while asleep or dragging a corpse, so count only what landed.
        if ISTimedActionQueue.add(action) ~= nil then
            table.insert(batch.actions, action)
            batch.total = batch.total + 1
        end
    end
    if batch.total == 0 then return nil end
    batches[batchId] = batch
    return batchId
end

-- Pending ones leave one by one; stopping the RUNNING one resets the whole queue (vanilla's stop).
function RadArchery.cancelArrowRepair(batchId)
    local batch = batches[batchId]
    if batch == nil then return end

    local queue = ISTimedActionQueue.getTimedActionQueue(batch.character)
    local running = nil
    for _, action in ipairs(batch.actions) do
        local index = queue:indexOf(action)
        if index == 1 then
            running = action
        elseif index > 1 then
            action:forceCancel()
            queue:removeFromQueue(action)
        end
    end
    if running ~= nil then
        running:forceStop()
    end

    -- Stage-0 #2: cancelling reports whatever has already landed, exactly as finishing does.
    finishBatch(batchId)
end

-- SCOPED by BrokenToArrowKey, so a whole arrow -- or anything else -- never shows the option.
local function onFillInventoryObjectContextMenu(playerNum, context, items)
    local character = getSpecificPlayer(playerNum)
    if character == nil then return end

    local broken
    for _, selected in ipairs(items) do
        local item = selected
        if not instanceof(selected, "InventoryItem") then
            -- items[1] only IDENTIFIES the stack; it repeats items[2] (ISInventoryPane.lua:2180).
            item = selected.items and selected.items[1]
        end
        -- The host re-finds the arrow in the character's own inventory, so a loot pane is refused.
        if item and RadArchery.BrokenToArrowKey[item:getFullType()] ~= nil
                and character:getInventory():containsRecursive(item) then
            broken = item
            break
        end
    end
    if broken == nil then return end

    context:addOption(getText("IGUI_RadArchery_RepairContextOption"), nil,
        function() RadArchery.ArrowRepairModal.open(character, broken) end)
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryObjectContextMenu)

-- The MP door. Removed by stored reference first, so /reloadlua cannot count a result twice.
local function onServerCommand(module, command, args)
    if module ~= RadArchery.ArrowRepairModule then return end
    if command ~= RadArchery.ArrowRepairResultCommand then return end
    recordResult(args)
end

if RadArchery._arrowRepairCommandHook then
    Events.OnServerCommand.Remove(RadArchery._arrowRepairCommandHook)
end
RadArchery._arrowRepairCommandHook = onServerCommand
Events.OnServerCommand.Add(onServerCommand)
