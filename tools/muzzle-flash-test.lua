-- Offline unit test for the bow muzzle-flash suppression, driven through the real listeners
-- that RadArcheryMuzzleFlash.lua registers.
--
--   luajit tools/muzzle-flash-test.lua
--
-- WHY THIS EXISTS. Firing a bow at night lit the whole street up exactly like a gunshot. The
-- flash is NOT the flash MODEL -- our bows declare no MuzzleFlashModelKey, so
-- EffectsManager.initMuzzleFlashModel (EffectsManager.java:90-93) bails on the null key and
-- renders nothing. What you see is the LIGHT: CombatManager.attackCollisionCheck calls
-- EffectsManager.startMuzzleFlash unconditionally for any `weapon.isAimedFirearm()`
-- (CombatManager.java:662-663), and startMuzzleFlash pushes an
-- IsoLightSource(x, y, z, r, g, b, radius = 18, life = 6) onto the cell's lamppost stack
-- (EffectsManager.java:49-59). No item-script field gates it, and IsAimedFirearm = FALSE is not
-- an option -- the same `if` wraps the ballistics update and fireWeapon, so turning it off stops
-- the bow shooting at all.
--
-- THE WINDOW WE FIRE IN IS THE WHOLE DESIGN. GameWindow's frame runs, in order:
--
--   1. logic()                          -- the attack; the light is pushed onto the stack
--   2. renderInternal()
--   3. onRender() -> "OnRenderTick"     -- GameWindow.java:774-775  <- our sweep
--   4. LightingThread.instance.update() -- GameWindow.java:725
--        -> LightingJNI.checkLights()   -- LightingJNI.java:250
--
-- checkLights is where the light becomes unreachable: for a temp light (life != -1) it reads
-- r/g/b, hands them to the native addTempLight(), and REMOVES the entry from the stack
-- (LightingJNI.java:298-314). After that frame there is no Lua-side handle left, so a sweep on
-- any later tick is a guaranteed no-op that still reports success. Step 3 is the only place
-- this can work, and it is synchronous with step 4 because DebugOptions "Threading.Lighting"
-- defaults to FALSE (DebugOptions.java:183) -- with it on, checkLights is dispatched async from
-- LightingJNI.preUpdate() and the sweep becomes a race we usually win.
--
-- Zeroing r/g/b (rather than deleting the entry) is deliberate: checkLights still registers the
-- temp light, but at colour 0,0,0, which contributes nothing. That keeps us out of the stack's
-- own bookkeeping entirely.
--
-- WHY ARMING ON OnWeaponSwingHitPoint IS SAFE IN MULTIPLAYER. The event is triggered at
-- CombatManager.java:634, inside the SAME method as the startMuzzleFlash call at :663, before
-- it, and unconditionally -- it is not behind the isAimedFirearm check or a local-player check.
-- So any host that creates a muzzle-flash light necessarily fired this event first, in the same
-- call, with the same `owner`. A remote archer's flash is drawn on our client because
-- attackCollisionCheck ran on our client for their animation, which means we got the event for
-- them too. That is why nothing here inspects isLocalPlayer(): the weapon, not the wielder, is
-- the correct discriminator, and testing the wielder would silently reintroduce the flash for
-- every player but you.
--
-- The tests below assert on the LIGHT'S COLOUR, not on whether the handler ran, because every
-- failure mode in this file is silent: a missed light is just a bright night, and a
-- wrongly-zeroed light is somebody's lamppost going dark with nothing in console.txt.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;"
            .. here .. "/../42/media/lua/client/?.lua;"
            .. package.path

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-58s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-58s ok", label))
    end
end

-- ---------------------------------------------------------------------------------------
-- Engine stubs. Only what the handler actually touches.
-- ---------------------------------------------------------------------------------------

-- IsoLightSource stand-in. Only getRadius/setR/setG/setB are Lua-exposed on the real class
-- (there is no getLife/setLife), so the radius is the ONLY property of the light itself the
-- handler can read -- which is why the index window below carries the real precision.
local function lightSource(radius)
    local l = { r = 0.8, g = 0.8, b = 0.6, radius = radius }
    l.getRadius = function() return l.radius end
    l.setR = function(_, v) l.r = v end
    l.setG = function(_, v) l.g = v end
    l.setB = function(_, v) l.b = v end
    return l
end

local function isDark(l) return l.r == 0 and l.g == 0 and l.b == 0 end

-- java.util.Stack stand-in: 0-BASED get(), matching Vector.get(int). Off-by-one here would
-- read one light early and let the real flash through.
local function lampposts()
    local s = { items = {} }
    s.size = function() return #s.items end
    s.get  = function(_, i) return s.items[i + 1] end
    s.push = function(l) table.insert(s.items, l); return l end
    return s
end

local cell = nil
function getCell() return cell end

local registered = {}
local function fakeEvent(name)
    return {
        Add    = function(fn) registered[name] = fn end,
        Remove = function(fn) if registered[name] == fn then registered[name] = nil end end,
    }
end
Events = {
    OnWeaponSwingHitPoint = fakeEvent("OnWeaponSwingHitPoint"),
    OnRenderTick          = fakeEvent("OnRenderTick"),
}

require "RadArcheryRegistry"
require "RadArcheryMuzzleFlash"

