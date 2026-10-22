-- Offline unit test for RadArchery.bowNockMs / bowNockSpeed.
--
--   luajit tools/bow-reload-test.lua
--
-- Both are pure Lua with no engine dependency, and that purity is the point: a nock that
-- takes 2.2 seconds instead of 2.5 plays identically to the eye, so the numbers cannot be
-- checked by playing. This file is the only place they are checked at all.
--
-- BALANCE NUMBERS ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE -- same rule as
-- tools/recover-chance-test.lua. What IS asserted literally are
-- the two CORNERS the feature was specified against (1550 ms and ~622 ms), because those are
-- the design, not an implementation detail.
--
-- Those corners were 2500 and ~1496 as designed, then 2200 and ~1317, and are now 1800 and
-- ~622 after three rounds of playtesting on 2026-08-27. First: at Archery 0 the nock both felt
-- and LOOKED too slow, the latter because a 2500 ms target stretches the 2033 ms clip to
-- ReloadSpeed 0.75, which reads as slow motion. Second: ten Archery levels bought only 1.27x,
-- a 428 ms spread that measured real and felt like nothing, confirmed against console.txt
-- rather than by eye. NockArcheryPerLevel went 0.027 -> 0.12, so the skill is now the
-- dominant lever and draw weight the trim, which is the reverse of the original split.
--
-- THE ROUND TRIP IS THE MOST IMPORTANT ASSERTION IN THIS FILE. The engine fires the clip's end
-- event at clipMs/speed - blendMs (AnimationTrack.java:425-431, where the blend is scaled by
-- speedDelta in TRACK time and so is constant in REAL time), while the server emulates at the
-- millisecond figure directly. Those two agree only because speed is DERIVED from the target.
-- If someone "simplifies" bowNockSpeed, that assertion is what catches it -- and the symptom
-- it prevents is a multiplayer-only timing drift nobody can see in single player.
--
-- THE FINAL SECTION drives the impure RadArchery.setBowNockSpeed against a stubbed character,
-- the way the retired xp-award-test.lua drove its listener against a stubbed player. Its whole
-- point is Perks.Archery possibly being nil -- 42/media/perks.txt is parsed at startup and a
-- malformed block is DROPPED with only a debug-log warning (CustomPerks.java:98-123), and
-- getPerkLevel(nil) errors. The stub's getPerkLevel raises if it is ever called with a nil
-- perk, so an unguarded read fails this test exactly as it would crash a real client.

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

local SLOW = "RadHeavyCompoundBow"        -- heaviest draw
local FAST = "RadCrudeCarvedBow"          -- lightest draw

print("corners -- the two figures the feature was specified against")
checkNear("heavy compound, Archery 0, calm, no quiver",
          RadArchery.bowNockMs(SLOW, 0, 0, false), 1550, 1)
checkNear("crude carved, Archery 10, calm, no quiver",
          RadArchery.bowNockMs(FAST, 10, 0, false), 621.82, 1)

print("\nmodifiers")
checkNear("crude carved, Archery 10, with quiver",
          RadArchery.bowNockMs(FAST, 10, 0, true), 540.71, 1)
checkNear("slingshot, Archery 10, a worn quiver gives no bonus",
          RadArchery.bowNockMs("RadSlingshot", 10, 0, true),
          RadArchery.bowNockMs("RadSlingshot", 10, 0, false), 0.01)
checkNear("heavy compound, Archery 0, panic 4",
          RadArchery.bowNockMs(SLOW, 0, 4, false), 1937.5, 1)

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
local ladder = { "RadCrudeCarvedBow", "RadCarvedBow", "RadFineCarvedBow",
                 "RadCompoundBow", "RadHeavyCompoundBow" }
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

print("\nsetBowNockSpeed -- Perks.Archery may be nil, and getPerkLevel(nil) must never be called")
-- ItemBodyLocation / MoodleType are vanilla globals this file has no other reason to stub;
-- setBowNockSpeed reads MoodleType.PANIC directly and RadArchery.wornQuiver (required below)
-- reads ItemBodyLocation.SATCHEL. Neither is guarded -- both are vanilla and always present,
-- unlike the mod-declared Archery perk.
ItemBodyLocation = { SATCHEL = "Satchel" }
MoodleType = { PANIC = "Panic" }

