-- Repair one broken arrow on a Fletching roll (2026-09-29-arrow-repair-modal-plan.md). lua/shared,
-- or NetTimedAction.java:143-172 finds no class on a server; complete() is OWN, or
-- LuaTimedActionNew.java:77-79 skips MP sync. No serverStart: wall-clock, as ISRepairClothing.

require "TimedActions/ISBaseTimedAction"
require "RadArcheryRegistry"

RadArcheryArrowRepairAction = ISBaseTimedAction:derive("RadArcheryArrowRepairAction")

-- Spelled once; the listener in RadArcheryArrowRepairAccess.lua reads these, never a literal.
RadArchery.ArrowRepairModule = "RadArchery"
RadArchery.ArrowRepairResultCommand = "ArrowRepairResult"

-- ISEntityUI.FindCraftSurface (ISEntityUI.lua:589-620) as a boolean, shared so both hosts agree.
function RadArchery.arrowRepairHasSurface(character)
    if character == nil then return false end
    local origin = character:getSquare()
    if origin == nil then return false end

    local radius = RadArchery.ArrowRepairSurfaceRadius
    local cell = getCell()
    local sx, sy, sz = character:getX(), character:getY(), character:getZ()
    local done = {}
    for r = 0, radius do
        for x = sx - r, sx + r do
            for y = sy - r, sy + r do
                local square = cell:getGridSquare(x, y, sz)
                if square and origin:canReachTo(square) and not done[square] then
                    local objects = square:getObjects()
                    -- Index 0 is the floor, which vanilla never offers as a surface.
                    for i = 1, objects:size() - 1 do
                        -- isGenericCraftingSurface + canReachTo, IsoGameCharacter.java:16909-16911.
                        if character:canUseAsGenericCraftingSurface(objects:get(i)) then
                            return true
                        end
                    end
                    done[square] = true
                end
            end
        end
    end
    return false
end

-- Uses of one material type across the whole inventory, bags included. Drainables only.
local function materialUses(inventory, materialType)
    local items = inventory:getAllTypeRecurse(materialType)
    local total = 0
    for i = 0, items:size() - 1 do
        total = total + items:get(i):getCurrentUses()
    end
    return total, items
end

-- The PARAMETER NAMES are the wire format (NetTimedAction.java:37-56) -- store each verbatim.
function RadArcheryArrowRepairAction:new(character, brokenItem, materialType, batchId)
    local o = ISBaseTimedAction.new(self, character)
    o.brokenItem = brokenItem
    o.materialType = materialType
    o.batchId = batchId
    o.maxTime = o:getDuration()
    return o
end

-- A started MP copy trusts the server, or its removal resets the WHOLE queue (ISRepairClothing).
function RadArcheryArrowRepairAction:isValid()
    if isClient() and self.started then return true end
    if self.brokenItem == nil then return false end
    if isClient() then
        -- ISReloadWeaponAction:isValid's re-resolution: the client's own copy, by id.
        local item = self.character:getInventory():getItemById(self.brokenItem:getID())
        if item == nil then return false end
        self.brokenItem = item
    elseif not self.character:getInventory():containsRecursive(self.brokenItem) then
        return false
    end
    if RadArchery.BrokenToArrowKey[self.brokenItem:getFullType()] == nil then return false end
    return RadArchery.arrowRepairHasSurface(self.character)
end

function RadArcheryArrowRepairAction:start()
    if isClient() then
        self.started = true
    end
    -- A vanilla clip, ISCleanBandage.lua:22 -- no new animation for this.
    self:setActionAnim("Craft")
end

-- Walking off, Escape, a lost surface all land here (LuaTimedActionNew.java:144). Client-only hook.
function RadArcheryArrowRepairAction:stop()
    ISBaseTimedAction.stop(self)
    if RadArchery.onArrowRepairStopped then
        RadArchery.onArrowRepairStopped(self.batchId)
    end
end

-- A real number, never -1: that is what lets NetTimedAction time it without a serverStart.
function RadArcheryArrowRepairAction:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return RadArchery.ArrowRepairTimePerArrow
end

