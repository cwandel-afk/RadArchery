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
-- look exactly like the arrow-lodging bug that already cost a full debugging session, and at
-- a carved arrow's 25% nobody could tell the difference by playing.
--
-- EXPECTED FALLBACK VALUES ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE. This file used
-- to hardcode carved 15 and tipped 35; the 2026-08-11 crafting rework (bb222c5) rebalanced
-- them to 25 and 55 and added the fine/stone/bone tiers, and the test was left behind and
-- failed for two days without anyone noticing. Hardcoding a balance number here buys nothing,
-- because drift between the registry and the shipped sandbox defaults is already caught by a
-- genuinely independent source -- the retired archery-skill audit cross-checked every recoverChance
-- against its `default` in 42/media/sandbox-options.txt. A third copy of the numbers is not a
-- third opinion, it is just one more thing to forget. What this file tests instead is the
-- CONTRACT: the right sandboxKey is read, one arrow's option never leaks into another's, an
-- absent or unusable option falls back to the registry rather than to 0, and out-of-range
-- values are clamped. The sanity block below is what keeps the derived assertions honest.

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

local function fail(label, why)
    print(string.format("  *** %-46s %s", label, why))
    failures = failures + 1
end

-- Fixed order so the output is stable; BowArrows itself is a hash.
local ORDER = { "carved", "fine", "stone", "bone", "tipped", "hunting", "bodkin", "broadhead" }

local arrows = {}
for _, name in ipairs(ORDER) do
    local entry = RadArchery.BowArrows[name]
    if entry == nil then
        fail("registry has arrow '" .. name .. "'", "MISSING from RadArchery.BowArrows")
    else
        arrows[name] = entry
    end
end

-- Every arrow in the registry must be in ORDER, or this file would silently stop covering a
-- newly added one -- exactly the gap that left fine/stone/bone untested since 2026-08-11.
for name in pairs(RadArchery.BowArrows) do
    local known = false
    for _, listed in ipairs(ORDER) do
        if listed == name then known = true end
    end
    if not known then
        fail("arrow '" .. name .. "' is covered", "in BowArrows but not in this test's ORDER")
    end
end

print("Registry entries are sane (guards the derived expectations below):")
for _, name in ipairs(ORDER) do
    local entry = arrows[name]
    if entry then
        local chance, key = entry.recoverChance, entry.sandboxKey
        if type(key) ~= "string" or key == "" then
            fail(name .. " sandboxKey", "missing or not a string")
        elseif type(chance) ~= "number" then
            fail(name .. " recoverChance", "missing or not a number")
        elseif chance <= 0 or chance > 100 then
            -- 0 is rejected deliberately: it is indistinguishable from the lodging bug.
            fail(name .. " recoverChance", string.format("%s is outside 1..100", tostring(chance)))
        else
            print(string.format("      %-46s %d%% via %s", name, chance, key))
        end
    end
end

print("No SandboxVars global at all -- fall back to the registry defaults:")
SandboxVars = nil
for _, name in ipairs(ORDER) do
    local entry = arrows[name]
    if entry then
        check(name, RadArchery.getRecoverChance(entry), entry.recoverChance)
    end
end

print("SandboxVars present but no RadArchery table (all options dropped by the parser):")
SandboxVars = {}
for _, name in ipairs(ORDER) do
    local entry = arrows[name]
    if entry then
        check(name .. " falls back", RadArchery.getRecoverChance(entry), entry.recoverChance)
    end
end

print("One arrow's option is set -- it reads it, and no other arrow is affected:")
for _, set in ipairs(ORDER) do
    local target = arrows[set]
    if target then
        SandboxVars = { RadArchery = { [target.sandboxKey] = 7 } }
        check(set .. " reads its own option", RadArchery.getRecoverChance(target), 7)
        for _, other in ipairs(ORDER) do
            local entry = arrows[other]
            if entry and other ~= set and RadArchery.getRecoverChance(entry) ~= entry.recoverChance then
                fail(other .. " unaffected by " .. set,
                     string.format("got %s, want %s (option keys are crossed)",
                                   tostring(RadArchery.getRecoverChance(entry)),
                                   tostring(entry.recoverChance)))
            end
        end
    end
end

print("Player-set values are honoured, including both extremes:")
SandboxVars = { RadArchery = {
    CarvedArrowRecovery = 0, TippedCarvedArrowRecovery = 100, HuntingArrowRecovery = 73 } }
check("carved 0",   RadArchery.getRecoverChance(arrows.carved),  0)
check("tipped 100", RadArchery.getRecoverChance(arrows.tipped),  100)
check("hunting 73", RadArchery.getRecoverChance(arrows.hunting), 73)

print("Out-of-range values are clamped, never passed through:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = -20, TippedCarvedArrowRecovery = 1000 } }
check("carved -20 -> 0",    RadArchery.getRecoverChance(arrows.carved), 0)
check("tipped 1000 -> 100", RadArchery.getRecoverChance(arrows.tipped), 100)

print("A non-numeric value falls back rather than erroring or comparing wrongly:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = "45" } }
check("carved string -> registry",
      RadArchery.getRecoverChance(arrows.carved), arrows.carved.recoverChance)

print("A nil entry returns 0 rather than erroring:")
check("nil entry", RadArchery.getRecoverChance(nil), 0)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
