-- Offline unit test for RadArchery.strainPerShot and RadArchery.getBowStrainFactor.
--
--   luajit tools/bow-strain-test.lua
--
-- Both are pure Lua with no engine dependency, which is the whole reason the formula lives
-- in the registry rather than inline in the handler: arm stiffness is invisible until it
-- crosses the Pain moodle threshold roughly fifteen shots later, so a wrong coefficient is
-- indistinguishable from a right one by playing. This file is the only place the numbers
-- are checked at all.
--
-- BALANCE NUMBERS ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE -- the same rule
-- tools/recover-chance-test.lua states, and for the same reason: a second copy of a balance
-- number is not a second opinion, it is one more thing to forget when retuning. Drift
-- between the registry and the shipped sandbox default is caught independently by
-- tools/bow-strain-audit.py.
--
-- WHAT IS HARDCODED BELOW ARE ENGINE CONSTANTS, not balance choices. They are facts about
-- Build 42 with a file:line each, and if a patch changes one, this test SHOULD fail:
--
--   stiffness -> pain      part pain = additionalPain + stiffness / 3.5
--                          (BodyPart.java:1109-1111, getAdditionalPain(true))
--   pain weighting         each part's contribution is scaled by its painModifier
--                          (BodyDamage.java:2362, BodyPartType.getPainModifyer) --
--                          hand 0.5, forearm 0.6, upper arm 0.6 (BodyPartType.java:30-105,
--                          the first float in each constructor call)
--   Pain moodle level 1    at 10 pain (MoodleStat.java:20, MoodleStat.PAIN thresholds
--                          10 / 20 / 50 / 75)
--
-- Those four together are what turn "stiffness per shot" into the only number a player can
-- actually perceive: how many shots until the Pain moodle appears. That is the figure the
-- feature was specified in, so it is the figure asserted here.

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
        print(string.format("      %-52s %.3f", label, got))
    end
end

local function checkRange(label, got, lo, hi)
    if type(got) ~= "number" or got < lo or got > hi then
        print(string.format("  *** %-52s got %s, want %s..%s",
                            label, tostring(got), tostring(lo), tostring(hi)))
        failures = failures + 1
    else
        print(string.format("      %-52s %.2f", label, got))
    end
end

local function fail(label, why)
    print(string.format("  *** %-52s %s", label, why))
    failures = failures + 1
end

-- Engine constants -- see the header. Not balance, not tunable here.
local STIFFNESS_TO_PAIN = 3.5
local PAIN_MOD = { Hand_R = 0.5, ForeArm_R = 0.6, UpperArm_R = 0.6,
                   Hand_L = 0.5, ForeArm_L = 0.6 }
local PAIN_MOODLE_LEVEL_1 = 10

-- Shots until the Pain moodle appears, given the per-shot stiffness applied to each PRIMARY
-- arm part. Mirrors how the engine aggregates: every part the shot touches contributes
-- stiffness/3.5 scaled by its own pain modifier, and the moodle lights at 10.
--
-- Decay is deliberately NOT modelled. BodyPart.update bleeds stiffness at 0.002 x the frame
-- multiplier (BodyPart.java:467-474), so a player firing at any realistic cadence reaches
-- the moodle LATER than this figure, never sooner. Treating it as the floor keeps the
-- assertion one-sided and stops this test failing on an unrelated cadence assumption.
local function shotsToPainMoodle(strain)
    if type(strain) ~= "number" or strain <= 0 then return math.huge end
    local perShot = 0
    for _, part in ipairs(RadArchery.StrainParts) do
        perShot = perShot + strain * PAIN_MOD[part] / STIFFNESS_TO_PAIN
    end
    for _, part in ipairs(RadArchery.StrainPartsOffHand) do
        perShot = perShot + strain * RadArchery.StrainOffHandRatio * PAIN_MOD[part] / STIFFNESS_TO_PAIN
    end
    return PAIN_MOODLE_LEVEL_1 / perShot
end