-- Direct call in TRUE single player only: a hosting player has lua/client too and would see two.
local function report(character, args)
    if isServer() then
        sendServerCommand(character, RadArchery.ArrowRepairModule,
                          RadArchery.ArrowRepairResultCommand, args)
    elseif not isClient() then
        -- Client-only global, nil on a server -- the idiom RadArchery.actionQueued documents.
        if RadArchery.reportArrowRepairResult then
            RadArchery.reportArrowRepairResult(args)
        end
    end
end

-- ONCE, authoritative host only (LuaTimedActionNew.java:161-168); trusts nothing the client sent.
function RadArcheryArrowRepairAction:complete()
    local character = self.character
    local inventory = character:getInventory()
    local broken = self.brokenItem
    local cost = RadArchery.arrowRepairMaterialCost(self.materialType)

    local refusal = nil
    if broken == nil or not inventory:containsRecursive(broken) then
        refusal = "the broken arrow is gone"
    elseif RadArchery.BrokenToArrowKey[broken:getFullType()] == nil then
        refusal = "not a broken arrow: " .. tostring(broken:getFullType())
    elseif cost == nil then
        refusal = "not a repair material: " .. tostring(self.materialType)
    elseif not RadArchery.arrowRepairHasSurface(character) then
        refusal = "no crafting surface in reach"
    end

    local uses, materials = 0, nil
    if refusal == nil then
        uses, materials = materialUses(inventory, self.materialType)
        if uses < cost then
            refusal = "needs " .. cost .. " uses of " .. self.materialType .. ", has " .. uses
        end
    end

    if refusal ~= nil then
        -- LOUD: a refused repair spends nothing, and nothing on screen says why.
        print("[RadArchery] arrow repair refused: " .. refusal)
        report(character, { batchId = self.batchId, refused = true })
        return true
    end

    local arrowKey = RadArchery.BrokenToArrowKey[broken:getFullType()]
    local arrow = RadArchery.BowArrows[arrowKey]
    -- The server's OWN Fletching level; the client's displayed chance is never consulted.
    local chance = RadArchery.arrowRepairChance(character:getPerkLevel(Perks.Fletching))
    local success = ZombRand(100) < chance

    -- Removed first and confirmed by COUNT, so a remove that did not land spends nothing.
    local container = broken:getContainer()
    local before = container:getItems():size()
    container:Remove(broken)
    if container:getItems():size() >= before then
        print("[RadArchery] arrow repair: removing " .. tostring(broken:getFullType())
              .. " did not land -- nothing spent")
        report(character, { batchId = self.batchId, refused = true })
        return true
    end
    sendRemoveItemFromContainer(container, broken)

    -- One use per UseAndSync, synced on a server, rolling to the next item -- the old cordage rows.
    local needed = cost
    for i = 0, materials:size() - 1 do
        local item = materials:get(i)
        while needed > 0 and item:getCurrentUses() > 0 do
            item:UseAndSync()
            needed = needed - 1
        end
        if needed <= 0 then break end
    end

    if success then
        -- RadArchery.stowArrow's shape minus the quiver: back where the broken one was.
        local whole = instanceItem(arrow.item)
        local placed = false
        if whole ~= nil and container:isItemAllowed(whole) then
            -- Three-argument hasRoomFor: the only overload without a same-arity twin.
            local weight = whole:getUnequippedWeight()
            if container:hasRoomFor(character, weight, weight) then
                local count = container:getItems():size()
                container:AddItem(whole)
                if container:getItems():size() > count then
                    sendAddItemToContainer(container, whole)
                    placed = true
                end
            end
        end
        if whole ~= nil and not placed then
            inventory:AddItem(whole)
            sendAddItemToContainer(inventory, whole)
        elseif whole == nil then
            print("[RadArchery] arrow repair: instanceItem returned nil for "
                  .. tostring(arrow.item))
        end
    end

    -- Flat, win or lose -- ISRepairClothing's addXp shape. Arity 3 dodges AddXP(HandWeapon, int).
    addXp(character, Perks.Fletching, RadArchery.ArrowRepairXpPerAttempt)

    report(character, { batchId = self.batchId, success = success })
    return true
end