-- RadArchery.wornQuiver lives in RadArcheryQuiverStow.lua, resolved by setBowNockSpeed AT CALL
-- TIME (never required by the registry itself -- that file requires this one, so a reverse
-- require would be a cycle). The test requires it directly so the call has something to find.
require "RadArcheryQuiverStow"

-- IsoPlayer stand-in with only what setBowNockSpeed actually touches. getPerkLevel raises on a
-- nil perk so an unguarded Archery read fails loudly instead of returning a wrong number.
local function makeCharacter(opts)
    opts = opts or {}
    local written = {}
    return {
        getPerkLevel = function(_, perk)
            if perk == nil then
                error("getPerkLevel(nil) called -- the Archery read was left unguarded")
            end
            return opts.archery or 0
        end,
        getMoodles = function()
            return { getMoodleLevel = function(_, _) return opts.panic or 0 end }
        end,
        getWornItem = function(_, _) return nil end,   -- no quiver worn
        setVariable = function(_, key, value) written[key] = value end,
    }, written
end

local GUN = { getType = function() return FAST end }

Perks = nil
local ok, result = pcall(RadArchery.setBowNockSpeed, makeCharacter({ archery = 7 }), GUN)
if not ok then
    print(string.format("  *** %-52s threw: %s", "Perks itself nil -- must not throw", tostring(result)))
    failures = failures + 1
else
    checkNear("Perks itself nil -- falls back to Archery 0",
              result, RadArchery.bowNockMs(FAST, 0, 0, false), 0.01)
end

Perks = {}
local char2 = makeCharacter({ archery = 7 })
checkNear("Perks.Archery nil -- falls back to Archery 0",
          RadArchery.setBowNockSpeed(char2, GUN), RadArchery.bowNockMs(FAST, 0, 0, false), 0.01)

Perks = { Archery = "Archery" }
local char3, written3 = makeCharacter({ archery = 7 })
local ms3 = RadArchery.setBowNockSpeed(char3, GUN)
checkNear("Perks.Archery present -- reads the real level",
          ms3, RadArchery.bowNockMs(FAST, 7, 0, false), 0.01)
checkNear("ReloadSpeed anim variable matches bowNockSpeed(ms)",
          written3.ReloadSpeed, RadArchery.bowNockSpeed(ms3), 0.0001)

print("\nsetBowNockSpeed -- a nil or malformed character is inert, not a crash")
check("nil character", RadArchery.setBowNockSpeed(nil, GUN), nil)
check("character missing getPerkLevel", RadArchery.setBowNockSpeed({}, GUN), nil)

print("\nnockWatchdogExpired -- the bound on a nock that never hears loadFinished")
-- The watchdog itself lives in the two action classes' update() overrides, which need a real
-- IsoGameCharacter and cannot run here. This function is the whole of its arithmetic, and the
-- nowMs third argument exists so these corners can be driven without the real clock.
local MARGIN = RadArchery.NockWatchdogMarginMs
check("exactly at budget is NOT expired -- the check is a strict >",
      RadArchery.nockWatchdogExpired(0, 1000, 1000 + MARGIN), false)
check("one millisecond past budget is expired",
      RadArchery.nockWatchdogExpired(0, 1000, 1000 + MARGIN + 1), true)
-- A bow absent from BowNockMs leaves self.nockMs nil; the 1000 ms floor is what keeps such a
-- weapon bounded rather than un-watched.
check("a nil expectedMs falls back to the 1000 ms floor",
      RadArchery.nockWatchdogExpired(0, nil, 1000 + MARGIN + 1), true)
