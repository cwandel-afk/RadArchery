-- Offline unit test for the aim-hold bow strain curves.
--
--   luajit tools/bow-strain-test.lua
--
-- RESTORED 2026-09-02 by explicit user decision, alongside tools/bow-strain-audit.py, for the
-- draw-impulse/hold-drain retune. The pair was retired on 2026-09-01 when the audit set was cut
-- to core functionality; what changed is that the hold drain trusts a client-reported elapsed
-- time, and RadArchery.strainHoldAmount's clamp is the only thing standing between that and a
-- stiffness value driven NEGATIVE across the network -- addStiffness subtracts a negative delta
-- (BodyPart.java:1942-1944), so an unclamped report heals arm pain on demand. That is not
-- flavour, and it is what earned these two tools their place back.
--
-- Everything here is pure Lua with no engine dependency, and that purity is the point: arm
-- stiffness is invisible until the Pain moodle crosses half a minute later, so a wrong
-- coefficient is indistinguishable from a right one by playing.
--
-- BALANCE NUMBERS ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE -- same rule as
-- tools/bow-reload-test.lua. What IS asserted literally are the CORNERS the feature was
-- specified against (the five seconds-to-Pain figures, and the RadCarvedBow impulse and hold
-- rate), because those are the design rather than an implementation detail.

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
        print(string.format("      %-52s %.4f", label, got))
    end
end

local function checkLess(label, smaller, larger)
    if type(smaller) ~= "number" or type(larger) ~= "number" or not (smaller < larger) then
        print(string.format("  *** %-52s %s is not < %s",
                            label, tostring(smaller), tostring(larger)))
        failures = failures + 1
    else
        print(string.format("      %-52s %.4f < %.4f", label, smaller, larger))
    end
end

-- The reference character the whole design table is quoted at.
local A0, S5 = 0, 5

-- Net seconds of continuous held aim before the Pain moodle reaches level 1, counting the
-- one-off draw impulse already paid and subtracting the engine's own decay. This is the ONLY
-- figure a player can perceive, so it is the calibration reference for the entire feature.
--
-- It is the moment the threshold is CROSSED, not the moment the icon appears. Pain chases its
-- target at (target - current)/500 a tick (BodyDamage.java:2366-2370), which measured 8.9-10.3
-- real seconds of lag in game on 2026-09-03. That is a 500-update time constant, so it stays
-- roughly the same delay for every bow rather than scaling with the rate. Every corner below is
-- therefore a floor; add ~9-10 s before comparing any of them against a stopwatch in a session.
-- Per-part pain modifiers, summed per limb (BodyPartType.java:14-105, painModifier is the 7th
-- constructor argument per :214-231). Primary: hand 0.5 + forearm 0.6 + upper arm 0.6. Off:
-- hand 0.5 + forearm 0.6 -- there is no left upper arm in RadArchery.StrainPartsOffHand.
local PRIMARY_PAIN, OFFHAND_PAIN = 1.7, 1.1

-- BOTH LIMBS COUNT SINCE 2026-09-03. Before the off hand was decay-compensated it sat at zero
-- forever and the primary arm was the whole story, so a single threshold stiffness was enough.
-- Now the off hand accumulates too, at its own slower rate, and the two limbs reach the pain
-- threshold together -- which is why this solves for time rather than for a stiffness.
local function secondsToPain(bow)
    local impulse = RadArchery.strainDrawImpulse(bow, A0, S5)
    local rate    = RadArchery.strainHoldPerSecond(bow, A0, S5)
    local offRate = RadArchery.strainHoldOffHandPerSecond(rate)
        - RadArchery.EngineStiffnessDecayPerSecond

    -- The pain the engine needs, in the same units the modifiers are summed in. The threshold
    -- is quoted against the FULL sum -- primary plus the off hand's share -- which is the 1.81
    -- the registry derives it from, not the primary's 1.70 alone.
    local target = RadArchery.PainMoodleThresholdStiffness
        * (PRIMARY_PAIN + OFFHAND_PAIN * RadArchery.StrainOffHandRatio)

    return (target - PRIMARY_PAIN * impulse
                   - OFFHAND_PAIN * impulse * RadArchery.StrainOffHandRatio)
        / (PRIMARY_PAIN * (rate - RadArchery.EngineStiffnessDecayPerSecond)
           + OFFHAND_PAIN * offRate)
end

