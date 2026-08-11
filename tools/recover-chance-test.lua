-- Offline unit test for RadArchery.getRecoverChance.
--
--   luajit tools/recover-chance-test.lua
--
-- getRecoverChance is pure Lua with no engine dependency, so it is the one piece of this
-- mod that can be genuinely unit tested without launching the game. The real registry file
-- is loaded rather than a copy, so these assertions exercise the sandboxKey values and the
-- recoverChance defaults that actually ship.
--
-- The fallback cases matter more than the happy path. A silent degrade to 0% recovery would
-- look exactly like the arrow-lodging bug that already cost a full debugging session, and
-- at a carved arrow's 15% nobody could tell the difference by playing.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-46s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-46s %s", label, tostring(got)))
    end
end

local carved  = RadArchery.BowArrows.carved
local tipped  = RadArchery.BowArrows.tipped
local hunting = RadArchery.BowArrows.hunting

print("No SandboxVars global at all -- fall back to the registry defaults:")
SandboxVars = nil
check("carved",  RadArchery.getRecoverChance(carved),  15)
check("tipped",  RadArchery.getRecoverChance(tipped),  35)
check("hunting", RadArchery.getRecoverChance(hunting), 90)

print("SandboxVars present but no RadArchery table (all options dropped by the parser):")
SandboxVars = {}
check("carved falls back", RadArchery.getRecoverChance(carved), 15)

print("SandboxVars.RadArchery present but this arrow's key is missing:")
SandboxVars = { RadArchery = { HuntingArrowRecovery = 50 } }
check("carved falls back",    RadArchery.getRecoverChance(carved),  15)
check("hunting reads option", RadArchery.getRecoverChance(hunting), 50)

print("Player-set values are honoured, including both extremes:")
SandboxVars = { RadArchery = {
    CarvedArrowRecovery = 0, TippedCarvedArrowRecovery = 100, HuntingArrowRecovery = 73 } }
check("carved 0",   RadArchery.getRecoverChance(carved),  0)
check("tipped 100", RadArchery.getRecoverChance(tipped),  100)
check("hunting 73", RadArchery.getRecoverChance(hunting), 73)

print("Out-of-range values are clamped, never passed through:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = -20, TippedCarvedArrowRecovery = 1000 } }
check("carved -20 -> 0",    RadArchery.getRecoverChance(carved), 0)
check("tipped 1000 -> 100", RadArchery.getRecoverChance(tipped), 100)

print("A non-numeric value falls back rather than erroring or comparing wrongly:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = "45" } }
check("carved string -> registry", RadArchery.getRecoverChance(carved), 15)

print("A nil entry returns 0 rather than erroring:")
check("nil entry", RadArchery.getRecoverChance(nil), 0)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
