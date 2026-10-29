-- The archery target: constants, identity, facing, the hit geometry and the ONE mutator. Shared
-- because the SP host and the MP server both call resolveTargetHit; an MP client never does.
-- Design, engine citations and the tuning workflow: 2026-09-14-archery-target-v3-plan.md.

require "RadArcheryRegistry"
require "RadArcheryFirecracker"
local mathFloor, mathCeil = math.floor, math.ceil

-- Debug: set true to trace each resolved hit in console.txt; false for release.
local DEBUG = false

RadArchery.TargetCommandModule = "RadArchery"
RadArchery.TargetCommandName   = "archeryTargetHit"

-- The identity marker, written once by OnCreate. modData, NEVER the sprite: no tile is ours alone.
RadArchery.TargetModDataKey = "RadArchery_Target"

-- Facing fallback, "N"/"E"/"S"/"W". Read only when the tile's own Facing property is missing.
RadArchery.TargetFacingModDataKey = "RadArchery_TargetFacing"

-- Marks a LODGED ARROW, not the target -- a separate key so an arrow is never taken for one.
RadArchery.TargetLodgedModDataKey = "RadArchery_TargetLodged"

-- Face-lodged arrows before the rest fall flat at the base. Fixed by design, not a sandbox option.
RadArchery.TargetArrowCapacity = 20

-- Raycast samples per tile along the look vector; each newly entered square is checked once.
RadArchery.TargetRaycastStepsPerTile = 4

-- Face ellipse, tuned 2026-09-15 on an EAST target; the other facings are it turned 90 degrees.
RadArchery.TargetFaceDepth = 0.5         -- tile centre out to where the shaft is pinned
RadArchery.TargetFaceAcross = 0.055      -- the face's centre, sideways off the tile centre
RadArchery.TargetFaceRadiusAcross = 0.225
RadArchery.TargetFaceZoff = 0.375        -- in floor heights (x96 px): the face's centre
RadArchery.TargetFaceRadiusUp = 0.125

-- Out of the face, and its sideways axis, per facing: E's frame turned a quarter at a time.
RadArchery.TargetFaceFrames = {
    E = { out = { 1, 0 },  across = { 0, 1 } },
    S = { out = { 0, 1 },  across = { -1, 0 } },
    W = { out = { -1, 0 }, across = { 0, -1 } },
    N = { out = { 0, -1 }, across = { 1, 0 } },
}

-- worldXRotation degrees that lift the shaft off the ground plane.
RadArchery.TargetFaceTiltX = 0

-- worldZRotation per facing, all four confirmed in game 2026-09-15. A lookup, not a formula.
RadArchery.TargetFaceYawByFacing = { N = 0, E = 90, S = 180, W = 270 }
RadArchery.TargetFaceYawJitter = 15      -- +/- degrees, so a full target doesn't look combed

-- Overflow arrows lie flat on the floor, like any dropped item.
RadArchery.TargetBaseZoff = 0.0

-- Where overflow arrows fall, kept after testing. NEVER exactly 0.0 on either axis.
RadArchery.TargetBaseOffsets = {
    { 0.30, 0.70 }, { 0.70, 0.70 }, { 0.30, 0.30 }, { 0.70, 0.30 },
}

-- Aim highlight, fill and outline. NOT getWorldItemHighlightColor(): a user-set debug colour.
RadArchery.TargetHighlightColor = { r = 0.2, g = 1.0, b = 0.35, a = 0.5 }

-- Perks.Archery is nil when perks.txt failed to parse; getPerkLevel(nil) would throw.
local function archeryLevel(character)
    if Perks and Perks.Archery then
        return character:getPerkLevel(Perks.Archery)
    end
    return 0
end

-- modData only. A sprite check would flag any player-built object sharing the tile.
function RadArchery.isTargetObject(object)
    return object ~= nil and object.hasModData ~= nil and object:hasModData()
        and object:getModData()[RadArchery.TargetModDataKey] == true
end

-- getObjects() is a 0-indexed Java list.
function RadArchery.findTargetOnSquare(square)
    if square == nil then return nil end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        if RadArchery.isTargetObject(object) then return object end
    end
    return nil