print("corners -- the figures the feature was specified against")
checkNear("RadCarvedBow draw impulse, Archery 0, Strength 5",
          RadArchery.strainDrawImpulse("RadCarvedBow", A0, S5), 0.60, 0.01)
checkNear("RadCarvedBow hold rate per second, Archery 0, Strength 5",
          RadArchery.strainHoldPerSecond("RadCarvedBow", A0, S5), 4.626, 0.01)
checkNear("RadCarvedBow seconds of held aim to the Pain moodle",
          secondsToPain("RadCarvedBow"), 4.14, 0.2)

print("\nall five corners of the design table -- seconds of held aim to Pain")
checkNear("RadCrudeCarvedBow", secondsToPain("RadCrudeCarvedBow"), 4.71, 0.5)
checkNear("RadCarvedBow", secondsToPain("RadCarvedBow"), 4.14, 0.5)
checkNear("RadFineCarvedBow", secondsToPain("RadFineCarvedBow"), 3.98, 0.5)
checkNear("RadCompoundBowBlack", secondsToPain("RadCompoundBowBlack"), 12.39, 0.5)
checkNear("RadHeavyCompoundBowBlack", secondsToPain("RadHeavyCompoundBowBlack"), 10.80, 0.5)

-- The impulse carries no let-off -- the cams only take the weight once the draw is complete --
-- so unlike the hold rate it must climb end to end across the whole five-family ladder.
print("")
print("the off hand tracks the primary at exactly StrainOffHandRatio, and never leads it")
-- TWO DEFECTS LIVED HERE, so this sweeps every corner rather than spot-checking the reference
-- character. First a raw 0.1 share sat UNDER the engine decay and the off hand gained nothing
-- at all, through every hold ever tested. Then compensating it against the GROSS rate
-- overshot: below about 0.107/s a tenth of the gross beats the primary's whole net, and the
-- console caught the left arm on 18.09 stiffness while the drawing arm was still on 11.64.
--
-- The invariant that catches both: wherever the primary gains, the off hand gains exactly a
-- tenth as fast; where the primary is dead the off hand is dead too, never climbing past it.
local worstErr, worstLabel, ledCount = 0, "every corner exact", 0
for bow in pairs(RadArchery.BowStrain) do
    for archery = 0, 10 do
        for strength = 1, 15 do
            local rate = RadArchery.strainHoldPerSecond(bow, archery, strength)
            local mainNet = rate - RadArchery.EngineStiffnessDecayPerSecond
            local offNet = RadArchery.strainHoldOffHandPerSecond(rate)
                - RadArchery.EngineStiffnessDecayPerSecond
            if offNet > math.max(mainNet, 0) + 1e-9 then ledCount = ledCount + 1 end
            if mainNet > 0 then
                local err = math.abs(offNet / mainNet - RadArchery.StrainOffHandRatio)
                if err > worstErr then
                    worstErr = err
                    worstLabel = string.format("%s at Archery %d, Strength %d", bow, archery, strength)
                end
            end
        end
    end
end
checkNear("worst off-hand ratio error across the roster -- " .. worstLabel,
          worstErr, 0, 1e-9)
checkNear("corners where the off hand out-strains the drawing arm", ledCount, 0, 0)


print("\nthe draw impulse is monotonic across the full ladder -- no let-off applies")
local LADDER = { "RadCrudeCarvedBow", "RadCarvedBow", "RadFineCarvedBow",
                 "RadCompoundBowBlack", "RadHeavyCompoundBowBlack" }
for i = 2, #LADDER do
    checkLess(LADDER[i - 1] .. " < " .. LADDER[i],
              RadArchery.strainDrawImpulse(LADDER[i - 1], A0, S5),
              RadArchery.strainDrawImpulse(LADDER[i], A0, S5))
end

print("\nthe hold rate is monotonic WITHIN each family, separately -- not as one chain")
checkLess("RadCrudeCarvedBow < RadCarvedBow",
          RadArchery.strainHoldPerSecond("RadCrudeCarvedBow", A0, S5),
          RadArchery.strainHoldPerSecond("RadCarvedBow", A0, S5))
checkLess("RadCarvedBow < RadFineCarvedBow",
          RadArchery.strainHoldPerSecond("RadCarvedBow", A0, S5),
          RadArchery.strainHoldPerSecond("RadFineCarvedBow", A0, S5))
