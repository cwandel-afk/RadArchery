-- Offline unit test for the Bowyer magazine visibility conditions.
--
--   luajit tools/bowyer-magazine-gate-test.lua
--
-- The four bowyer*Visible functions decide which of a recipe's slow/Fast/Shortcut versions a
-- player is shown, and the eight OnAddToMenu/OnTest gates are thin wrappers over them. They
-- are pure (a known-recipes list in, a boolean out), so every cell of the plan's truth table
-- is asserted here: 5 knowledge states x 4 columns = 20 cells. Bulk recipes and their toggle
-- were removed 2026-09-17 (2026-09-17-remove-bulk-recipes-plan.md); this test used to also
-- sweep the two bulk-dependent conditions with the toggle on and off.
--
-- A wrong cell in play is silent: a recipe row is either absent when it should be offered, or
-- a Fast twin is offered before its magazine was read. Nothing prints to console.txt either way.
--
-- Results must be REAL booleans, not merely truthy/falsy. OnTestItem treats a non-Boolean
-- return as false (CraftRecipe.java:1028) and callLuaBool maps it to nil, so a nil leaking out
-- of a condition would hide a recipe that should be visible.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
dofile(here .. "/../42/media/lua/shared/RadArcheryRegistry.lua")

local failures = 0

local function check(label, got, want)
    if type(got) ~= "boolean" or got ~= want then
        print(string.format("  *** %-52s got %s (%s), want %s",
                            label, tostring(got), type(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-52s %s", label, tostring(got)))
    end
end

-- Stands in for the java.util.List getKnownRecipes() returns; only :contains is read.
local function fakeKnown(names)
    local set = {}
    for _, n in ipairs(names) do set[n] = true end
    return { contains = function(_, name) return set[name] == true end }
end

-- An ordered list, not a keyed table: a `nil_char = nil` entry would not exist in a table.
local STATES = {
    { name = "nil",       known = nil },
    { name = "neither",   known = fakeKnown({}) },
    { name = "mag1 only", known = fakeKnown({ RadArchery.BowyerMag1Marker }) },
    { name = "mag2 only", known = fakeKnown({ RadArchery.BowyerMag2Marker }) },
    { name = "both",      known = fakeKnown({ RadArchery.BowyerMag1Marker,
                                              RadArchery.BowyerMag2Marker }) },
}

-- Transcribed from the plan's truth table (2026-09-16-bowyer-magazines-v2-plan.md).
-- Order per row: nil, neither, mag1 only, mag2 only, both.
local EXPECTED = {
    { fn = "bowyerSlowSingleVisible",   want = { true,  true,  false, true,  false } },
    { fn = "bowyerFastSingleVisible",   want = { false, false, true,  false, true  } },
    { fn = "bowyerShortcutSlowVisible", want = { false, false, false, true,  false } },
    { fn = "bowyerShortcutFastVisible", want = { false, false, false, false, true  } },
}

local cells = 0
for _, row in ipairs(EXPECTED) do
    local fn = RadArchery[row.fn]
    if type(fn) ~= "function" then
        print("  *** RadArchery." .. row.fn .. " is missing")
        failures = failures + 1
    else
        print(row.fn .. ":")
        for i, state in ipairs(STATES) do
            check(state.name, fn(state.known), row.want[i])
            cells = cells + 1
        end
    end
end

print("")
if cells ~= 20 then
    print(string.format("  *** asserted %d cells, want 20", cells))
    failures = failures + 1
end
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print(string.format("OK (%d cells)", cells))
