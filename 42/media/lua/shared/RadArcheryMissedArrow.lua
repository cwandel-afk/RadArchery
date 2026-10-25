-- Missed arrows land: a bow shot that hits no zombie leaves its arrow on the ground. Shared because
-- the SP host and the MP server both call landMissedArrow; an MP client only ever sends.
-- The engine's own stop point is not Lua-exposed: 2026-10-05-missed-arrows-land-plan.md.

require "RadArcheryRegistry"
require "RadArcheryFirecracker"
local mathFloor, mathCeil, mathMax, mathMin = math.floor, math.ceil, math.max, math.min

-- Debug: set true to trace each landed arrow in console.txt; false for release.
local DEBUG = false

-- Matched by both doors -- RadArcheryTargetShot.lua sends, RadArcheryMissCommand.lua listens.
RadArchery.MissCommandModule = "RadArchery"
RadArchery.MissCommandName   = "missedArrowLand"

-- Perks.Archery is nil when perks.txt failed to parse; getPerkLevel(nil) would throw.
local function archeryLevel(character)
    if Perks and Perks.Archery then
        return character:getPerkLevel(Perks.Archery)
    end
    return 0
end

-- The engine re-randomises an offset of exactly 0.0 (IsoWorldInventoryObject's constructor).
local function subTile(v)
    return mathMax(0.01, mathMin(0.99, v))
end

-- Walls, doors, fences and stairs; then furniture; then a closed window. TRUE MEANS BLOCKED.
local function blockedBetween(prev, nextSquare, z)
    -- Walks the SECOND triple to the FIRST, so (next, prev) is prev->next (LosUtil.java:191-223).
    local walled = LosUtil.lineClearCollide(nextSquare:getX(), nextSquare:getY(), z,
                                            prev:getX(), prev:getY(), z, false)
    -- A low fence is flown over; a tall one (TallHoppable) still blocks (IsoGridSquare.java:1096).
    if walled and not prev:isHoppableTo(nextSquare) then return true end
    -- lineClearCollide passes bIgnoreSolid, so furniture never blocks it (LosUtil.java:215).
    if nextSquare:isSolid() then return true end
    -- ...and carves window frames out of its walls; the arity-1 overload, never the GetSquare one.
    local window = prev:getWindowTo(nextSquare)
    if window ~= nil and not window:isSmashed()
            and (not window:IsOpen() or window:isBarricaded()) then
        return true
    end
    return false
end

-- A real square's N or W edge, toward air; the jar takes a facing enum (ISMoveableSpriteProps).
local function edgeBlocked(owner, north)
    local facing = north and GridSquareEdgeFacingDirection.NORTH_SOUTH
        or GridSquareEdgeFacingDirection.EAST_WEST
    local window = owner:getWindow(facing)
    if window ~= nil then
        return not window:isSmashed() and (not window:IsOpen() or window:isBarricaded())
    end
    if owner:getDoor(facing) ~= nil then return owner:hasBlockedDoor(facing) end
    return owner:getWall(north) ~= nil
end

-- lineClearCollide skips an edge with no square (LosUtil.java:216); the E or S square owns it.
local function airEdgeBlocked(prev, nextSquare, px, py, nx, ny)
    if nx > px and nextSquare and edgeBlocked(nextSquare, false) then return true end
    if nx < px and prev and edgeBlocked(prev, false) then return true end
    if ny > py and nextSquare and edgeBlocked(nextSquare, true) then return true end
    if ny < py and prev and edgeBlocked(prev, true) then return true end
    return nextSquare ~= nil and nextSquare:isSolid()
end

-- Our own stop point, walked like raycastForTarget: quarter-tile samples along the look vector.
local function walkLine(owner, range)
    local look = owner:getLookVector(Vector2.new())
    local lookX, lookY = look:getX(), look:getY()
    local ox, oy = owner:getX(), owner:getY()
    local z = mathFloor(owner:getZ())
    local cell = owner:getCell()
    local perTile = RadArchery.MissStepsPerTile
    local steps = mathCeil(range * perTile)
    -- key -> the square, or false for open air; coords keep the air squares' x/y.
    local squares, coords = {}, {}

    local function squareKeyAt(i)
        local sx = mathFloor(ox + lookX * i / perTile)
        local sy = mathFloor(oy + lookY * i / perTile)
        local key = sx .. "," .. sy
        if squares[key] == nil then
            local square = cell:getGridSquare(sx, sy, z)
            -- Above ground no square exists over empty air; a nil one at z 0 is unloaded.
            if square == nil and (z <= 0 or cell:getGridSquare(sx, sy, 0) == nil) then return nil end
            squares[key] = square or false
            coords[key] = { sx, sy }
        end
        return key
    end

    local function isBlockedByKeys(prevKey, key)
        local prev, nextSquare = squares[prevKey], squares[key]
        if prev and nextSquare then return blockedBetween(prev, nextSquare, z) end
        if not prev and not nextSquare then return false end
        local p, n = coords[prevKey], coords[key]
        return airEdgeBlocked(prev or nil, nextSquare or nil, p[1], p[2], n[1], n[2])
    end

    local lastClear = RadArchery.missWalk(steps, squareKeyAt, isBlockedByKeys)
    return lastClear, steps, lookX, lookY, ox, oy, z, cell
end

local function countWorldObjects(square)
    return square:getWorldObjects():size()
end

-- The one mutator. It instanceItem()s a REAL arrow, so an MP client calling it is this mod's bug.
function RadArchery.landMissedArrow(player, weapon)
    if isClient() then
        error("RadArchery.landMissedArrow: called on an MP client, which would conjure an "
            .. "arrow the server never issued. The client must send the command instead.")
    end
    if player == nil or weapon == nil or weapon.getType == nil then return nil end

    -- Re-derived here, never taken from a caller: the key still names the arrow just fired.
    local arrow = RadArchery.loadedArrow(weapon)
    if arrow == nil then return nil end
    local range = RadArchery.launcherRange(weapon:getType(), archeryLevel(player),

        arrow.rangeMulti or 1.0)
    if range == nil then return nil end

    local lastClear, steps, lookX, lookY, ox, oy, z, cell = walkLine(player, range)
    local k = RadArchery.missLandingStep(lastClear, steps, ZombRand(1001) / 1000)

    local perTile = RadArchery.MissStepsPerTile
    local px, py = ox + lookX * k / perTile, oy + lookY * k / perTile
    local fx, fy = mathFloor(px), mathFloor(py)
    -- Landed in open air above ground: fall to the highest square that exists below it.
    local square, landZ = cell:getGridSquare(fx, fy, z), z
    while square == nil and landZ > 0 do
        landZ = landZ - 1
        square = cell:getGridSquare(fx, fy, landZ)
    end
    if square == nil then return nil end
    local x, y = subTile(px - fx), subTile(py - fy)

    -- Out of an upper-floor window or off a ledge: same x/y, first solid floor below.
    if not square:TreatAsSolidFloor() then
        square = square:getFloorSquareBelow()
        if square == nil then
            if DEBUG then
                print(("[RadArchery] missed arrow: no floor under %d,%d,%d"):format(fx, fy, z))
            end
            return "no floor"
        end
    end

    -- A bang round needs the landing square to know where the noise goes, then leaves nothing.
    if RadArchery.ammoBangs(arrow) then
        return RadArchery.bangPrimer(player, square)
    end

    -- ZombRand(100) is 0..99: 0 never breaks, 100 always does. A detonating arrow never rolls.
    local detonates = RadArchery.arrowDetonates(arrow)
    local toLand, outcome = arrow, "landed:whole"
    if detonates then
        toLand, outcome = { item = arrow.broken }, "landed:broken"
    elseif RadArchery.ammoGroundOnly(arrow) then
        -- The marble's own fixed chance: it never reads MissedArrowBreakChance (slingshot.md).
        if not RadArchery.groundOnlyKept(arrow, ZombRand(100)) then return "lost" end
    elseif RadArchery.rollMissBroken(RadArchery.getMissBreakChance(), ZombRand(100)) then
        if arrow.broken == nil then return "lost" end
        toLand, outcome = { item = arrow.broken }, "landed:broken"
    end

    local item = instanceItem(toLand.item)
    if not item then
        if DEBUG then
            print("[RadArchery] missed arrow: instanceItem returned nil for "
                .. tostring(toLand.item))
        end
        return nil
    end

    local before = DEBUG and countWorldObjects(square)
    -- The OBJECT overload: a type string mints a second item (arrow-recovery.md).
    square:AddWorldInventoryItem(item, x, y, 0.0)

    -- Counted after, not assumed: a won roll whose arrow never landed must not read as placed.
    if DEBUG then
        print(("[RadArchery] missed arrow: %s %s, clear to %d of %d, landed at step %d on"
            .. " %d,%d,%d +%.2f,%.2f -- world objects %d -> %d")
            :format(weapon:getType(), tostring(toLand.item), lastClear, steps, k,
                square:getX(), square:getY(), square:getZ(), x, y,
                before, countWorldObjects(square)))
    end
    -- After the placement, on the square the Broken twin lies on.
    if detonates then
        outcome = outcome .. "+" .. RadArchery.detonateFirecracker(player, square)
    end
    return outcome
end