end

-- The tile's own Facing first, then OnCreate's copy, then "N". NEVER getDir(): always N here.
function RadArchery.targetFacing(object)
    local sprite = object.getSprite and object:getSprite()
    local dir = sprite and sprite.getFacing and sprite:getFacing()
    if dir ~= nil then return dir:toString() end
    local md = object.getModData and object:getModData()
    local stored = md and md[RadArchery.TargetFacingModDataKey]
    if type(stored) == "string" then return stored end
    return "N"
end

local FACING_VECTORS = { N = { 0, -1 }, E = { 1, 0 }, S = { 0, 1 }, W = { -1, 0 } }

-- DEBUG only: the shot's line, which side of the target the shooter stood, how far it passed.
local function traceRay(owner, lookX, lookY, range, outcome, tx, ty)
    local ox, oy = owner:getX(), owner:getY()
    local cell, z = owner:getCell(), math.floor(owner:getZ())
    if tx == nil then
        -- A miss: name the target AHEAD that the line passed closest to, within range.
        local r, bestOff = math.ceil(range), nil
        for x = math.floor(ox) - r, math.floor(ox) + r do
            for y = math.floor(oy) - r, math.floor(oy) + r do
                local ahead = (x + 0.5 - ox) * lookX + (y + 0.5 - oy) * lookY > 0
                if ahead and RadArchery.findTargetOnSquare(cell:getGridSquare(x, y, z)) ~= nil then
                    local off = math.abs((x + 0.5 - ox) * lookY - (y + 0.5 - oy) * lookX)
                    if bestOff == nil or off < bestOff then tx, ty, bestOff = x, y, off end
                end
            end
        end
    end
    local line = ("[RadArchery] target ray: from %.2f,%.2f look %.3f,%.3f range %.1f -> %s")
        :format(ox, oy, lookX, lookY, range, outcome)
    if tx == nil then print(line .. " (no target within range)") return end

    local target = RadArchery.findTargetOnSquare(cell:getGridSquare(tx, ty, z))
    local facing = RadArchery.targetFacing(target)
    local fv = FACING_VECTORS[facing] or FACING_VECTORS.N
    local rx, ry = ox - (tx + 0.5), oy - (ty + 0.5)
    local front, lateral = rx * fv[1] + ry * fv[2], math.abs(rx * fv[2] - ry * fv[1])
    local side = (front > lateral and "FRONT") or (-front > lateral and "BACK") or "SIDE"
    local cx, cy = tx + 0.5 - ox, ty + 0.5 - oy
    print(line .. (" | target %d,%d facing %s, shooter at its %s, %.1f tiles away,"
        .. " line passes %.2f tiles from its centre")
        :format(tx, ty, facing, side, math.sqrt(cx * cx + cy * cy),
                math.abs(cx * lookY - cy * lookX)))
end

-- Furniture is never a ranged candidate for the engine, so this is our own CalcHitListWindow.
function RadArchery.raycastForTarget(owner, weapon)
    if owner == nil or weapon == nil or weapon.getType == nil then return nil end

    local arrow = RadArchery.loadedArrow(weapon)
    local range = RadArchery.launcherRange(weapon:getType(), archeryLevel(owner),
        arrow and arrow.rangeMulti or 1.0)
    if range == nil then return nil end

    local look = owner:getLookVector(Vector2.new())
    local lookX, lookY = look:getX(), look:getY()
    local originX, originY = owner:getX(), owner:getY()
    local z = mathFloor(owner:getZ())
    local cell = owner:getCell()
    local stepLength = 1 / RadArchery.TargetRaycastStepsPerTile
    local steps = mathCeil(range * RadArchery.TargetRaycastStepsPerTile)
    local checked = {}

    for i = 1, steps do
        local sx = mathFloor(originX + lookX * stepLength * i)
        local sy = mathFloor(originY + lookY * stepLength * i)
        local key = sx .. "," .. sy
        if not checked[key] then
            checked[key] = true
            local square = cell:getGridSquare(sx, sy, z)
            if RadArchery.findTargetOnSquare(square) ~= nil then
                -- TRUE MEANS BLOCKED. The target's solidtrans tile does not cull its own test.
                if LosUtil.lineClearCollide(owner:getXi(), owner:getYi(), owner:getZi(),
                                            sx, sy, z, false) then
                    if DEBUG then traceRay(owner, lookX, lookY, range, "LOS BLOCKED", sx, sy) end
                    return nil
                end
                if DEBUG then traceRay(owner, lookX, lookY, range, "HIT", sx, sy) end
                return square
            end
        end
    end
    if DEBUG then traceRay(owner, lookX, lookY, range, "MISS") end
    return nil
