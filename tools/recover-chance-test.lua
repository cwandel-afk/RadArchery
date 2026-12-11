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
local ORDER = { "carved", "fletched", "stoneTipped", "boneTipped", "metalTipped", "pinpointCarbon", "bodkin", "broadhead",
                "bulletPointCarbon", "broadheadCarbon" }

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
-- A detonating arrow is exempt: it has no roll and no sandbox option, so every block below that
-- reads a sandboxKey would fail on it. It is pinned by its own block instead.
for name, entry in pairs(RadArchery.BowArrows) do
    local known = RadArchery.arrowDetonates(entry)
    for _, listed in ipairs(ORDER) do
        if listed == name then known = true end
    end
    if not known then
        fail("arrow '" .. name .. "' is covered", "in BowArrows but not in this test's ORDER")
    end
end

-- A detonating arrow ALWAYS breaks (2026-10-06-firecracker-arrow-plan.md), so it must never also
-- carry a recovery option -- a slider that does nothing reads as a bug. And its Broken twin is
-- shared, so the repair map must send that twin back to the PLAIN arrow, never to this one.
print("Detonating arrows -- no roll, no option, and repair returns the plain arrow:")
local detonating = 0
for name, entry in pairs(RadArchery.BowArrows) do
    if RadArchery.arrowDetonates(entry) then
        detonating = detonating + 1
        check(name .. " sandboxKey is nil",      entry.sandboxKey, nil)
        check(name .. " recoverChance is 0",     entry.recoverChance, 0)
        check(name .. " getRecoverChance is 0",  RadArchery.getRecoverChance(entry), 0)
        local back = RadArchery.BrokenToArrowKey[entry.broken]
        check(name .. " broken repairs to a plain arrow",
              back ~= nil and back ~= name and not RadArchery.arrowDetonates(RadArchery.BowArrows[back]),
              true)
    end
end
check("firecracker is the one detonating arrow", detonating, 1)
check("arrowDetonates(nil) is false",        RadArchery.arrowDetonates(nil), false)
check("arrowDetonates(fletched) is false",   RadArchery.arrowDetonates(RadArchery.BowArrows.fletched), false)

print("isIgniter -- a lighter tag or a listed match type, with a use left:")
check("a lighter with 1 use",                RadArchery.isIgniter("Base.Lighter", true, 1), true)
check("a lighter with 0 uses",               RadArchery.isIgniter("Base.Lighter", true, 0), false)
check("Base.Matches untagged, 3 uses",       RadArchery.isIgniter("Base.Matches", false, 3), true)
check("Base.Matchbox untagged, 1 use",       RadArchery.isIgniter("Base.Matchbox", false, 1), true)
check("a candle (startfire only)",           RadArchery.isIgniter("Base.CandleLit", false, 5), false)
check("a non-number use count",              RadArchery.isIgniter("Base.Lighter", true, nil), false)
check("a truthy non-boolean tag is not true", RadArchery.isIgniter("Base.Lighter", "yes", 1), false)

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
    CarvedArrowRecovery = 0, MetalTippedArrowRecovery = 100, PinpointCarbonArrowRecovery = 73 } }
check("carved 0",   RadArchery.getRecoverChance(arrows.carved),  0)
check("tipped 100", RadArchery.getRecoverChance(arrows.metalTipped),  100)
check("hunting 73", RadArchery.getRecoverChance(arrows.pinpointCarbon), 73)

