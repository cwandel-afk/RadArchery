-- Bow muzzle-flash suppression.
--
-- Firing a bow at night lit the street up exactly like a gunshot. This puts that light out.
--
-- WHAT THE FLASH ACTUALLY IS. Not the flash MODEL: our bows declare no MuzzleFlashModelKey, so
-- EffectsManager.initMuzzleFlashModel takes the null-key branch and renders nothing
-- (EffectsManager.java:90-93). It is the LIGHT. CombatManager.attackCollisionCheck calls
-- EffectsManager.startMuzzleFlash for any weapon.isAimedFirearm() (CombatManager.java:662-663),
-- with an inverse probability of 1 -- Rand.NextBool(1) is always true, so it fires on every
-- single shot -- and startMuzzleFlash pushes an
--   IsoLightSource(floor(x), floor(y), floor(z), 0.8*invAmb, 0.8*invAmb, 0.6*invAmb, 18, 6)
-- onto the cell's lamppost stack (EffectsManager.java:49-59). radius 18, life 6.
--
-- There is no way to decline it. No item-script field gates it (Item.java's parser knows
-- MuzzleFlashModelKey, which only picks the model, and nothing else flash-related), and
-- IsAimedFirearm = FALSE is not a lever -- the same `if` block wraps the ballistics update and
-- fireWeapon, so clearing it stops the bow shooting at all. The light has to be created and then
-- put out.
--
-- THE ONE FRAME IT CAN BE PUT OUT IN. GameWindow's frame runs, in order:
--
--   1. logic()                          -- the attack; the light is pushed onto the stack
--   2. renderInternal()
--   3. onRender() -> "OnRenderTick"     -- GameWindow.java:774-775  <- the sweep below
--   4. LightingThread.instance.update() -- GameWindow.java:725
--        -> LightingJNI.checkLights()   -- LightingJNI.java:250
--
-- checkLights is the point of no return. For a temp light (life != -1) it reads r/g/b, passes
-- them to the native addTempLight(), and REMOVES the entry from the stack
-- (LightingJNI.java:298-314). From then on the light lives only in native code with no Lua-side
-- handle, so a sweep on any later tick finds nothing and reports success anyway. OnRenderTick is
-- after the light exists and before checkLights consumes it, and it is synchronous with
-- checkLights because the DebugOptions "Threading.Lighting" flag defaults to FALSE
-- (DebugOptions.java:183). With that flag ON, checkLights is dispatched async from
-- LightingJNI.preUpdate() during step 2 and this becomes a race we usually but not always win --
-- a stray flash frame with lighting threading enabled is that, not a regression here.
--
-- DO NOT move this to OnTick, OnPlayerUpdate or a timed action. Every one of them either runs
-- inside step 1 (before the light exists) or after step 4 (after it is gone), and both failure
-- modes look identical from Lua: the loop runs, matches nothing, and the night still flashes.
--
-- WHY ZERO THE COLOUR INSTEAD OF REMOVING THE ENTRY. checkLights still registers the temp light,
-- just at colour 0,0,0, which contributes nothing to the lightmap. That leaves the stack's own
-- bookkeeping -- and the id/JNILights bookkeeping keyed off it -- completely untouched.
-- IsoLightSource exposes setR/setG/setB to Lua but no setLife, so this is also the only writable
-- property that can do the job.
--
-- WHY THIS IS MULTIPLAYER-CORRECT. OnWeaponSwingHitPoint is triggered at CombatManager.java:634,
-- in the SAME method as the startMuzzleFlash call at :663, before it, and unconditionally -- not
-- behind the isAimedFirearm check and not behind a local-player check. So any host that creates
-- a muzzle-flash light fired this event first, in the same call, with the same owner. A remote
-- archer's flash appears on our client because attackCollisionCheck ran on our client for their
-- animation, which means we were handed the event for them too.
--
-- Which is why nothing below looks at isLocalPlayer(): the WEAPON is the discriminator, not the
-- wielder. Gating on the wielder would leave every other player's bow flashing and would look
-- completely fixed in single-player.
--
-- lua/client is not executed on a dedicated server (GameServer.java:1453 loads it with
-- onlyChecksum = true), which is correct here -- a server renders no lights.
--
-- Data-driven by RadArchery.Bows; a new bow needs no change in this file.
-- Verify with `luajit tools/muzzle-flash-test.lua`.

require "RadArcheryRegistry"

-- Debug: set true to trace each suppressed light in console.txt; false for release.
local DEBUG = false

-- The radius EffectsManager hardcodes for the muzzle flash (EffectsManager.java:56). Paired with
-- the index window below, this is what keeps the sweep off real lampposts. It is the only
-- property of the light Lua can read back -- getRadius() is exposed, getLife() does not exist.
local FLASH_RADIUS = 18

-- Index into the lamppost stack recorded when a bow fired, and whether a sweep is due. Held flat
-- rather than per player on purpose: the window is a single index into one shared stack, and the
-- correct answer for two players firing in the same frame is the LOWER of their two marks, not a
-- pair of independent ones. See armWindow.
local sweepDue = false
local windowStart = 0

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

local function lamppostStack()
    local cell = getCell and getCell()
    if not (cell and cell.getLamppostPositions) then return nil end
    return cell:getLamppostPositions()
end

-- Fires just before the engine pushes the flash, so the current stack size is the index the
-- flash is about to land on.
local function onWeaponSwingHitPoint(_, weapon)
    if not isBow(weapon) then return end

    local lights = lamppostStack()
    if not lights then return end

    -- Only ever widen the window. Split-screen: player 1 fires at size N (mark N, light lands at
    -- N), player 2 fires at size N+1 in the same frame. Overwriting the mark with N+1 would sweep
    -- from above player 1's light and leave it burning -- a flash that only shows up with two
    -- local players, which is exactly the kind of thing that ships.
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

    -- 0-based, matching Vector.get(int). If the stack shrank below the mark -- the async
    -- checkLights path draining it early -- size - 1 falls below windowStart and this simply
    -- does not run.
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
