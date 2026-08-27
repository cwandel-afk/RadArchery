-- Offline unit test for RadArchery.bowNockMs / bowNockSpeed.
--
--   luajit tools/bow-reload-test.lua
--
-- Both are pure Lua with no engine dependency, and that purity is the point: a nock that
-- takes 2.2 seconds instead of 2.5 plays identically to the eye, so the numbers cannot be
-- checked by playing. This file is the only place they are checked at all.
--
-- BALANCE NUMBERS ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE -- same rule as
-- tools/bow-strain-test.lua and tools/recover-chance-test.lua. What IS asserted literally are
-- the two CORNERS the feature was specified against (2500 ms and ~1496 ms), because those are
-- the design, not an implementation detail.
--
-- THE ROUND TRIP IS THE MOST IMPORTANT ASSERTION IN THIS FILE. The engine fires the clip's end
-- event at clipMs/speed - blendMs (AnimationTrack.java:425-431, where the blend is scaled by
-- speedDelta in TRACK time and so is constant in REAL time), while the server emulates at the
-- millisecond figure directly. Those two agree only because speed is DERIVED from the target.
-- If someone "simplifies" bowNockSpeed, that assertion is what catches it -- and the symptom
-- it prevents is a multiplayer-only timing drift nobody can see in single player.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-52s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-52s %s", label, tostring(got)))
    end
end

local function checkNear(label, got, want, tol)
    if type(got) ~= "number" or math.abs(got - want) > tol then
        print(string.format("  *** %-52s got %s, want %s +/- %s",
                            label, tostring(got), tostring(want), tostring(tol)))
        failures = failures + 1
    else
        print(string.format("      %-52s %.2f", label, got))
    end
end

local SLOW = "CompoundBowHeavyBlack"   -- heaviest draw
local FAST = "CrudeCarvedBow"          -- lightest draw

print("corners -- the two figures the feature was specified against")
checkNear("heavy compound, Archery 0, calm, no quiver",
          RadArchery.bowNockMs(SLOW, 0, 0, false), 2500, 1)
checkNear("crude carved, Archery 10, calm, no quiver",
          RadArchery.bowNockMs(FAST, 10, 0, false), 1496.06, 1)

print("\nmodifiers")
checkNear("crude carved, Archery 10, with quiver",
          RadArchery.bowNockMs(FAST, 10, 0, true), 1300.92, 1)
checkNear("heavy compound, Archery 0, panic 4",
          RadArchery.bowNockMs(SLOW, 0, 4, false), 3125, 1)

print("\nmonotonic in skill (slower is never faster at a higher level)")
local previous = nil
for level = 0, 10 do
    local ms = RadArchery.bowNockMs(SLOW, level, 0, false)
    if previous and ms >= previous then
        print(string.format("  *** Archery %d did not speed up: %.1f >= %.1f",
                            level, ms, previous))
        failures = failures + 1
    end
    previous = ms
end
print(string.format("      Archery 0 -> 10 falls %.0f ms to %.0f ms",
                    RadArchery.bowNockMs(SLOW, 0, 0, false), previous))

print("\nmonotonic in tier (heavier draw is never quicker)")
local ladder = { "CrudeCarvedBow", "CarvedBow", "FineCarvedBow",
                 "CompoundBowBlack", "CompoundBowHeavyBlack" }
previous = nil
for _, bow in ipairs(ladder) do
    local ms = RadArchery.bowNockMs(bow, 0, 0, false)
    if previous and ms <= previous then
        print(string.format("  *** %s did not slow down: %.1f <= %.1f", bow, ms, previous))
        failures = failures + 1
    end
    previous = ms
end
print(string.format("      crude -> heavy rises to %.0f ms", previous))

print("\nclamping -- a level outside 0..10 or a panic outside 0..4 must not escape")
check("Archery 99 equals Archery 10",
      RadArchery.bowNockMs(SLOW, 99, 0, false), RadArchery.bowNockMs(SLOW, 10, 0, false))
check("Archery -5 equals Archery 0",
      RadArchery.bowNockMs(SLOW, -5, 0, false), RadArchery.bowNockMs(SLOW, 0, 0, false))
check("panic 99 equals panic 4",
      RadArchery.bowNockMs(SLOW, 0, 99, false), RadArchery.bowNockMs(SLOW, 0, 4, false))
check("panic -1 equals panic 0",
      RadArchery.bowNockMs(SLOW, 0, -1, false), RadArchery.bowNockMs(SLOW, 0, 0, false))
check("a non-numeric level does not throw",
      type(RadArchery.bowNockMs(SLOW, nil, nil, false)), "number")

print("\nthe factor floor -- a zero factor would make the duration infinite")
-- Unreachable through clamped inputs by design, so it is provoked by editing the coefficient,
-- which is exactly how another mod or a bad retune would reach it. A non-positive duration is
-- not merely wrong: emulateAnimEvent repeats every duration (AnimEventEmulator.update,
-- LuaManager.java:10173-10178 passes isOnce = false), so it would fire every server tick.
local savedPanic = RadArchery.NockPanicPerLevel
RadArchery.NockPanicPerLevel = 0.25          -- panic 4 now drives the factor to exactly 0
checkNear("floor holds the duration finite",
          RadArchery.bowNockMs(SLOW, 0, 4, false),
          RadArchery.BowNockMs[SLOW] / RadArchery.NockFactorFloor, 1)
RadArchery.NockPanicPerLevel = savedPanic

print("\nunknown bow is inert, not a guess")
check("nil bow type", RadArchery.bowNockMs(nil, 0, 0, false), nil)
check("bow not in the table", RadArchery.bowNockMs("NotABow", 0, 0, false), nil)

print("\nROUND TRIP -- the client's clip end must equal the server's emulated duration")
-- The engine's own formula, verbatim: AnimationTrack.tickCurrentTimeInternal computes
-- earlyBlendOutAtTime = endDuration - earlyBlendOutTime * speedDelta in track time (:425-431),
-- which is clipMs/speed - blendMs in real time.
local function engineEndMs(speed)
    return RadArchery.NockClipMs / speed - RadArchery.NockBlendOutMs
end

for _, bow in ipairs(ladder) do
    for _, level in ipairs({ 0, 5, 10 }) do
        for _, quiver in ipairs({ false, true }) do
            local target = RadArchery.bowNockMs(bow, level, 0, quiver)
            local speed = RadArchery.bowNockSpeed(target)
            checkNear(string.format("%s A%d%s", bow, level, quiver and " +quiver" or ""),
                      engineEndMs(speed), target, 0.5)
        end
    end
end

print("")
if failures > 0 then
    print(string.format("FAIL %d check(s)", failures))
    os.exit(1)
end
print("OK")
