-- Offline unit test for RadArchery.tierByMin/tierByMax and every concrete band table's
-- boundary values.
--
--   luajit tools/handbook-tier-test.lua
--
-- The tier bands are the one new number this feature introduces. A wrong boundary silently
-- reclassifies a bow or arrow with no error and no way to notice by playing -- exactly this
-- codebase's worst failure mode -- so every band edge is asserted here rather than trusted
-- by eye.
--
-- The real shared file is loaded, not a copy, so these assertions exercise the bands that
-- actually ship. The two roster counts at the end describe the REGISTRY: if one ever fails
-- because a bow or arrow was added, fix the expected number here, never the registry.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryHandbookData"

local failures = 0
local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-56s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-56s ok", label))
    end
end

print("tierByMin generic:")
local bands = { { min = 10, label = "High" }, { min = 5, label = "Mid" }, { min = 0, label = "Low" } }
check("above top band", RadArchery.tierByMin(999, bands), "High")
check("exactly on a threshold", RadArchery.tierByMin(5, bands), "Mid")
check("just under a threshold", RadArchery.tierByMin(4.999, bands), "Low")
check("non-number", RadArchery.tierByMin("x", bands), nil)

print("tierByMax generic:")
local maxBands = { { max = 5, label = "Fast" }, { max = 10, label = "Slow" } }
check("below first max", RadArchery.tierByMax(3, maxBands), "Fast")
check("exactly on a threshold", RadArchery.tierByMax(5, maxBands), "Fast")
check("between thresholds", RadArchery.tierByMax(7, maxBands), "Slow")
check("above every max", RadArchery.tierByMax(999, maxBands), "Slow")
check("non-number", RadArchery.tierByMax("x", maxBands), nil)

-- Every concrete band table: one check straddling each internal boundary, so a future retune
-- that moves a threshold has to touch this test deliberately rather than by accident.
local function checkStraddle(name, tiers, byMax)
    local fn = byMax and RadArchery.tierByMax or RadArchery.tierByMin
    for i = 1, #tiers - 1 do
        local hi, lo = tiers[i], tiers[i + 1]
        local edge = byMax and hi.max or hi.min
        check(name .. " boundary " .. i .. " (on)", fn(edge, tiers), hi.label)
        local off = byMax and (edge + 0.001) or (edge - 0.001)
        check(name .. " boundary " .. i .. " (just past)", fn(off, tiers), lo.label)
    end
end

print("Concrete bow bands:")
checkStraddle("BowDamage", RadArchery.HandbookBowDamageTiers)
checkStraddle("BowHitChance", RadArchery.HandbookBowHitChanceTiers)
checkStraddle("BowCrit", RadArchery.HandbookBowCritTiers)
checkStraddle("BowRange", RadArchery.HandbookBowRangeTiers)
checkStraddle("BowCondition", RadArchery.HandbookBowConditionTiers)
checkStraddle("BowStrain", RadArchery.HandbookBowStrainTiers)
checkStraddle("BowNockSpeed", RadArchery.HandbookBowNockSpeedTiers, true)

print("Concrete arrow bands:")
checkStraddle("ArrowDamage", RadArchery.HandbookArrowDamageTiers)
checkStraddle("ArrowCrit", RadArchery.HandbookArrowCritTiers)
checkStraddle("ArrowRange", RadArchery.HandbookArrowRangeTiers)
checkStraddle("ArrowRecover", RadArchery.HandbookArrowRecoverTiers)
checkStraddle("ArrowHitBonus", RadArchery.HandbookArrowHitBonusTiers)

print("Roster tables cover the current registry (bows/arrows only -- the other five have")
print("no Lua roster to cross-check against, which is the whole reason they are hand-authored):")
local bowCount, arrowCount = 0, 0
for _ in pairs(RadArchery.Bows) do bowCount = bowCount + 1 end
for _ in pairs(RadArchery.BowArrows) do arrowCount = arrowCount + 1 end
check("RadArchery.Bows has 8 entries", bowCount, 8)
check("RadArchery.BowArrows has 11 entries", arrowCount, 11)
local crossbowCount, boltCount = 0, 0
for _ in pairs(RadArchery.Crossbows) do crossbowCount = crossbowCount + 1 end
for _ in pairs(RadArchery.CrossbowBolts) do boltCount = boltCount + 1 end
check("RadArchery.Crossbows has 1 entry", crossbowCount, 1)
check("RadArchery.CrossbowBolts has 11 entries", boltCount, 11)
-- The slingshot is a separate family: it must never inflate the Bows count above.
local slingshotCount = 0
for _ in pairs(RadArchery.Slingshots) do slingshotCount = slingshotCount + 1 end
check("RadArchery.Slingshots has 1 entry", slingshotCount, 1)