checkLess("RadCompoundBowBlack < RadHeavyCompoundBowBlack",
          RadArchery.strainHoldPerSecond("RadCompoundBowBlack", A0, S5),
          RadArchery.strainHoldPerSecond("RadHeavyCompoundBowBlack", A0, S5))

-- ASSERTED ON PURPOSE, NOT MERELY TOLERATED. A compound is the bow you can afford to wait
-- with; that is the whole feature. A future reader who "fixes" the hold rate into full
-- monotonicity against draw weight has removed the design, and this line is what tells them.
print("\nthe let-off inversion -- the compound is the bow you can wait with")
checkLess("RadCompoundBowBlack hold < RadFineCarvedBow hold",
          RadArchery.strainHoldPerSecond("RadCompoundBowBlack", A0, S5),
          RadArchery.strainHoldPerSecond("RadFineCarvedBow", A0, S5))

print("\nthe let-off ratio lands exactly on StrainCompoundLetOff, and only on compounds")
for bow, base in pairs(RadArchery.BowStrain) do
    local ratio = RadArchery.strainHoldPerSecond(bow, A0, S5)
        / (base * RadArchery.StrainHoldScale)
    local isCompound = bow:find("CompoundBow", 1, true) == 1
    checkNear(bow .. " let-off ratio",
              ratio, isCompound and RadArchery.StrainCompoundLetOff or 1.0, 0.001)
end

print("\nskill and strength curves -- both costs fall with Archery, rise as Strength drops")
for level = 1, 10 do
    checkLess("impulse falls, Archery " .. level .. " < " .. (level - 1),
              RadArchery.strainDrawImpulse("RadCarvedBow", level, S5),
              RadArchery.strainDrawImpulse("RadCarvedBow", level - 1, S5))
    checkLess("hold falls, Archery " .. level .. " < " .. (level - 1),
              RadArchery.strainHoldPerSecond("RadCarvedBow", level, S5),
              RadArchery.strainHoldPerSecond("RadCarvedBow", level - 1, S5))
end
for level = 9, 0, -1 do
    checkLess("impulse rises, Strength " .. (level + 1) .. " < " .. level,
              RadArchery.strainDrawImpulse("RadCarvedBow", A0, level + 1),
              RadArchery.strainDrawImpulse("RadCarvedBow", A0, level))
    checkLess("hold rises, Strength " .. (level + 1) .. " < " .. level,
              RadArchery.strainHoldPerSecond("RadCarvedBow", A0, level + 1),
              RadArchery.strainHoldPerSecond("RadCarvedBow", A0, level))
end

-- A Strength above 10 makes (15 - Strength)/10 negative, which is the healing-strain sign bug
-- the getBowStrainFactor clamp also guards. The debug menu and a hand-edited save both produce
-- one, so the clamp is load-bearing rather than defensive noise.
print("\nperk levels are clamped at both ends")
check("Archery 99 == Archery 10 (impulse)",
      RadArchery.strainDrawImpulse("RadCarvedBow", 99, S5),
      RadArchery.strainDrawImpulse("RadCarvedBow", 10, S5))
check("Archery -5 == Archery 0 (impulse)",
      RadArchery.strainDrawImpulse("RadCarvedBow", -5, S5),
      RadArchery.strainDrawImpulse("RadCarvedBow", 0, S5))
check("Strength 99 == Strength 10 (hold)",
      RadArchery.strainHoldPerSecond("RadCarvedBow", A0, 99),
      RadArchery.strainHoldPerSecond("RadCarvedBow", A0, 10))
check("Strength -5 == Strength 0 (hold)",
      RadArchery.strainHoldPerSecond("RadCarvedBow", A0, -5),
      RadArchery.strainHoldPerSecond("RadCarvedBow", A0, 0))

-- OnPlayerUpdate fires once per RENDER FRAME (IsoPlayer.java:2312), so the per-frame amount is
-- scaled by GameTime.getMultiplier() rather than counted. A zero or garbage multiplier must
-- yield exactly 0 -- never a negative or a NaN, either of which would flow into addStiffness.
print("\nstrainHoldFrameAmount -- framerate scaling, and inert on garbage")
checkNear("one second's worth of multiplier sums to the per-second rate",
          RadArchery.strainHoldFrameAmount(0.846, RadArchery.StrainMultiplierPerSecond),
          0.846, 0.0001)