-- Read at the instant the slowest real bow's own nock would normally finish: the margin must
-- still have the whole of itself left, or ordinary play would trip the watchdog.
check("the slowest bow, read as its nock completes, has not expired",
      RadArchery.nockWatchdogExpired(0, RadArchery.BowNockMs[SLOW], RadArchery.BowNockMs[SLOW]),
      false)

print("\nvehicleActionExpired -- the bound on isLoading/isUnloading stuck while seated")
-- Same shape and the same strict '>' as nockWatchdogExpired, but cause-agnostic and with no
-- per-bow expectation to add: the whole budget is the one constant. The watchdog it drives needs
-- a real IsoPlayer and StopAllActionQueue(), so this arithmetic is all of it that runs offline.
local VEHICLE_BUDGET = RadArchery.VehicleActionWatchdogMs
check("exactly at budget is NOT expired -- the check is a strict >",
      RadArchery.vehicleActionExpired(0, VEHICLE_BUDGET), false)
check("one millisecond past budget is expired",
      RadArchery.vehicleActionExpired(0, VEHICLE_BUDGET + 1), true)

print("\ncrossbow step -- the server timer IS the client's end instant, by construction")
-- The crossbow does not derive its speed from a target as the bow does: it plays at vanilla's
-- ReloadSpeed and computes the end instant ONCE. If crossbowStepMs ever stops being exactly
-- clip/speed - blend, the server and the client end the cock or the load at different times.
local BLEND = RadArchery.CrossbowBlendOutMs
local FLOOR = RadArchery.CrossbowStepFloorMs
local CLIPS = { cock = RadArchery.CrossbowCockClipMs, load = RadArchery.CrossbowLoadClipMs }
for name, clip in pairs(CLIPS) do
    for _, speed in ipairs({ 0.8, 1.0, 1.4, 1.8 }) do
        checkNear(string.format("%s clip %d ms at speed %.1f", name, clip, speed),
                  RadArchery.crossbowStepMs(clip, speed), clip / speed - BLEND, 1e-9)
    end
    local zero = RadArchery.crossbowStepMs(clip, 0)
    check(name .. " speed 0 is clamped to a finite step",
          type(zero) == "number" and zero == zero and zero < math.huge and zero >= FLOOR, true)
    local negative = RadArchery.crossbowStepMs(clip, -1)
    check(name .. " a negative speed is clamped to a finite step",
          type(negative) == "number" and negative < math.huge and negative >= FLOOR, true)
    check(name .. " a nil speed reads as 1.0",
          RadArchery.crossbowStepMs(clip, nil), clip - BLEND)
end
check("an absurd speed never goes below the floor",
      RadArchery.crossbowStepMs(RadArchery.CrossbowLoadClipMs, 1000), FLOOR)

print("\ncrossbow field guide -- cock clip plays in 0.65x the time once read")
-- The magazine divides the cock's ReloadSpeed by the factor, upstream of the one division in
-- crossbowStepMs, so the clip's play time is exactly 0.65x and the step falls a little more
-- (the 200 ms blend is real time, not scaled). The three literal corners are the design.
local MARKER = RadArchery.CrossbowCockMagMarker
local FACTOR = RadArchery.CrossbowCockMagTimeFactor
local COCK = RadArchery.CrossbowCockClipMs
local function knownList(names)
    local set = {}
    for _, n in ipairs(names) do set[n] = true end
    return { contains = function(_, name) return set[name] == true end }
end
local READ = knownList({ MARKER })
local UNREAD = knownList({})

check("isCrossbowCockMagKnown(nil) is false", RadArchery.isCrossbowCockMagKnown(nil), false)
check("a list holding the marker reads as read", RadArchery.isCrossbowCockMagKnown(READ), true)
check("a list holding only Bowyer 1 does not",
      RadArchery.isCrossbowCockMagKnown(knownList({ RadArchery.BowyerMag1Marker })), false)

check("0 < factor <= 1", FACTOR > 0 and FACTOR <= 1, true)
check("factor is the design literal 0.65", FACTOR, 0.65)

