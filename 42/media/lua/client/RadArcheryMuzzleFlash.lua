-- Puts out the gunshot light a bow throws at night. The engine gives no way to decline it, so it
-- is created and then zeroed inside the ONE frame window OnRenderTick sits in -- every other hook
-- runs before the light exists or after it is gone, both silently. See muzzle-flash.md.

require "RadArcheryRegistry"

-- Debug: set true to trace each suppressed light in console.txt; false for release.
local DEBUG = false

-- The radius EffectsManager hardcodes, and the only property Lua can read back off the light.
local FLASH_RADIUS = 18

-- Flat rather than per player: two players firing in one frame need the LOWER mark, not a pair.
local sweepDue = false
local windowStart = 0

local function isBow(item)
    return item and item.getType and RadArchery.Launchers[item:getType()] ~= nil
end

local function lamppostStack()
    local cell = getCell and getCell()
    if not (cell and cell.getLamppostPositions) then return nil end
    return cell:getLamppostPositions()
end

-- Fires just before the engine pushes the flash, so the stack size is the index it lands on.
local function onWeaponSwingHitPoint(_, weapon)
    if not isBow(weapon) then return end

    local lights = lamppostStack()
    if not lights then return end

    -- Only ever WIDEN the window, or a split-screen partner's flash is left burning.
    if not sweepDue then
        windowStart = lights:size()
        sweepDue = true
    end
end

-- Runs after the light exists and before checkLights consumes it. See the header.
local function onRenderTick()
    if not sweepDue then return end
    sweepDue = false

    local lights = lamppostStack()
    if not lights then return end

    -- 0-based, matching Vector.get(int). A drained stack simply does not enter the loop.
    for i = windowStart, lights:size() - 1 do
        local light = lights:get(i)
        if light and light:getRadius() == FLASH_RADIUS then
            light:setR(0)
            light:setG(0)
            light:setB(0)
            if DEBUG then
                print("RadArchery: suppressed muzzle flash light at stack index " .. tostring(i))
            end
        end
    end
end

Events.OnWeaponSwingHitPoint.Add(onWeaponSwingHitPoint)
Events.OnRenderTick.Add(onRenderTick)