-- Fixed order so the output is stable; BowStrain itself is a hash.
local ORDER = {
    "CrudeCarvedBow", "CarvedBow", "FineCarvedBow",
    "CompoundBowRed", "CompoundBowBlue", "CompoundBowGreen", "CompoundBowTan",
    "CompoundBowWhite", "CompoundBowBlack", "CompoundBowYellow", "CompoundBowPink",
    "CompoundBowHeavyRed", "CompoundBowHeavyBlue", "CompoundBowHeavyGreen",
    "CompoundBowHeavyTan", "CompoundBowHeavyWhite", "CompoundBowHeavyBlack",
    "CompoundBowHeavyYellow", "CompoundBowHeavyPink",
}

print("The registry exposes the pieces this test and the handlers both depend on:")
for _, field in ipairs({ "BowStrain", "StrainParts", "StrainPartsOffHand" }) do
    if type(RadArchery[field]) ~= "table" then
        fail("RadArchery." .. field, "missing or not a table")
    else
        print(string.format("      %-52s ok", "RadArchery." .. field))
    end
end
for _, field in ipairs({ "StrainOffHandRatio", "StrainArcheryPerLevel", "BowStrainFactorDefault" }) do
    if type(RadArchery[field]) ~= "number" then
        fail("RadArchery." .. field, "missing or not a number")
    else
        print(string.format("      %-52s %s", "RadArchery." .. field, tostring(RadArchery[field])))
    end
end
for _, fn in ipairs({ "strainPerShot", "getBowStrainFactor" }) do
    if type(RadArchery[fn]) ~= "function" then
        fail("RadArchery." .. fn .. "()", "missing or not a function")
    end
end

if failures > 0 then
    print("")
    print(string.format("FAIL %d assertion(s) -- registry contract unmet, later checks skipped", failures))
    os.exit(1)
end

-- The parts this mod strains must be the parts the engine's own firearm branch strains
-- (IsoGameCharacter.java:16998-17002), because we are REPLACING that branch rather than
-- adding beside it: every bow ships StrainModifier = 0 so the engine contributes nothing.
-- Diverging here would not be a rebalance, it would be a bow that strains a different arm
-- than every gun in the game.
print("The strained parts match the engine's firearm branch:")
check("primary parts", table.concat(RadArchery.StrainParts, ","), "Hand_R,ForeArm_R,UpperArm_R")
check("off-hand parts", table.concat(RadArchery.StrainPartsOffHand, ","), "Hand_L,ForeArm_L")
check("off-hand ratio", RadArchery.StrainOffHandRatio, 0.1)

print("Every bow has a strain base, and every strain base is a real bow:")
for _, bow in ipairs(ORDER) do
    if RadArchery.Bows[bow] == nil then
        fail(bow, "in this test's ORDER but not in RadArchery.Bows")
    end
    local base = RadArchery.BowStrain[bow]
    if type(base) ~= "number" then
        fail(bow .. " base", "missing from RadArchery.BowStrain or not a number")
    elseif base <= 0 then
        -- 0 is rejected deliberately: a bow that never strains is indistinguishable from a
        -- bow this table forgot, and the whole feature would be silently off for it.
        fail(bow .. " base", string.format("%s must be > 0", tostring(base)))
    else
        print(string.format("      %-52s %.2f", bow, base))
    end
end
for bow in pairs(RadArchery.BowStrain) do
    if RadArchery.Bows[bow] == nil then
        fail("BowStrain['" .. bow .. "']", "is not a bow in RadArchery.Bows")
    end
    local known = false
    for _, listed in ipairs(ORDER) do
        if listed == bow then known = true end
    end
    if not known then
        fail("bow '" .. bow .. "' is covered", "in BowStrain but not in this test's ORDER")
    end
end

-- The reference character the feature was specified against.
local REF_ARCHERY, REF_STRENGTH = 0, 5

print("No SandboxVars at all -- the factors fall back to 1.0, never to 0:")
SandboxVars = nil
check("bow strain factor", RadArchery.getBowStrainFactor(), RadArchery.BowStrainFactorDefault)
checkNear("CarvedBow strain", RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH),
          RadArchery.BowStrain.CarvedBow, 0.0001)

print("SandboxVars present but no RadArchery table (options dropped by the parser):")
SandboxVars = {}
check("bow strain factor falls back", RadArchery.getBowStrainFactor(), RadArchery.BowStrainFactorDefault)

print("A non-numeric option falls back rather than erroring or comparing wrongly:")
SandboxVars = { RadArchery = { BowStrainFactor = "150" } }
check("string factor -> default", RadArchery.getBowStrainFactor(), RadArchery.BowStrainFactorDefault)

