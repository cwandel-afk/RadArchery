-- Firecracker Arrow: where a detonating arrow stops, a vanilla firecracker goes off. Shared: SP
-- and the MP server detonate; the shared nock action and the client radial ask hasIgniter.
-- SP copies IsoMolotovCocktail.Explode, the server ISPlaceTrap (place()). See firecracker-arrow.md

require "RadArcheryRegistry"

-- Debug: set true to trace each detonation in console.txt; false for release.
local DEBUG = false

-- File-local, not a closure per call, so getFirstEvalRecurse is always handed the same function.
local function isUsableIgniter(item)
    return RadArchery.isIgniter(item:getFullType(), item:hasTag(ItemTag.LIGHTER),
        item:getCurrentUses())
end
RadArchery.isUsableIgniter = isUsableIgniter

-- Bags are searched: getFirstEvalRecurse, never getFirstEval.
function RadArchery.findIgniter(inv)
    return inv:getFirstEvalRecurse(isUsableIgniter)
end

function RadArchery.hasIgniter(character)
    return character ~= nil and RadArchery.findIgniter(character:getInventory()) ~= nil
end

-- The ONE place an igniter is spent. It builds a real IsoTrap: an MP client calling it is a bug.
function RadArchery.detonateFirecracker(player, square)
    if isClient() then
        error("RadArchery.detonateFirecracker: called on an MP client, which would double the "
            .. "server's AddExplosiveTrap packet. Only the SP host or the MP server detonates.")
    end
    if player == nil or square == nil then return "no target" end

    -- Gone between nock and impact (dropped, or used up): a dud. Nothing spent, nothing goes off.
    local igniter = RadArchery.findIgniter(player:getInventory())
    if igniter == nil then
        if DEBUG then
            print(("[RadArchery] firecracker: dud at %d,%d,%d -- no igniter"):format(
                square:getX(), square:getY(), square:getZ()))
        end
        return "dud"
    end

    -- Before the spend, so a failed instance costs the player nothing.
    local weapon = instanceItem(RadArchery.FirecrackerItem)
    if weapon == nil then return "no item" end

    -- UseAndSync returns nothing, so the spend is counted before and after, never trusted.
    local usesBefore = DEBUG and igniter:getCurrentUses()
    igniter:UseAndSync()

    -- Four-argument constructor, vanilla ISPlaceTrap.lua:47's exact shape.
    local trap = IsoTrap.new(player, weapon, square:getCell(), square)
    local branch
    if isServer() then
        -- Adds, packets every client, then triggers; an unplaced trap's bang is SILENT on a server.
        trap:place()
        branch = "place"
    else
        -- IsoMolotovCocktail.Explode's non-client branch; a firecracker is never placed.
        if trap:shouldPlaceInWorldAfterThrowing() then square:AddTileObject(trap) end
        if trap:isInstantExplosion() then trap:triggerExplosion() end
        branch = "explode"
    end

    if DEBUG then
        print(("[RadArchery] firecracker: %s at %d,%d,%d via %s -- %s uses %s -> %s"):format(
            tostring(RadArchery.FirecrackerItem), square:getX(), square:getY(), square:getZ(),
            branch, igniter:getFullType(), tostring(usesBefore),
            tostring(igniter:getCurrentUses())))
    end
    return "detonated"
end