print("handbookPageForItem:")
check("a bow", RadArchery.handbookPageForItem("Base.RadCrudeCarvedBow"), "bows")
check("an arrow", RadArchery.handbookPageForItem("Base.RadCarvedArrow"), "arrows")
check("a quiver", RadArchery.handbookPageForItem("Base.RadLeatherQuiver"), "quiver")
check("an arrowhead", RadArchery.handbookPageForItem("Base.RadStoneArrowhead"), "arrowheadsShafts")
check("a shaft", RadArchery.handbookPageForItem("Base.RadArrowShaft"), "arrowheadsShafts")
check("a pack", RadArchery.handbookPageForItem("Base.RadPinpointCarbonArrowPack"), "arrowheadsShafts")
check("a book", RadArchery.handbookPageForItem("Base.RadBookFletching3"), "skillBooksMagazines")
check("a magazine", RadArchery.handbookPageForItem("Base.RadMagazineBowyerSkipShaft"),
    "skillBooksMagazines")
check("the third magazine", RadArchery.handbookPageForItem("Base.RadMagazineBowyerSpecialArrows"),
    "skillBooksMagazines")
check("the Firecracker Arrow", RadArchery.handbookPageForItem("Base.RadFirecrackerArrow"), "arrows")
check("the crossbow", RadArchery.handbookPageForItem("Base.RadCrossbow"), "crossbow")
check("a bolt", RadArchery.handbookPageForItem("Base.RadFletchedBolt"), "crossbow")
check("a tipped bolt", RadArchery.handbookPageForItem("Base.RadBodkinBolt"), "crossbow")
check("a Broken bolt resolves as a Broken arrow does",
      RadArchery.handbookPageForItem("Base.RadBrokenFletchedBolt"),
      RadArchery.handbookPageForItem("Base.RadBrokenFletchedArrow"))
check("an arrow still opens the Arrows page",
      RadArchery.handbookPageForItem("Base.RadFletchedArrow"), "arrows")
check("the slingshot", RadArchery.handbookPageForItem("Base.RadSlingshot"), "slingshot")
check("the marble", RadArchery.handbookPageForItem("Base.RadMarble"), "slingshot")
check("the marble pouch", RadArchery.handbookPageForItem("Base.RadMarblePouch"), "slingshot")
check("the display marble opens nothing", RadArchery.handbookPageForItem("Base.RadNockedMarble"), nil)
check("the marble registrar opens nothing", RadArchery.handbookPageForItem("Base.RadTracerMarble"),
    nil)
check("the shotgun primer", RadArchery.handbookPageForItem("Base.RadShotgunPrimer"), "slingshot")
check("the primer pack", RadArchery.handbookPageForItem("Base.RadShotgunPrimerPack"), "slingshot")
check("the bang profile opens nothing", RadArchery.handbookPageForItem("Base.RadPrimerBang"), nil)
check("the steel ball bearing", RadArchery.handbookPageForItem("Base.RadBallBearing"), "slingshot")
check("the bearing pack", RadArchery.handbookPageForItem("Base.RadBallBearingPack"), "slingshot")
check("the slingshot rock", RadArchery.handbookPageForItem("Base.RadSlingshotRock"), "slingshot")
check("the bearing registrar opens nothing",
    RadArchery.handbookPageForItem("Base.RadTracerBallBearing"), nil)
check("the rock registrar opens nothing",
    RadArchery.handbookPageForItem("Base.RadTracerSlingshotRock"), nil)
check("the primer registrar opens nothing",
    RadArchery.handbookPageForItem("Base.RadTracerShotgunPrimer"), nil)
check("a bow still opens the Bows page", RadArchery.handbookPageForItem("Base.RadHornBow"), "bows")
check("the crossbow still opens its page", RadArchery.handbookPageForItem("Base.RadCrossbow"),
    "crossbow")
check("not ours", RadArchery.handbookPageForItem("Base.Axe"), nil)
check("non-string", RadArchery.handbookPageForItem(nil), nil)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
