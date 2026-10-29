-- Two traps: a Firecracker Arrow's vanilla firecracker and the shotgun primer's noise-only bang.
-- Shared: SP and the MP server set them off; the nock action and the radial ask hasIgniter.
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

-- The ONE place a trap is built, for both callers. Returns the branch taken, for the DEBUG line.
local function placeAndTrigger(player, weapon, square)
    -- Four-argument constructor, vanilla ISPlaceTrap.lua:47's exact shape.
    local trap = IsoTrap.new(player, weapon, square:getCell(), square)
    if isServer() then
        -- Adds, packets every client, then triggers; an unplaced trap's bang is SILENT on a server.
        trap:place()
        return "place"
    end
    -- IsoMolotovCocktail.Explode's non-client branch; a firecracker is never placed.
    if trap:shouldPlaceInWorldAfterThrowing() then square:AddTileObject(trap) end
    if trap:isInstantExplosion() then trap:triggerExplosion() end
    return "explode"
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

    local branch = placeAndTrigger(player, weapon, square)

    if DEBUG then
        print(("[RadArchery] firecracker: %s at %d,%d,%d via %s -- %s uses %s -> %s"):format(
            tostring(RadArchery.FirecrackerItem), square:getX(), square:getY(), square:getZ(),
            branch, igniter:getFullType(), tostring(usesBefore),
            tostring(igniter:getCurrentUses())))
    end
    return "detonated"
end

-- The primer's bang: noise only. No igniter and nothing spent -- the shot was the spend.
function RadArchery.bangPrimer(player, square)
    if isClient() then
        error("RadArchery.bangPrimer: called on an MP client, which would double the "
            .. "server's AddExplosiveTrap packet. Only the SP host or the MP server bangs.")
    end
    if player == nil or square == nil then return "no target" end
    local weapon = instanceItem(RadArchery.PrimerBangItem)
    if weapon == nil then return "no item" end
    local branch = placeAndTrigger(player, weapon, square)
    if DEBUG then
        print(("[RadArchery] primer: %s at %d,%d,%d via %s"):format(
            RadArchery.PrimerBangItem, square:getX(), square:getY(), square:getZ(), branch))
    end
    return "banged"
end