check("nil rate is inert", RadArchery.strainHoldFrameAmount(nil, 48), 0)
check("nil multiplier is inert", RadArchery.strainHoldFrameAmount(0.846, nil), 0)
check("zero rate is inert", RadArchery.strainHoldFrameAmount(0, 48), 0)
check("zero multiplier is inert", RadArchery.strainHoldFrameAmount(0.846, 0), 0)
check("negative rate is inert", RadArchery.strainHoldFrameAmount(-1, 48), 0)
check("negative multiplier is inert", RadArchery.strainHoldFrameAmount(0.846, -48), 0)
check("string rate is inert", RadArchery.strainHoldFrameAmount("0.846", 48), 0)

-- THE CHECK THAT WOULD HAVE CAUGHT THE EXPLOIT. A dedicated server never runs lua/client
-- (GameServer.java:1453), so it cannot observe aiming and must trust a reported elapsed time.
-- A negative report makes the amount negative, addStiffness SUBTRACTS it
-- (BodyPart.java:1942-1944), and the archer grinds arm-pain relief faster than rest.
print("\nstrainHoldAmount -- the elapsed-ms clamp, both ends")
check("a negative elapsed time yields exactly 0, never a heal",
      RadArchery.strainHoldAmount("RadCarvedBow", A0, S5, -500), 0)
check("a zero elapsed time yields exactly 0",
      RadArchery.strainHoldAmount("RadCarvedBow", A0, S5, 0), 0)
check("a nil elapsed time yields exactly 0",
      RadArchery.strainHoldAmount("RadCarvedBow", A0, S5, nil), 0)
check("a string elapsed time yields exactly 0",
      RadArchery.strainHoldAmount("RadCarvedBow", A0, S5, "9999"), 0)
check("an over-report is clamped to StrainHoldMaxReportMs, not passed through",
      RadArchery.strainHoldAmount("RadCarvedBow", A0, S5, 999999),
      RadArchery.strainHoldAmount("RadCarvedBow", A0, S5, RadArchery.StrainHoldMaxReportMs))
checkNear("a one-second report equals the per-second rate",
          RadArchery.strainHoldAmount("RadCarvedBow", A0, S5, 1000),
          RadArchery.strainHoldPerSecond("RadCarvedBow", A0, S5), 0.0001)

-- The handlers gate on RadArchery.Bows before calling, so arriving here with anything else
-- means that gate broke. An inert 0 is a far better failure than straining an arm on an axe.
print("\nan unknown bow is inert, not an error")
check("strainDrawImpulse(nil)", RadArchery.strainDrawImpulse(nil, A0, S5), 0)
check("strainDrawImpulse NotABow", RadArchery.strainDrawImpulse("NotABow", A0, S5), 0)
check("strainHoldPerSecond(nil)", RadArchery.strainHoldPerSecond(nil, A0, S5), 0)
check("strainHoldPerSecond NotABow", RadArchery.strainHoldPerSecond("NotABow", A0, S5), 0)
check("strainHoldAmount NotABow, 1000",
      RadArchery.strainHoldAmount("NotABow", A0, S5, 1000), 0)
check("strainBowFamily(nil)", RadArchery.strainBowFamily(nil), nil)
check("strainBowFamily NotABow", RadArchery.strainBowFamily("NotABow"), nil)

-- "RadHeavyCompoundBowRed" also has "CompoundBow" as a prefix, so this loop is what proves the
-- longest-first stem ordering survived an edit -- a short-stem-first scan files every heavy
-- compound under the light tier and only its let-off MAGNITUDE would be wrong, silently.
print("\nstrainBowFamily resolves every roster key, and the let-off set matches")
local roster = 0
for bow in pairs(RadArchery.BowStrain) do
    roster = roster + 1
    local family = RadArchery.strainBowFamily(bow)
    local isCompound = bow:find("CompoundBow", 1, true) == 1
    check(bow .. " let-off " .. tostring(isCompound),
          RadArchery.StrainLetOffFamilies[family] == true, isCompound)
    if isCompound then
        local heavy = bow:find("CompoundBowHeavy", 1, true) == 1
        check(bow .. " family stem", family, heavy and "CompoundBowHeavy" or "CompoundBow")
    end
end
check("every bow on the roster was resolved", roster, 21)

print("")
if failures > 0 then
    print(string.format("FAIL %d check(s)", failures))
    os.exit(1)
end
print("OK")