print("Player-set factors are honoured, including zero:")
SandboxVars = { RadArchery = { BowStrainFactor = 0 } }
check("factor 0", RadArchery.getBowStrainFactor(), 0)
check("factor 0 -> no strain", RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH), 0)
SandboxVars = { RadArchery = { BowStrainFactor = 200 } }
checkNear("factor 200 doubles", RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH),
          RadArchery.BowStrain.CarvedBow * 2, 0.0001)

print("Negative factors clamp to 0 rather than reversing the sign:")
-- A negative stiffness would SUBTRACT strain -- addStiffness clamps the part at 0
-- (BodyPart.java:1942-1944), so a hand-edited SandboxVars could otherwise turn the bow into
-- a massage gun that heals fatigue from every other source.
SandboxVars = { RadArchery = { BowStrainFactor = -50 } }
check("factor -50 -> 0", RadArchery.getBowStrainFactor(), 0)
check("factor -50 -> no strain", RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH), 0)

print("Vanilla MuscleStrainFactor is obeyed -- 0 means the player turned strain OFF:")
-- Non-negotiable. Every vanilla strain site is gated on this option being > 0
-- (IsoGameCharacter.java:17057, :17067, :17084 and the firearm branch at :16996), so a mod
-- that ignored it would be the one weapon in the game still straining on a no-strain server.
SandboxVars = { MuscleStrainFactor = 0 }
check("MuscleStrainFactor 0", RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH), 0)
SandboxVars = { MuscleStrainFactor = 2 }
checkNear("MuscleStrainFactor 2 doubles",
          RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH),
          RadArchery.BowStrain.CarvedBow * 2, 0.0001)
SandboxVars = { MuscleStrainFactor = "1" }
checkNear("non-numeric MuscleStrainFactor -> 1.0",
          RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH),
          RadArchery.BowStrain.CarvedBow, 0.0001)

SandboxVars = nil

print("An unknown weapon strains nothing, and neither does a nil one:")
-- The handler gates on RadArchery.Bows before calling this, so reaching here with a
-- non-bow means that gate broke. Returning 0 keeps the failure inert instead of straining
-- the player's arm every time they swing an axe.
check("nil type", RadArchery.strainPerShot(nil, REF_ARCHERY, REF_STRENGTH), 0)
check("unknown type", RadArchery.strainPerShot("Axe", REF_ARCHERY, REF_STRENGTH), 0)

print("Archery reduces strain, monotonically, and never past zero:")
local prev = nil
for level = 0, 10 do
    local strain = RadArchery.strainPerShot("CarvedBow", level, REF_STRENGTH)
    if type(strain) ~= "number" or strain < 0 then
        fail("Archery " .. level, "negative or non-numeric strain")
    elseif prev ~= nil and strain >= prev then
        fail("Archery " .. level, "did not reduce strain below Archery " .. (level - 1))
    else
        print(string.format("      %-52s %.3f", "Archery " .. level .. " strain", strain))
    end
    prev = strain
end
-- The headline of the tuning: ten levels of Archery halve the cost of a shot.
checkNear("Archery 10 is half of Archery 0",
          RadArchery.strainPerShot("CarvedBow", 10, REF_STRENGTH),
          RadArchery.strainPerShot("CarvedBow", 0, REF_STRENGTH) / 2, 0.0001)

print("Strength reduces strain on the engine's own curve, (15 - Strength) / 10:")
for _, case in ipairs({ { 0, 1.5 }, { 5, 1.0 }, { 10, 0.5 } }) do
    local level, factor = case[1], case[2]
    checkNear("Strength " .. level .. " scale",
              RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, level),
              RadArchery.BowStrain.CarvedBow * factor, 0.0001)
end

print("Out-of-range perk levels clamp rather than inverting the formula:")
-- getPerkLevel is trusted to return 0..10, but a debug menu, another mod or a hand-edited
-- save can hand this anything. Strength 20 would make (15 - 20) / 10 NEGATIVE, which is a
-- strain that heals -- the same sign bug the factor clamp above guards.
checkNear("Archery 99 clamps to Archery 10",
          RadArchery.strainPerShot("CarvedBow", 99, REF_STRENGTH),
          RadArchery.strainPerShot("CarvedBow", 10, REF_STRENGTH), 0.0001)