end

-- Lodged arrows already on the square, face and base alike; the capacity counts both.
local function countLodgedArrows(square)
    local count = 0
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local item = objects:get(i):getItem()
        if item ~= nil and item:hasModData()
                and item:getModData()[RadArchery.TargetLodgedModDataKey] == true then
            count = count + 1
        end
    end
    return count
end

-- The engine re-randomises an offset of exactly 0.0 (IsoWorldInventoryObject's constructor).
local function subTile(v)
    return math.max(0.01, math.min(0.99, v))
end

-- Uniform inside the unit disc, by rejection, on the engine's RNG.
local function discPoint()
    for _ = 1, 16 do
        local u, v = ZombRand(2001) / 1000 - 1, ZombRand(2001) / 1000 - 1
        if u * u + v * v <= 1 then return u, v end
    end
    return 0, 0
end

-- Where on the face, and at what yaw, the next arrow sticks.
local function facePlacement(facing)
    local frames = RadArchery.TargetFaceFrames
    local frame = frames[facing] or frames.N
    local u, v = discPoint()
    local depth = RadArchery.TargetFaceDepth
    local across = RadArchery.TargetFaceAcross + u * RadArchery.TargetFaceRadiusAcross
    local x = 0.5 + frame.out[1] * depth + frame.across[1] * across
    local y = 0.5 + frame.out[2] * depth + frame.across[2] * across
    local zoff = RadArchery.TargetFaceZoff + v * RadArchery.TargetFaceRadiusUp
    local jitter = RadArchery.TargetFaceYawJitter
    local yaw = (RadArchery.TargetFaceYawByFacing[facing] or 0) + ZombRand(2 * jitter + 1) - jitter
    -- A NEGATIVE worldZRotation is re-randomised when the world object is rebuilt.
    if yaw < 0 then yaw = yaw + 360 end
    return subTile(x), subTile(y), zoff, yaw % 360
end

-- The one mutator. It instanceItem()s a REAL arrow, so an MP client calling it is this mod's bug.
function RadArchery.resolveTargetHit(player, weapon, square)
    if isClient() then
        error("RadArchery.resolveTargetHit: called on an MP client, which would conjure an "
            .. "arrow the server never issued. The client must send the command instead.")
    end
    if player == nil or weapon == nil or square == nil then return nil end

    -- Re-derived here, never taken from a caller: the key still names the arrow just fired.
    local arrow = RadArchery.loadedArrow(weapon)
    if arrow == nil then return nil end

    -- Archery is a BOW skill; a crossbow earns it only while CrossbowUsesArchery is on.
    if RadArchery.weaponUsesArchery(weapon) then
        local archery = archeryLevel(player)
        local cap = RadArchery.getTargetXpCapLevel()
        -- Cap 0 means NO CAP. No Perks.Archery means RadArcheryXP.lua already printed why.
        if Perks and Perks.Archery and not (cap ~= 0 and archery >= cap) then
            local xp = RadArchery.archeryXpAmount(archery,
                player:getXp():getPerkBoost(Perks.Archery) == 0, 1,
                RadArchery.TargetArcheryXpPerHit)
            local before = DEBUG and player:getXp():getXP(Perks.Archery)
            addXp(player, Perks.Archery, xp)
            -- Counted, not assumed: what actually LANDED, which the engine scales after addXp.
            if DEBUG then
                local after = player:getXp():getXP(Perks.Archery)
                print(("[RadArchery] target XP: Archery %d, cap %d, passed %.3f, %.3f -> %.3f"
                    .. " (landed %.3f)"):format(archery, cap, xp, before, after, after - before))
            end
        elseif DEBUG then
            print(("[RadArchery] target XP: none -- Archery %d is at or over the cap %d")
                :format(archery, cap))
        end
    else
        -- Slingshot on Aiming: vanilla's rule at the reduced scale, capped on the Aiming level.
        local scale = RadArchery.weaponAimingXpScale(weapon)
        if scale ~= nil and Perks and Perks.Aiming then
            local aiming = player:getPerkLevel(Perks.Aiming)
            local cap = RadArchery.getTargetXpCapLevel()
            if not (cap ~= 0 and aiming >= cap) then
                addXp(player, Perks.Aiming, RadArchery.aimingXpAmount(aiming, 1, scale))
            end
        end
    end


    -- A bang round skips the recovery roll and the drop: the noise is the whole outcome.
    if RadArchery.ammoBangs(arrow) then
        return RadArchery.bangPrimer(player, square)
    end

    -- A detonating arrow skips the roll and ALWAYS lodges its Broken twin, then goes off.
    local detonates = RadArchery.arrowDetonates(arrow)
    if not detonates then
        -- ZombRand(100) is 0..99, so 0 never recovers and 100 always does.
        local chance = RadArchery.getTargetRecoverChance()
        local roll = ZombRand(100)
        if roll >= chance then
            if DEBUG then
                print(("[RadArchery] target hit: not recovered (rolled %d, needed < %d)")
                    :format(roll, chance))
            end
            return "not recovered"
        end
    end

    local lodgeType = detonates and arrow.broken or arrow.item
    local item = instanceItem(lodgeType)
    if not item then
        if DEBUG then
            print("[RadArchery] target hit: instanceItem returned nil for " .. tostring(lodgeType))
        end
        return nil
    end
    -- A ground-only round drops flat on the square: no face slot, no lodged flag (slingshot.md).
    if RadArchery.ammoGroundOnly(arrow) then
        square:AddWorldInventoryItem(item, subTile(ZombRand(100) / 100),
            subTile(ZombRand(100) / 100), 0.0)
        return "ground"
    end
    item:getModData()[RadArchery.TargetLodgedModDataKey] = true

    local target = RadArchery.findTargetOnSquare(square)
    local facing = target and RadArchery.targetFacing(target) or "N"

    local lodged = countLodgedArrows(square)
    local faceMode = lodged < RadArchery.TargetArrowCapacity
    local x, y, zoff, yaw
    if faceMode then
        x, y, zoff, yaw = facePlacement(facing)
    else
        local base = RadArchery.TargetBaseOffsets
        local offset = base[((lodged - RadArchery.TargetArrowCapacity) % #base) + 1]
        x, y, zoff = offset[1], offset[2], RadArchery.TargetBaseZoff
    end

    -- The OBJECT overload: a type string mints a second item (arrow-recovery.md).
    square:AddWorldInventoryItem(item, x, y, zoff)

    if faceMode then
        -- On the OBJECT, and it only stops the height-snap. Never the item's drag-editor flag.
        local obj = item:getWorldItem()
        obj:setExtendedPlacement(true)
        item:setWorldXRotation(RadArchery.TargetFaceTiltX)
        item:setWorldZRotation(yaw)
        if isServer() then
            obj:syncExtendedPlacement()
        end
    end

    -- Counted after, not assumed: a won roll whose arrow never landed must not read as placed.
    if DEBUG then
        print(("[RadArchery] target hit: %s %s, facing %s, at %.2f,%.2f,%.2f yaw %s,"
            .. " lodged %d -> %d"):format(lodgeType,
                faceMode and "in the face" or "at the base", facing, x, y, zoff,
                tostring(yaw), lodged, countLodgedArrows(square)))
    end
    local outcome = faceMode and "face" or "base"
    if detonates then
        outcome = outcome .. "+" .. RadArchery.detonateFirecracker(player, square)
    end
    return outcome
end