print("Out-of-range values are clamped, never passed through:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = -20, MetalTippedArrowRecovery = 1000 } }
check("carved -20 -> 0",    RadArchery.getRecoverChance(arrows.carved), 0)
check("tipped 1000 -> 100", RadArchery.getRecoverChance(arrows.metalTipped), 100)

print("A non-numeric value falls back rather than erroring or comparing wrongly:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = "45" } }
check("carved string -> registry",
      RadArchery.getRecoverChance(arrows.carved), arrows.carved.recoverChance)

print("A nil entry returns 0 rather than erroring:")
check("nil entry", RadArchery.getRecoverChance(nil), 0)

-- ARCHERY TARGET (2026-09-14-archery-target-plan.md). The same contract as above: every default
-- and rate is read from the file that ships it, never restated here. The zombie rate is a
-- file-local in RadArcheryXP.lua, so it is read out of that file's text rather than copied.

local function checkNear(label, got, want)
    if type(got) ~= "number" or type(want) ~= "number" or math.abs(got - want) > 1e-9 then
        print(string.format("  *** %-46s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-46s %.4f", label, got))
    end
end

local function readZombieXpPerHit()
    local f = io.open(here .. "/../42/media/lua/server/RadArcheryXP.lua", "r")
    if f == nil then return nil end
    local text = f:read("*a")
    f:close()
    return tonumber(text:match("local%s+ARCHERY_XP_PER_HIT%s*=%s*([%d%.]+)"))
end

print("Target recovery chance -- getRecoverChance's contract, on its own option:")
local targetDefault = RadArchery.TargetArrowRecoveryDefault
if type(targetDefault) ~= "number" or targetDefault <= 0 or targetDefault > 100 then
    -- 0 is rejected for the same reason as above: it looks exactly like a lodging bug.
    fail("TargetArrowRecoveryDefault", "missing or outside 1..100: " .. tostring(targetDefault))
end
SandboxVars = nil
check("no SandboxVars -> registry default", RadArchery.getTargetRecoverChance(), targetDefault)
SandboxVars = {}
check("no RadArchery table -> registry default", RadArchery.getTargetRecoverChance(), targetDefault)
SandboxVars = { RadArchery = { TargetArrowRecovery = 37 } }
check("set 37 is read verbatim", RadArchery.getTargetRecoverChance(), 37)
check("... and leaks into no arrow's chance",
      RadArchery.getRecoverChance(arrows.carved), arrows.carved.recoverChance)
SandboxVars = { RadArchery = { CarvedArrowRecovery = 7 } }
check("an arrow's option does not leak in", RadArchery.getTargetRecoverChance(), targetDefault)
SandboxVars = { RadArchery = { TargetArrowRecovery = 0 } }
check("0 is honoured", RadArchery.getTargetRecoverChance(), 0)
SandboxVars = { RadArchery = { TargetArrowRecovery = 100 } }
check("100 is honoured", RadArchery.getTargetRecoverChance(), 100)
SandboxVars = { RadArchery = { TargetArrowRecovery = -20 } }
check("-20 -> 0", RadArchery.getTargetRecoverChance(), 0)
SandboxVars = { RadArchery = { TargetArrowRecovery = 1000 } }
check("1000 -> 100", RadArchery.getTargetRecoverChance(), 100)
SandboxVars = { RadArchery = { TargetArrowRecovery = "45" } }
check("string -> registry default", RadArchery.getTargetRecoverChance(), targetDefault)

print("Target XP cap level -- same shape, and 0 (NO CAP) is a value, not a miss:")
local capDefault = RadArchery.TargetXpCapLevelDefault
if type(capDefault) ~= "number" or capDefault < 0 or capDefault > 10 then
    fail("TargetXpCapLevelDefault", "missing or outside 0..10: " .. tostring(capDefault))
end
SandboxVars = nil
check("no SandboxVars -> registry default", RadArchery.getTargetXpCapLevel(), capDefault)
SandboxVars = {}
check("no RadArchery table -> registry default", RadArchery.getTargetXpCapLevel(), capDefault)
SandboxVars = { RadArchery = { TargetXpCapLevel = 7 } }
check("set 7 is read verbatim", RadArchery.getTargetXpCapLevel(), 7)
SandboxVars = { RadArchery = { TargetXpCapLevel = 0 } }
check("0 (no cap) is returned as 0", RadArchery.getTargetXpCapLevel(), 0)
SandboxVars = { RadArchery = { TargetXpCapLevel = 10 } }
check("10 is honoured", RadArchery.getTargetXpCapLevel(), 10)
SandboxVars = { RadArchery = { TargetXpCapLevel = -3 } }
check("-3 -> 0", RadArchery.getTargetXpCapLevel(), 0)
SandboxVars = { RadArchery = { TargetXpCapLevel = 99 } }
check("99 -> 10", RadArchery.getTargetXpCapLevel(), 10)
SandboxVars = { RadArchery = { TargetXpCapLevel = "3" } }
check("string -> registry default", RadArchery.getTargetXpCapLevel(), capDefault)
SandboxVars = nil

-- The zombie corners pin awardArchery's SHIPPED arithmetic, which now delegates to this function.
print("archeryXpAmount -- one hit, the zombie rate and the target rate:")
local zombieRate = readZombieXpPerHit()
if zombieRate == nil then
    fail("ARCHERY_XP_PER_HIT in RadArcheryXP.lua", "not found -- the zombie corners cannot run")
end
local rates = { { "zombie", zombieRate }, { "target", RadArchery.TargetArcheryXpPerHit } }
for _, pair in ipairs(rates) do
    local name, rate = pair[1], pair[2]
    if type(rate) == "number" then
        checkNear(name .. " A0, boost present -> the rate",
                  RadArchery.archeryXpAmount(0, false, 1, rate), rate)
        checkNear(name .. " A0, no boost -> x4 (cancels the 0.25)",
                  RadArchery.archeryXpAmount(0, true, 1, rate), rate * 4)
        checkNear(name .. " A4, boost present -> no /2.7 yet",
                  RadArchery.archeryXpAmount(4, false, 1, rate), rate)
        checkNear(name .. " A5, boost present -> /2.7",
                  RadArchery.archeryXpAmount(5, false, 1, rate), rate / 2.7)
    else
        fail(name .. " rate", "missing or not a number: " .. tostring(rate))
    end
end

print("effectiveBowRange -- the fold RadArcheryAiming.lua and the target share:")
local carved = RadArchery.BowArcheryScaling.RadCarvedBow
if carved == nil then
    fail("BowArcheryScaling.RadCarvedBow", "missing -- the range corners cannot run")
else
    checkNear("RadCarvedBow A0, arrow x1.0 is the base range",
              RadArchery.effectiveBowRange("RadCarvedBow", 0, 1.0), carved.maxRange)
    checkNear("RadCarvedBow A10, arrow x1.0",
              RadArchery.effectiveBowRange("RadCarvedBow", 10, 1.0),
              carved.maxRange + RadArchery.archeryRangeBonus(10))
    checkNear("RadCarvedBow A99 clamps to the A10 value",
              RadArchery.effectiveBowRange("RadCarvedBow", 99, 1.0),
              RadArchery.effectiveBowRange("RadCarvedBow", 10, 1.0))
end
print("effectiveBowRange -- the 40-tile cap fires (Heavy Compound + a 1.1x arrow, Archery 10):")
checkNear("RadHeavyCompoundBow A10, arrow x1.1 hits the cap",
          RadArchery.effectiveBowRange("RadHeavyCompoundBow", 10, 1.1),
          RadArchery.MaxEffectiveRange)
check("unknown bow type -> nil", RadArchery.effectiveBowRange("NotABow", 0, 1.0), nil)
check("nil bow type -> nil", RadArchery.effectiveBowRange(nil, 0, 1.0), nil)
for bowType in pairs(RadArchery.Bows) do
    if type(RadArchery.effectiveBowRange(bowType, 0, 1.0)) ~= "number" then
        fail(bowType .. " has a range", "nil -- the target can never register a hit")
    end
end

-- The sight band rides the range fold: 0.4 x effectiveBowRange, so the cap applies BEFORE the 0.4.
print("bowSightRange -- min 2, max SightRangeFraction x effectiveBowRange:")
local function checkBand(label, gotMin, gotMax, wantMin, wantMax, tol)
    tol = tol or 1e-9
    if type(gotMin) ~= "number" or type(gotMax) ~= "number"
        or math.abs(gotMin - wantMin) > tol or math.abs(gotMax - wantMax) > tol then
        fail(label, string.format("got %s / %s, want %s / %s", tostring(gotMin),
                                  tostring(gotMax), tostring(wantMin), tostring(wantMax)))
    else
        print(string.format("      %-46s %.4f / %.4f", label, gotMin, gotMax))
    end
end
local function checkNilBand(label, gotMin, gotMax)
    check(label .. " (min)", gotMin, nil)
    check(label .. " (max)", gotMax, nil)
end
do
    local mn, mx = RadArchery.bowSightRange("RadCrudeCarvedBow", 0, 1.0)
    checkBand("Crude A0, arrow x1.0", mn, mx, 2.0, 6.0)
    mn, mx = RadArchery.bowSightRange("RadCarvedBow", 0, 1.0)
    checkBand("Carved A0, arrow x1.0", mn, mx, 2.0, 7.2)
    mn, mx = RadArchery.bowSightRange("RadCrudeCarvedBow", 0, 0.5)
    checkBand("Crude A0, Carved Arrow x0.5", mn, mx, 2.0, 3.0)
    mn, mx = RadArchery.bowSightRange("RadHeavyCompoundBow", 10, 1.0)
    checkBand("Heavy A10, arrow x1.0 (the 40-tile cap)", mn, mx, 2.0, 16.0)
    mn, mx = RadArchery.bowSightRange("RadHeavyCompoundBow", 10, 1.1)
    checkBand("Heavy A10, arrow x1.1 (still the cap)", mn, mx, 2.0, 16.0)
    local mn10, mx10 = RadArchery.bowSightRange("RadCarvedBow", 10, 1.0)
    mn, mx = RadArchery.bowSightRange("RadCarvedBow", 99, 1.0)
    checkBand("Carved A99 equals A10", mn, mx, mn10, mx10)
    checkNilBand("unknown type -> nil", RadArchery.bowSightRange("NotABow", 0, 1.0))
    checkNilBand("nil type -> nil", RadArchery.bowSightRange(nil, 0, 1.0))
end

print("bowSightRange -- every bow and the slingshot, every round, Archery 0..10:")
do
    local multis = {}
    for _, row in pairs(RadArchery.BowArrows) do multis[#multis + 1] = row.rangeMulti end
    for _, row in pairs(RadArchery.SlingshotAmmo) do multis[#multis + 1] = row.rangeMulti end
    local cases, bad = 0, 0
    for id in pairs(RadArchery.BowArcheryScaling) do
        for _, multi in ipairs(multis) do
            local prev = nil
            for level = 0, 10 do
                local mn, mx = RadArchery.bowSightRange(id, level, multi)
                cases = cases + 1
                if type(mx) ~= "number" or type(mn) ~= "number" or not (mx > mn)
                    or (prev ~= nil and mx < prev) then
                    bad = bad + 1
                    fail(string.format("%s A%d x%s", id, level, tostring(multi)),
                         string.format("band %s / %s after %s", tostring(mn), tostring(mx),
                                       tostring(prev)))
                end
                prev = mx
            end
        end
    end
    check(string.format("%d cases: max a number, > min, never falls", cases), bad, 0)
end

print("crossbowSightRange -- OFF is the script's 2 / 10, ON mirrors Aiming's 1 -/+ L/30:")
do
    for _, lvl in ipairs({ 0, 5, 10 }) do
        local mn, mx = RadArchery.crossbowSightRange("RadCrossbow", lvl, false)
        checkBand("off, A" .. lvl, mn, mx, 2.0, 10.0)
    end
    local mn, mx = RadArchery.crossbowSightRange("RadCrossbow", 0, true)
    checkBand("on, A0", mn, mx, 2.0, 10.0)
    mn, mx = RadArchery.crossbowSightRange("RadCrossbow", 5, true)
    checkBand("on, A5", mn, mx, 1.6667, 11.6667, 0.001)
    mn, mx = RadArchery.crossbowSightRange("RadCrossbow", 10, true)
    checkBand("on, A10", mn, mx, 1.3333, 13.3333, 0.001)
    local mn10, mx10 = RadArchery.crossbowSightRange("RadCrossbow", 10, true)
    mn, mx = RadArchery.crossbowSightRange("RadCrossbow", 99, true)
    checkBand("on, A99 equals A10", mn, mx, mn10, mx10)
    checkNilBand("unknown type -> nil", RadArchery.crossbowSightRange("NotACrossbow", 0, true))
    checkNilBand("a bow id -> nil (never a crossbow row)",
                 RadArchery.crossbowSightRange("RadCrudeCarvedBow", 0, true))
    checkNilBand("the crossbow -> nil from bowSightRange",
                 RadArchery.bowSightRange("RadCrossbow", 0, 1.0))
end

-- ARROW BREAK/REPAIR (2026-09-19-arrow-break-chance-plan.md). arrowRepairChance is the only
-- offline-testable number the feature adds: the recipe OnCreate that consumes it needs a real
-- CraftRecipeData, so the corners are pinned here instead.
print("arrowRepairChance -- the Fletching ladder behind RepairBroken<Arrow>:")
check("Fletching 0 -> the floor",        RadArchery.arrowRepairChance(0),  20)
check("Fletching 5 -> base + 5 levels",  RadArchery.arrowRepairChance(5),  42.5)
check("Fletching 10 -> the ceiling",     RadArchery.arrowRepairChance(10), 65)
check("a negative level clamps to 0",    RadArchery.arrowRepairChance(-3), 20)
check("a level above 10 clamps to 10",   RadArchery.arrowRepairChance(99), 65)
check("a non-number level reads as 0",   RadArchery.arrowRepairChance("7"), 20)
check("nil reads as 0 too",              RadArchery.arrowRepairChance(nil), 20)
-- A maxed fletcher must still be able to LOSE an arrow -- the ceiling is a balance decision,
-- not an artifact of the arithmetic, so 100 is asserted against rather than merely not reached.
check("even Fletching 10 can fail",      RadArchery.arrowRepairChance(10) < 100, true)

-- The ONE place a Broken item's full type is spelled. A missing field silently downgrades the
-- loss branch to the old "arrow just vanishes" behaviour, which is exactly what it used to do.
print("Every arrow names a broken counterpart:")
for _, name in ipairs(ORDER) do
    local entry = arrows[name]
    if entry then
        if type(entry.broken) ~= "string" or entry.broken == "" then
            fail(name .. " broken", "missing or not a non-empty string")
        else
            print(string.format("      %-46s %s", name, entry.broken))
        end
    end
end

-- ARROW REPAIR MODAL (2026-09-29-arrow-repair-modal-plan.md). The action's complete() needs a real
-- InventoryItem, so only the spend arithmetic and the roster map are pinned offline.
print("arrowRepairMaterialCost -- the per-arrow spend:")
check("Thread costs 2",                  RadArchery.arrowRepairMaterialCost("Base.Thread"), 2)
check("Twine costs 1",                   RadArchery.arrowRepairMaterialCost("Base.Twine"), 1)
check("an unknown material -> nil",      RadArchery.arrowRepairMaterialCost("Base.NotAMaterial"), nil)
check("nil -> nil",                      RadArchery.arrowRepairMaterialCost(nil), nil)

print("arrowRepairMaxFromUses -- how many arrows a pool of uses pays for:")
check("5 uses at 1 -> 5",                RadArchery.arrowRepairMaxFromUses(5, 1), 5)
check("5 uses at 2 -> 2 (floors)",       RadArchery.arrowRepairMaxFromUses(5, 2), 2)
check("0 uses -> 0",                     RadArchery.arrowRepairMaxFromUses(0, 1), 0)
check("a zero cost -> 0, not a divide",  RadArchery.arrowRepairMaxFromUses(5, 0), 0)
check("a nil cost -> 0",                 RadArchery.arrowRepairMaxFromUses(5, nil), 0)

print("arrowRepairCappedCount -- broken arrows or material, whichever runs out first:")
check("10 broken, material for 3 -> 3",  RadArchery.arrowRepairCappedCount(10, 3), 3)
check("2 broken, material for 999 -> 2", RadArchery.arrowRepairCappedCount(2, 999), 2)
check("a nil count -> 0",                RadArchery.arrowRepairCappedCount(nil, 3), 0)

-- The context menu offers Repair ONLY on a key of this map, so a missing row is an unrepairable arrow.
print("BrokenToArrowKey -- every broken id round-trips to its own arrow:")
for _, name in ipairs(ORDER) do
    local entry = arrows[name]
    if entry then
        check(name .. " round trip", RadArchery.BrokenToArrowKey[entry.broken], name)
    end
end
local brokenKeys = 0
for _ in pairs(RadArchery.BrokenToArrowKey) do brokenKeys = brokenKeys + 1 end
check("one row per arrow, no extras",    brokenKeys, #ORDER)

-- MISSED ARROWS LAND (2026-10-05-missed-arrows-land-plan.md). The pure half of the feature: the
-- break chance, the break roll, the line walk and where on the line the arrow comes down. The
-- default and the band are read from the registry, for the same reason as every block above.
print("getMissBreakChance -- getTargetRecoverChance's contract, on its own option:")
local missDefault = RadArchery.MissBreakChanceDefault
if type(missDefault) ~= "number" or missDefault <= 0 or missDefault > 100 then
    -- 0 would make every missed arrow land whole on a dropped option, and nobody would notice.
    fail("MissBreakChanceDefault", "missing or outside 1..100: " .. tostring(missDefault))
end
SandboxVars = nil
check("no SandboxVars -> registry default", RadArchery.getMissBreakChance(), missDefault)
SandboxVars = {}
check("no RadArchery table -> registry default", RadArchery.getMissBreakChance(), missDefault)
SandboxVars = { RadArchery = { TargetArrowRecovery = 12 } }
check("a missing key -> registry default", RadArchery.getMissBreakChance(), missDefault)
SandboxVars = { RadArchery = { MissedArrowBreakChance = 37 } }
check("set 37 is read verbatim", RadArchery.getMissBreakChance(), 37)
check("... and leaks into no target chance", RadArchery.getTargetRecoverChance(),
      RadArchery.TargetArrowRecoveryDefault)
SandboxVars = { RadArchery = { MissedArrowBreakChance = 0 } }
check("0 is honoured", RadArchery.getMissBreakChance(), 0)
SandboxVars = { RadArchery = { MissedArrowBreakChance = 100 } }
check("100 is honoured", RadArchery.getMissBreakChance(), 100)
SandboxVars = { RadArchery = { MissedArrowBreakChance = -20 } }
check("-20 -> 0", RadArchery.getMissBreakChance(), 0)
SandboxVars = { RadArchery = { MissedArrowBreakChance = 1000 } }
check("1000 -> 100", RadArchery.getMissBreakChance(), 100)
SandboxVars = { RadArchery = { MissedArrowBreakChance = "45" } }
check("string -> registry default", RadArchery.getMissBreakChance(), missDefault)
SandboxVars = nil

print("rollMissBroken -- BELOW the chance breaks, the mirror of recovery:")
local function countBroken(chance)
    local n = 0
    for roll = 0, 99 do
        if RadArchery.rollMissBroken(chance, roll) then n = n + 1 end
    end
    return n
end
check("chance 0 never breaks (rolls 0..99)",   countBroken(0), 0)
check("chance 100 always breaks (rolls 0..99)", countBroken(100), 100)
check("chance 90 breaks 90 of 100 rolls",       countBroken(90), 90)
check("chance 90, roll 89 -> broken",           RadArchery.rollMissBroken(90, 89), true)
check("chance 90, roll 90 -> whole",            RadArchery.rollMissBroken(90, 90), false)

print("missWalk -- the last sample still in a clear square:")
-- Stub line: sample i sits in square floor(i / 4), so four samples per tile, like the real walk.
local function keyAt(i) return tostring(math.floor(i / 4)) end
local blockedCalls = 0
local function never() blockedCalls = blockedCalls + 1 return false end
check("open line returns steps", RadArchery.missWalk(40, keyAt, never), 40)
check("isBlocked called once per NEW square only", blockedCalls, 10)
local function wallBefore(sample)
    return function(_, key) return key == keyAt(sample) end
end
-- A wall between samples 9 and 10 needs a square edge there: 1 sample per square for this case.
local function perSample(i) return tostring(i) end
check("a wall between samples 9 and 10 -> 9",
      RadArchery.missWalk(40, perSample, function(_, key) return key == "10" end), 9)
check("a wall on the 4-per-tile line stops before its square",
      RadArchery.missWalk(40, keyAt, wallBefore(12)), 11)
blockedCalls = 0
RadArchery.missWalk(8, function() return "same" end, never)
check("repeated keys never call isBlocked", blockedCalls, 0)
check("a nil key ends the walk before it",
      RadArchery.missWalk(40, function(i) if i >= 7 then return nil end return keyAt(i) end,
                          never), 6)
check("a block on the very first new square -> 0 (origin)",
      RadArchery.missWalk(40, perSample, function() return true end), 0)

print("missLandingStep -- min(blocker, random band step):")
local bandLow, bandHigh = RadArchery.MissBandLow, RadArchery.MissBandHigh
if type(bandLow) ~= "number" or type(bandHigh) ~= "number" or bandLow < 0 or bandLow > bandHigh
        or bandHigh > 1 then
    fail("MissBandLow / MissBandHigh", "missing or not 0 <= low <= high <= 1")
end
local N = 80
local lowStep, highStep = math.floor(N * bandLow), math.floor(N * bandHigh)
check("no blocker, roll 0 -> the band's near edge",  RadArchery.missLandingStep(N, N, 0), lowStep)
check("no blocker, roll 1 -> the band's far edge",   RadArchery.missLandingStep(N, N, 1), highStep)
local inBand = true
for r = 0, 100 do
    local k = RadArchery.missLandingStep(N, N, r / 100)
    if k < lowStep or k > N then inBand = false end
end
check("no blocker, every roll stays in the band", inBand, true)
local allThree = true
for r = 0, 100 do
    if RadArchery.missLandingStep(3, N, r / 100) ~= 3 then allThree = false end
end
check("a blocker at 3 -> 3 for every roll", allThree, true)
check("lastClear beyond the band -> the band step",
      RadArchery.missLandingStep(N - 1, N, 0), lowStep)
check("a negative lastClear floors at 0", RadArchery.missLandingStep(-2, N, 0.5), 0)

-- CROSSBOW BOLTS (2026-10-18-crossbow-plan.md). A bolt reuses its ARROW's sandbox slider, so a
-- bolt row's key, default and option must be the arrow row's exactly -- zero new options.
print("CrossbowBolts -- each bolt shares its arrow's recovery default and sandbox option:")
local boltRows = 0
for key, bolt in pairs(RadArchery.CrossbowBolts) do
    boltRows = boltRows + 1
    if RadArchery.arrowDetonates(bolt) then
        check(key .. " (detonating) has no sandboxKey", bolt.sandboxKey, nil)
    else
        local arrow = RadArchery.BowArrows[key]
        if arrow == nil then
            fail("bolt '" .. key .. "' has an arrow", "no BowArrows row with the same key")
        else
            check(key .. " recoverChance = the arrow's", bolt.recoverChance, arrow.recoverChance)
            check(key .. " sandboxKey = the arrow's",    bolt.sandboxKey, arrow.sandboxKey)
            SandboxVars = { RadArchery = { [arrow.sandboxKey] = 13 } }
            check(key .. " follows the arrow's slider",  RadArchery.getRecoverChance(bolt), 13)
            check(key .. " ... and so does the arrow",   RadArchery.getRecoverChance(arrow), 13)
            SandboxVars = nil
            check(key .. " falls back to the default",   RadArchery.getRecoverChance(bolt),
                  arrow.recoverChance)
            check(key .. " BrokenToBoltKey round trip",  RadArchery.BrokenToBoltKey[bolt.broken], key)
        end
    end
end
check("eleven bolt rows", boltRows, 11)
check("the Firecracker Bolt detonates", RadArchery.arrowDetonates(RadArchery.CrossbowBolts.firecracker), true)
check("... and its shared twin round-trips to the PLAIN fletched key",
      RadArchery.BrokenToBoltKey[RadArchery.CrossbowBolts.firecracker.broken], "fletched")

print("BrokenToAmmo -- every arrow and bolt broken id maps to its WHOLE row:")
local ammoRows, wantRows = 0, 0
for _ in pairs(RadArchery.BrokenToAmmo) do ammoRows = ammoRows + 1 end
for _, tbl in ipairs({ RadArchery.BowArrows, RadArchery.CrossbowBolts }) do
    for key, entry in pairs(tbl) do
        if not RadArchery.arrowDetonates(entry) then
            wantRows = wantRows + 1
            check(entry.broken .. " -> " .. key, RadArchery.BrokenToAmmo[entry.broken], entry)
        end
    end
end
check("one row per broken id, no extras", ammoRows, wantRows)
check("shared Fletched Arrow twin -> the PLAIN fletched row",
      RadArchery.BrokenToAmmo[RadArchery.BowArrows.fletched.broken], RadArchery.BowArrows.fletched)
check("Fletched Bolt twin -> the PLAIN fletched bolt",
      RadArchery.BrokenToAmmo[RadArchery.CrossbowBolts.fletched.broken],
      RadArchery.CrossbowBolts.fletched)

-- The MARBLE (2026-10-22-slingshot-plan.md): ONE fixed chance for a hit and a miss, no sandbox
-- option -- so no arrow slider may ever reach it, and the 0..99 roll boundary sits at 80.
print("Marble -- a fixed chance, no sandbox option, and the groundOnlyKept boundary:")
local marble = RadArchery.SlingshotAmmo.marble
local savedSandbox = SandboxVars
SandboxVars = nil
check("marble chance, SandboxVars absent", RadArchery.getRecoverChance(marble), 80)
SandboxVars = { RadArchery = {} }
check("marble chance, empty RadArchery vars", RadArchery.getRecoverChance(marble), 80)
SandboxVars = { RadArchery = { CarvedArrowRecovery = 3, FletchedArrowRecovery = 100,
                               BodkinArrowRecovery = 0 } }
check("marble ignores every arrow slider", RadArchery.getRecoverChance(marble), 80)
SandboxVars = savedSandbox
check("marble has no sandboxKey", marble.sandboxKey, nil)
check("marble has no broken twin", marble.broken, nil)

check("roll 0 at 80 -> kept", RadArchery.groundOnlyKept(marble, 0), true)
check("roll 79 at 80 -> kept", RadArchery.groundOnlyKept(marble, 79), true)
check("roll 80 at 80 -> lost", RadArchery.groundOnlyKept(marble, 80), false)
check("roll 99 at 80 -> lost", RadArchery.groundOnlyKept(marble, 99), false)
check("non-number roll -> lost", RadArchery.groundOnlyKept(marble, nil), false)
local never = { recoverChance = 0, groundOnly = true }
local always = { recoverChance = 100, groundOnly = true }
check("chance 0, roll 0 -> lost (never)", RadArchery.groundOnlyKept(never, 0), false)
check("chance 0, roll 99 -> lost (never)", RadArchery.groundOnlyKept(never, 99), false)
check("chance 100, roll 0 -> kept (always)", RadArchery.groundOnlyKept(always, 0), true)
check("chance 100, roll 99 -> kept (always)", RadArchery.groundOnlyKept(always, 99), true)

check("ammoGroundOnly(nil) -> false", RadArchery.ammoGroundOnly(nil), false)
check("ammoGroundOnly(fletched arrow) -> false",
      RadArchery.ammoGroundOnly(RadArchery.BowArrows.fletched), false)
check("ammoGroundOnly(marble) -> true", RadArchery.ammoGroundOnly(marble), true)

-- A ground-only row is never lodged, so a broken twin or a slider on one would be dead data.
local groundRows = 0
for _, tbl in ipairs({ RadArchery.BowArrows, RadArchery.CrossbowBolts, RadArchery.SlingshotAmmo }) do
    for key, entry in pairs(tbl) do
        if RadArchery.ammoGroundOnly(entry) then
            groundRows = groundRows + 1
            check(key .. " (ground-only) carries no sandboxKey", entry.sandboxKey, nil)
            check(key .. " (ground-only) carries no broken", entry.broken, nil)
        end
    end
end
check("exactly three ground-only rows", groundRows, 3)

-- The BEARING and the ROCK (2026-10-26-slingshot-ammo-tiers-plan.md): fixed 90 / 60 on the
-- row, no sandbox option. Literals written out on purpose, as the marble's 80 above.
print("Bearing and rock -- fixed chances, no sandbox option, and their roll boundaries:")
local bearing = RadArchery.SlingshotAmmo.bearing
local rock = RadArchery.SlingshotAmmo.rock
for _, case in ipairs({ { "bearing", bearing, 90 }, { "rock", rock, 60 } }) do
    local name, row, want = case[1], case[2], case[3]
    local saved = SandboxVars
    SandboxVars = nil
    check(name .. " chance, SandboxVars absent", RadArchery.getRecoverChance(row), want)
    SandboxVars = { RadArchery = {} }
    check(name .. " chance, empty RadArchery vars", RadArchery.getRecoverChance(row), want)
    SandboxVars = { RadArchery = { CarvedArrowRecovery = 3, FletchedArrowRecovery = 100,
                                   BodkinArrowRecovery = 0 } }
    check(name .. " ignores every arrow slider", RadArchery.getRecoverChance(row), want)
    SandboxVars = saved
    check(name .. " roll 0 -> kept", RadArchery.groundOnlyKept(row, 0), true)
    check(name .. " roll " .. (want - 1) .. " -> kept", RadArchery.groundOnlyKept(row, want - 1), true)
    check(name .. " roll " .. want .. " -> lost", RadArchery.groundOnlyKept(row, want), false)
    check(name .. " roll 99 -> lost", RadArchery.groundOnlyKept(row, 99), false)
    check("ammoGroundOnly(" .. name .. ") -> true", RadArchery.ammoGroundOnly(row), true)
    check(name .. " has no sandboxKey", row.sandboxKey, nil)
    check(name .. " has no broken twin", row.broken, nil)
    check(name .. " has no bang", row.bang, nil)
    check(name .. " has no detonates", row.detonates, nil)
end

-- The PRIMER (2026-10-25-shotgun-primers-plan.md): a bang round, never ground-only, never an
-- igniter round -- one flag, one meaning. No arrow or bolt may carry bang.
print("Primer -- the bang flag, and that only the primer carries it:")
local primer = RadArchery.SlingshotAmmo.primer
check("ammoBangs(nil) -> false", RadArchery.ammoBangs(nil), false)
check("ammoBangs(marble) -> false", RadArchery.ammoBangs(marble), false)
check("ammoBangs(fletched arrow) -> false", RadArchery.ammoBangs(RadArchery.BowArrows.fletched), false)
check("ammoBangs(firecracker arrow) -> false",
      RadArchery.ammoBangs(RadArchery.BowArrows.firecracker), false)
check("ammoBangs(primer) -> true", RadArchery.ammoBangs(primer), true)
check("arrowDetonates(primer) -> false", RadArchery.arrowDetonates(primer), false)
check("ammoGroundOnly(primer) -> false", RadArchery.ammoGroundOnly(primer), false)
check("primer has no broken twin", primer.broken, nil)
check("primer has no sandboxKey", primer.sandboxKey, nil)
check("primer has no detonates", primer.detonates, nil)
check("primer recoverChance", primer.recoverChance, 0)
local bangRows, bangInSling = 0, 0
for _, tbl in ipairs({ RadArchery.BowArrows, RadArchery.CrossbowBolts, RadArchery.SlingshotAmmo }) do
    for _, entry in pairs(tbl) do
        if RadArchery.ammoBangs(entry) then
            bangRows = bangRows + 1
            if tbl == RadArchery.SlingshotAmmo then bangInSling = bangInSling + 1 end
        end
    end
end
check("exactly one bang row", bangRows, 1)
check("the bang row is in SlingshotAmmo", bangInSling, 1)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