local onSwing = registered.OnWeaponSwingHitPoint
local onRender = registered.OnRenderTick
if onSwing == nil or onRender == nil then
    print("*** RadArcheryMuzzleFlash.lua registered no OnWeaponSwingHitPoint/OnRenderTick "
          .. "listener -- nothing to test.")
    os.exit(1)
end

-- ---------------------------------------------------------------------------------------
-- Actors
-- ---------------------------------------------------------------------------------------

local FLASH_RADIUS = 18

local bowType = next(RadArchery.Bows)
local BOW     = { getType = function() return bowType end }
local RIFLE   = { getType = function() return "VarmintRifle" end }
local AXE     = { getType = function() return "Axe" end }

local PLAYER = {}
local REMOTE = {}

-- One frame: arm on each shot, then sweep. `shots` is a list of {wielder, weapon} pairs fired
-- during logic(); `flashes` is how many muzzle-flash lights the engine pushed in response.
local function frame(world)
    world()
    onRender()
end

local function newWorld()
    cell = { getLamppostPositions = function() return cell.lights end, lights = lampposts() }
    return cell.lights
end

print("A bow's muzzle flash is suppressed:")
do
    local lights = newWorld()
    local flash
    frame(function()
        onSwing(PLAYER, BOW)
        flash = lights.push(lightSource(FLASH_RADIUS))
    end)
    check("the flash light is zeroed", isDark(flash), true)
end

print("Other weapons are left alone:")
do
    local lights = newWorld()
    local flash
    frame(function()
        onSwing(PLAYER, RIFLE)
        flash = lights.push(lightSource(FLASH_RADIUS))
    end)
    check("a rifle still flashes", isDark(flash), false)
end
do
    local lights = newWorld()
    local flash
    frame(function()
        onSwing(PLAYER, AXE)
        flash = lights.push(lightSource(FLASH_RADIUS))
    end)
    check("a melee weapon is a no-op", isDark(flash), false)
end

print("Lights outside the window are left alone:")
do
    local lights = newWorld()
    -- A real street lamp that happens to share the flash radius, already on the stack.
    local lamp = lights.push(lightSource(FLASH_RADIUS))
    local flash
    frame(function()
        onSwing(PLAYER, BOW)
        flash = lights.push(lightSource(FLASH_RADIUS))
    end)
    check("a pre-existing lamppost survives", isDark(lamp), false)
    check("the flash above it is still zeroed", isDark(flash), true)
end
do
    local lights = newWorld()
    local other
    frame(function()
        onSwing(PLAYER, BOW)
        other = lights.push(lightSource(6))
    end)
    check("a same-frame light of another radius survives", isDark(other), false)
end

print("Multiplayer -- the weapon, not the wielder, is the discriminator:")
do
    local lights = newWorld()
    local flash
    frame(function()
        onSwing(REMOTE, BOW)
        flash = lights.push(lightSource(FLASH_RADIUS))
    end)
    check("a remote archer's flash is zeroed too", isDark(flash), true)
end

print("Split-screen -- two bows firing in one frame:")
do
    local lights = newWorld()
    local first, second
    frame(function()
        onSwing(PLAYER, BOW)
        first = lights.push(lightSource(FLASH_RADIUS))
        onSwing(REMOTE, BOW)
        second = lights.push(lightSource(FLASH_RADIUS))
    end)
    -- Re-arming on the second shot must not raise the window past the first shot's light.
    check("the first shot's flash is zeroed", isDark(first), true)
    check("the second shot's flash is zeroed", isDark(second), true)
end

print("The sweep disarms after it runs:")
do
    local lights = newWorld()
    frame(function()
        onSwing(PLAYER, BOW)
        lights.push(lightSource(FLASH_RADIUS))
    end)
    -- Next frame: no shot, but a lamp is built on the tile the bow was fired from.
    local lamp = lights.push(lightSource(FLASH_RADIUS))
    onRender()
    check("an idle frame zeroes nothing", isDark(lamp), false)
end

print("Degenerate worlds do not error:")
do
    cell = nil
    local ok = pcall(function() onSwing(PLAYER, BOW); onRender() end)
    check("no cell", ok, true)
end
do
    local lights = newWorld()
    local ok = pcall(function()
        onSwing(PLAYER, BOW)
        lights.push(lightSource(FLASH_RADIUS))
        -- checkLights ran early (the async "Threading.Lighting" path) and drained the stack
        -- before our sweep: the window now starts past the end of it.
        lights.items = {}
        onRender()
    end)
    check("the stack drained before the sweep", ok, true)
end
do
    local ok = pcall(function() onSwing(PLAYER, nil); onRender() end)
    check("a nil weapon", ok, true)
end
do
    local ok = pcall(function() onSwing(PLAYER, {}); onRender() end)
    check("a weapon with no getType", ok, true)
end

-- Every bow must arm the sweep, or a bow added later flashes with nothing in console.txt --
-- the same gap tools/loaded-arrow-test.lua closes for the arrow table.
print("Every registry bow arms the sweep:")
for name in pairs(RadArchery.Bows) do
    local lights = newWorld()
    local flash
    frame(function()
        onSwing(PLAYER, { getType = function() return name end })
        flash = lights.push(lightSource(FLASH_RADIUS))
    end)
    check("  " .. name, isDark(flash), true)
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("PASS")