checkNear("Archery -5 clamps to Archery 0",
          RadArchery.strainPerShot("CarvedBow", -5, REF_STRENGTH),
          RadArchery.strainPerShot("CarvedBow", 0, REF_STRENGTH), 0.0001)
checkNear("Strength 99 clamps to Strength 10",
          RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, 99),
          RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, 10), 0.0001)
checkNear("Strength -5 clamps to Strength 0",
          RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, -5),
          RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, 0), 0.0001)

print("Heavier bows cost more per shot -- the ladder rises with draw weight:")
-- This is the inversion the feature exists to fix. Before StrainModifier = 0, strain was
-- driven by the bow's RecoilDelay (IsoGameCharacter.java:16988), which DESCENDS with bow
-- quality on this mod's stat curve (crude 25 -> heavy compound 18) -- so the 2.5 kg heavy
-- compound was the least tiring bow in the mod to shoot. Assert the ladder, not the values.
local LADDER = { "CrudeCarvedBow", "CarvedBow", "FineCarvedBow",
                 "CompoundBowBlack", "CompoundBowHeavyBlack" }
for i = 2, #LADDER do
    local lower, upper = LADDER[i - 1], LADDER[i]
    if RadArchery.BowStrain[upper] <= RadArchery.BowStrain[lower] then
        fail(upper .. " > " .. lower,
             string.format("%.2f is not above %.2f -- the ladder inverts here",
                           RadArchery.BowStrain[upper], RadArchery.BowStrain[lower]))
    else
        print(string.format("      %-52s %.2f > %.2f", upper .. " > " .. lower,
                            RadArchery.BowStrain[upper], RadArchery.BowStrain[lower]))
    end
end

-- Every colour of a tier is mechanically identical -- they differ only by texture -- so a
-- single-colour retune is a bug, not a feature. Same rule BowArcheryScaling follows.
print("Every colour variant of a tier shares one strain base:")
for _, tier in ipairs({
    { "CompoundBow", { "Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink" } },
    { "CompoundBowHeavy", { "Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink" } },
}) do
    local prefix, colours = tier[1], tier[2]
    local want = RadArchery.BowStrain[prefix .. colours[1]]
    local same = true
    for _, colour in ipairs(colours) do
        if RadArchery.BowStrain[prefix .. colour] ~= want then
            fail(prefix .. colour, string.format("base %s differs from %s's %s",
                 tostring(RadArchery.BowStrain[prefix .. colour]), prefix .. colours[1], tostring(want)))
            same = false
        end
    end
    if same then
        print(string.format("      %-52s all %.2f", prefix .. "* (8 colours)", want))
    end
end

-- THE SPEC, in the only unit a player can perceive. Everything above is plumbing; this is
-- the number the feature was asked for. At Archery 0 with Strength 5 the reference bow must
-- take about fifteen sustained shots to raise the Pain moodle.
print("Shots to the Pain moodle at Archery 0 / Strength 5 (the specified figure):")
for _, bow in ipairs({ "CrudeCarvedBow", "CarvedBow", "FineCarvedBow",
                       "CompoundBowBlack", "CompoundBowHeavyBlack" }) do
    local shots = shotsToPainMoodle(RadArchery.strainPerShot(bow, REF_ARCHERY, REF_STRENGTH))
    checkRange(bow .. " shots", shots, 10, 18)
end
checkRange("CarvedBow is the 15-shot reference",
           shotsToPainMoodle(RadArchery.strainPerShot("CarvedBow", REF_ARCHERY, REF_STRENGTH)), 14, 16)

print("The same figure at the corners of the skill and strength range:")
for _, case in ipairs({
    -- archery, strength, lo, hi
    {  0,  0,  8, 12 },   -- weakest possible archer, the harshest corner
    {  0,  5, 14, 16 },   -- the reference character
    { 10,  5, 28, 32 },   -- ten levels of Archery doubles the shots
    { 10, 10, 55, 65 },   -- a maxed archer is not meaningfully limited, by design
}) do
    local archery, strength, lo, hi = case[1], case[2], case[3], case[4]
    checkRange(string.format("Archery %d / Strength %-2d shots", archery, strength),
               shotsToPainMoodle(RadArchery.strainPerShot("CarvedBow", archery, strength)), lo, hi)
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