check("unread speed passes through", RadArchery.crossbowCockSpeed(0.8, UNREAD), 0.8)
checkNear("read speed is speed / factor", RadArchery.crossbowCockSpeed(0.8, READ), 0.8 / 0.65, 1e-9)
check("nil speed returned unchanged", RadArchery.crossbowCockSpeed(nil, READ), nil)
check("string speed returned unchanged", RadArchery.crossbowCockSpeed("x", READ), "x")
local nanOut = RadArchery.crossbowCockSpeed(0 / 0, READ)
check("NaN speed returned unchanged", nanOut ~= nanOut, true)
check("nil list reads as unread", RadArchery.crossbowCockSpeed(0.8, nil), 0.8)

local SPEEDS = { 0.8, 0.92, 1.0, 1.2, 1.38 }
for _, s in ipairs(SPEEDS) do
    checkNear(string.format("clip play at speed %.2f is 0.65x", s),
              COCK / RadArchery.crossbowCockSpeed(s, READ), 0.65 * COCK / s, 1e-6)
    local step = RadArchery.crossbowStepMs(COCK, RadArchery.crossbowCockSpeed(s, READ))
    checkNear(string.format("read step at speed %.2f round-trips", s),
              step, 0.65 * COCK / s - BLEND, 1e-6)
    check(string.format("read step at speed %.2f stays above the floor", s), step > FLOOR, true)
end

checkNear("corner Reloading 0: unread step 2300", RadArchery.crossbowStepMs(COCK, 0.8), 2300, 1e-6)
checkNear("corner Reloading 0: read step 1425",
          RadArchery.crossbowStepMs(COCK, RadArchery.crossbowCockSpeed(0.8, READ)), 1425, 1e-6)
checkNear("corner Reloading 5: unread step 1800", RadArchery.crossbowStepMs(COCK, 1.0), 1800, 1e-6)
checkNear("corner Reloading 5: read step 1100",
          RadArchery.crossbowStepMs(COCK, RadArchery.crossbowCockSpeed(1.0, READ)), 1100, 1e-6)
checkNear("corner Reloading 10: unread step 1466.67",
          RadArchery.crossbowStepMs(COCK, 1.2), 1466.6666667, 1e-6)
checkNear("corner Reloading 10: read step 883.33",
          RadArchery.crossbowStepMs(COCK, RadArchery.crossbowCockSpeed(1.2, READ)), 883.3333333, 1e-6)

print("\napplyCrossbowCockMagazine -- the glue, against a stubbed character")
local function makeCocker(list, base)
    local c = { vars = { ReloadSpeed = base }, sets = 0 }
    function c:getVariableFloat(name, default)
        local v = self.vars[name]
        if v == nil then return default end
        return v
    end
    function c:setVariable(name, value)
        self.sets = self.sets + 1
        self.vars[name] = value
    end
    function c:getKnownRecipes() return list end
    return c
end
local unreadChar = makeCocker(UNREAD, 0.8)
RadArchery.applyCrossbowCockMagazine(unreadChar)
check("unread: setVariable is not called", unreadChar.sets, 0)
check("unread: ReloadSpeed unchanged", unreadChar.vars.ReloadSpeed, 0.8)
local readChar = makeCocker(READ, 0.8)
RadArchery.applyCrossbowCockMagazine(readChar)
checkNear("read: ReloadSpeed is base / 0.65", readChar.vars.ReloadSpeed, 0.8 / 0.65, 1e-9)
check("nil character is inert", RadArchery.applyCrossbowCockMagazine(nil), nil)
-- initVars re-entry: setReloadSpeed writes the fresh base, then the glue. Twice must equal once.
local reentry = makeCocker(READ, 0.8)
for _ = 1, 2 do
    reentry:setVariable("ReloadSpeed", 0.8)
    RadArchery.applyCrossbowCockMagazine(reentry)
end
checkNear("re-entry after setReloadSpeed cannot compound",
          reentry.vars.ReloadSpeed, readChar.vars.ReloadSpeed, 1e-12)

print("")
if failures > 0 then
    print(string.format("FAIL %d check(s)", failures))
    os.exit(1)
end
print("OK")
