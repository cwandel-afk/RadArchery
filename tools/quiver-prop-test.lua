-- Offline unit test for RadArchery.quiverProp.
--
--   luajit tools/quiver-prop-test.lua
--
-- The function is pure Lua with no engine dependency, which is why the bucket ladder lives
-- in the registry rather than inline in the display handler. A wrong boundary renders a
-- perfectly plausible bundle of arrows -- it just renders the wrong one -- so playing the
-- game cannot distinguish a correct ladder from an incorrect one. This file is the only
-- place the boundaries are checked at all.
--
-- THE PROP NAMES ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE, for the same reason
-- tools/bow-strain-test.lua and tools/recover-chance-test.lua state: a second copy of a
-- value is not a second opinion, it is one more thing to forget. What IS asserted here is
-- the SHAPE of the ladder -- which bucket a count falls into -- because that is the
-- design decision, and it is expressed as tier indices rather than names.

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

-- Tier 1 is the largest bucket (10+), the last tier the smallest (exactly 1). Expressing
-- the expectations as indices means renaming a prop cannot silently rewrite the ladder.
local function propForTier(i)
    return RadArchery.QuiverArrowTiers[i].prop
end

local TIERS = #RadArchery.QuiverArrowTiers

print("Buckets: 1 / 2 / 3 / 4 / 5-6 / 7-9 / 10+")
print("")

check("0 arrows -> no bundle worn", RadArchery.quiverProp(0), nil)
check("negative count -> no bundle worn", RadArchery.quiverProp(-3), nil)

check("1 arrow", RadArchery.quiverProp(1), propForTier(7))
check("2 arrows", RadArchery.quiverProp(2), propForTier(6))
check("3 arrows", RadArchery.quiverProp(3), propForTier(5))
check("4 arrows", RadArchery.quiverProp(4), propForTier(4))
check("5 arrows (bucket floor)", RadArchery.quiverProp(5), propForTier(3))
check("6 arrows (bucket ceiling)", RadArchery.quiverProp(6), propForTier(3))
check("7 arrows (bucket floor)", RadArchery.quiverProp(7), propForTier(2))
check("9 arrows (bucket ceiling)", RadArchery.quiverProp(9), propForTier(2))
check("10 arrows (bucket floor)", RadArchery.quiverProp(10), propForTier(1))
check("15 arrows (a well-stocked quiver)", RadArchery.quiverProp(15), propForTier(1))
check("99 arrows (top tier is open-ended)", RadArchery.quiverProp(99), propForTier(1))

check("the ladder still has 7 tiers", TIERS, 7)

print("")
print("Ladder shape:")

-- Descending, strictly. A tie or an ascending pair makes an earlier tier shadow a later
-- one, which reads as a bucket that can never be selected.
local ok = true
for i = 2, #RadArchery.QuiverArrowTiers do
    if RadArchery.QuiverArrowTiers[i].min >= RadArchery.QuiverArrowTiers[i - 1].min then
        ok = false
    end
end
check("tiers strictly descending by min", ok, true)

check("bottom tier is min = 1",
      RadArchery.QuiverArrowTiers[#RadArchery.QuiverArrowTiers].min, 1)

-- The prop suffix is the arrow count its mesh draws, so a CLOSED bucket -- one whose `min`
-- is the only count it serves -- must name itself: min = 3 wears ..._03. Only the two
-- open-topped tiers (7-9 and 10+) span counts above their own name, and they are excluded
-- rather than exempted by a hardcoded index, so the check survives a new tier being added.
--
-- Without this, a ladder that reads correctly and a ladder off by one mesh are the same
-- text to a reviewer and the same picture to a player: both wear SOME bundle of arrows.
local mismatched = {}
for i = 1, TIERS do
    local tier = RadArchery.QuiverArrowTiers[i]
    local nextMin = (i > 1) and RadArchery.QuiverArrowTiers[i - 1].min or nil
    local closed = nextMin ~= nil and nextMin == tier.min + 1
    if closed then
        local want = string.format("RadArcheryQuiverArrows_%02d", tier.min)
        if tier.prop ~= want then
            mismatched[#mismatched + 1] =
                string.format("min %d wears %s, not %s", tier.min, tier.prop, want)
        end
    end
end
check("closed buckets wear the mesh named for their count",
      #mismatched == 0 and true or table.concat(mismatched, "; "), true)

-- Every count a quiver can actually reach must resolve. A gap renders an empty quiver at
-- exactly one count and is invisible at every other.
--
-- THE CEILING IS NO LONGER READ FROM RadArchery.Quivers. Each row used to carry
-- `capacity = 15` and this swept 1..15; the count cap was removed on 2026-08-21 (see
-- lua/server/RadArcheryQuiver.lua) and the limit is now the item script's `Capacity =`
-- weight budget -- 1 against an arrow's 0.025, so forty arrows, or eighty for an Organized
-- character (ItemContainer.java:195-208). 200 is deliberately far above both: an MP drag
-- reaches no limit at all (ISInventoryTransferAction.lua:75), so a quiver in the wild can
-- hold more than any budget predicts, and the top display tier is open-ended precisely so
-- that it still renders when it does.
local largest = 200
local gaps = 0
for n = 1, largest do
    if RadArchery.quiverProp(n) == nil then gaps = gaps + 1 end
end
check(string.format("no unmatched count in 1..%d", largest), gaps, 0)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
