-- Offline unit test for the bow damage model's shots-to-kill formula.
--
--   luajit tools/bow-balance-test.lua
--
-- RadArchery.shotsToKill and its two helpers are pure Lua -- numbers in, numbers out, no
-- engine objects -- so the whole balance curve is checkable without launching the game.
-- That purity is the point: a bow that kills in 3 shots instead of 1 plays identically to
-- the eye for the first few zombies, and a wrong multiplier is invisible by playing.
--
-- THE x100 SCALE CONVENTION IS THE EASY THING TO GET WRONG. Bow scripts are on a x100 scale
-- versus the design sheet (vanilla Pistol2 ships 0.9/1.2 for a sheet 90/120), and
-- expectedDamagePerShot does that conversion itself. Feeding it a pre-multiplied value gives
-- a shots-to-kill count 100x out -- ~4006 shots for a crude bow, which is absurd rather than
-- subtly wrong, which is the only reason it is catchable at all. See bow-damage-model.md.
--
-- THE BOW ROLL IS READ OUT OF THE REAL SCRIPT FILES, never re-typed here, following the same
-- rule recover-chance-test.lua follows for ARCHERY_XP_PER_HIT: a third copy of a balance
-- number is not a third opinion, it is one more thing to forget when the tier is retuned.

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

local function checkNear(label, got, want)
    if type(got) ~= "number" or type(want) ~= "number" or math.abs(got - want) > 1e-9 then
        print(string.format("  *** %-46s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-46s %.4f", label, got))
    end
end

local function fail(label, why)
    print(string.format("  *** %-46s %s", label, why))
    failures = failures + 1
end

-- Item id -> script filename. Filenames follow the Class_Identity_Variant convention and
-- deliberately no longer match the ids, so this cannot be a concat. See models-and-icons.md.
local BOW_FILE = {
    RadCarvedBow              = "Bow_Carved.txt",
    RadCrudeCarvedBow         = "Bow_Carved_Crude.txt",
    RadFineCarvedBow          = "Bow_Carved_Fine.txt",
    RadCompoundBow            = "Bow_Compound.txt",
    RadHeavyCompoundBow       = "Bow_Compound_Heavy.txt",
    RadHornBow             = "Bow_Horn.txt",
    RadRecurveBow          = "Bow_Recurve.txt",
    RadManufacturedRecurveBow = "Bow_ManufacturedRecurve.txt",
}

-- Takes an item id, not a filename -- an unmapped id reads as "not found" and fails loudly.
local function readBowDamage(bowId)
    local bowFile = BOW_FILE[bowId]
    if bowFile == nil then return nil, nil end
    local f = io.open(here .. "/../42/media/scripts/bows/" .. bowFile, "r")
    if f == nil then return nil, nil end
    local text = f:read("*a")
    f:close()
    local min = tonumber(text:match("MinDamage%s*=%s*([%d%.]+)"))
    local max = tonumber(text:match("MaxDamage%s*=%s*([%d%.]+)"))
    return min, max
end

local HP = 150

print("Corner 1 -- Crude Carved Bow + Fletched arrow, Archery 0:")
local min, max = readBowDamage("RadCrudeCarvedBow")
local scaling = RadArchery.BowArcheryScaling.RadCrudeCarvedBow
local fine = RadArchery.BowArrows.fletched
if min == nil or max == nil then
    fail("Bow_Carved_Crude.txt Min/MaxDamage", "not found -- the corners cannot run")
elseif scaling == nil or fine == nil then
    fail("RadCrudeCarvedBow scaling / fine arrow", "missing from the registry")
else
    checkNear("Crude Carved + Fletched, Archery 0, HP 150",
        RadArchery.shotsToKill(min, max, scaling.crit, 0, fine.damageMulti, fine.critMulti, HP),
        150 / (40 * 0.4 * 0.45 * (1 + 0.04 * (2.0 - 1))))
end

print("Corner 2 -- Heavy Compound + Carbon arrow, Archery 10:")
local hmin, hmax = readBowDamage("RadHeavyCompoundBow")
local hscaling = RadArchery.BowArcheryScaling.RadHeavyCompoundBow
local hunting = RadArchery.BowArrows.pinpointCarbon
if hmin == nil or hmax == nil then
    fail("Bow_Compound_Heavy.txt Min/MaxDamage", "not found -- the corner cannot run")
elseif hscaling == nil or hunting == nil then
    fail("RadHeavyCompoundBow scaling / hunting arrow", "missing from the registry")
else
    checkNear("Heavy Compound + Carbon, Archery 10, HP 150",
        RadArchery.shotsToKill(hmin, hmax, hscaling.crit, 10,
                               hunting.damageMulti, hunting.critMulti, HP),
        150 / (120 * 2.0 * 0.45 * (1 + 0.46 * (2.6 - 1))))
end

print("A rising arrow tier means falling shots, same bow, same level:")
if min ~= nil and scaling ~= nil then
    local order = { "fletched", "metalTipped", "stoneTipped", "bodkin", "broadhead" }
    local prevShots = nil
    for _, key in ipairs(order) do
        local a = RadArchery.BowArrows[key]
        if a == nil then
            fail("BowArrows." .. key, "MISSING -- the ordering cannot be checked")
        else
            local shots = RadArchery.shotsToKill(min, max, scaling.crit, 0,
                                                 a.damageMulti, a.critMulti, HP)
            if prevShots ~= nil and shots >= prevShots then
                fail(key .. " fewer shots than the previous tier",
                     string.format("%.2f is not < previous %.2f", shots, prevShots))
            else
                print(string.format("      %-46s %.4f", key .. " shots to kill", shots))
            end
            prevShots = shots
        end
    end

    checkNear("broadhead and hunting are equal (post-nerf tie)",
        RadArchery.shotsToKill(min, max, scaling.crit, 0,
            RadArchery.BowArrows.broadhead.damageMulti, RadArchery.BowArrows.broadhead.critMulti, HP),
        RadArchery.shotsToKill(min, max, scaling.crit, 0,
            RadArchery.BowArrows.pinpointCarbon.damageMulti, RadArchery.BowArrows.pinpointCarbon.critMulti, HP))

    local mfdOrder = { "pinpointCarbon", "bulletPointCarbon", "broadheadCarbon" }
    local prevMfdShots = nil
    for _, key in ipairs(mfdOrder) do
        local a = RadArchery.BowArrows[key]
        if a == nil then
            fail("BowArrows." .. key, "MISSING -- the MFD ordering cannot be checked")
        else
            local shots = RadArchery.shotsToKill(min, max, scaling.crit, 0,
                                                 a.damageMulti, a.critMulti, HP)
            if prevMfdShots ~= nil and shots >= prevMfdShots then
                fail(key .. " fewer shots than the previous MFD tier",
                     string.format("%.2f is not < previous %.2f", shots, prevMfdShots))
            else
                print(string.format("      %-46s %.4f", key .. " shots to kill", shots))
            end
            prevMfdShots = shots
        end
    end

    checkNear("stone and bone are equal (shared tier)",
        RadArchery.shotsToKill(min, max, scaling.crit, 0,
            RadArchery.BowArrows.stoneTipped.damageMulti, RadArchery.BowArrows.stoneTipped.critMulti, HP),
        RadArchery.shotsToKill(min, max, scaling.crit, 0,
            RadArchery.BowArrows.boneTipped.damageMulti, RadArchery.BowArrows.boneTipped.critMulti, HP))

    -- The Firecracker Arrow hits as a plain Fletched Arrow, by the user's decision -- the noise is
    -- the payoff, not the damage. A deliberate tie on all four multipliers, so retuning one alone fails.
    local fc, fl = RadArchery.BowArrows.firecracker, RadArchery.BowArrows.fletched
    for _, field in ipairs({ "damageMulti", "critMulti", "rangeMulti", "hitBonus" }) do
        check("firecracker " .. field .. " ties fletched", fc and fc[field], fl[field])
    end
end

print("A rising CRAFTABLE bow tier means falling shots, same arrow, same level:")
do
    local bowOrder = { "RadCrudeCarvedBow", "RadCarvedBow", "RadFineCarvedBow", "RadRecurveBow", "RadHornBow" }
    local fine = RadArchery.BowArrows.fletched
    local prevShots = nil
    for _, bowName in ipairs(bowOrder) do
        local bmin, bmax = readBowDamage(bowName)
        local bscaling = RadArchery.BowArcheryScaling[bowName]
        if bmin == nil or bmax == nil then
            fail((BOW_FILE[bowName] or bowName) .. " Min/MaxDamage", "not found -- the bow ladder cannot be checked")
        elseif bscaling == nil then
            fail(bowName .. " scaling", "missing from the registry")
        else
            local shots = RadArchery.shotsToKill(bmin, bmax, bscaling.crit, 0,
                                                 fine.damageMulti, fine.critMulti, HP)
            if prevShots ~= nil and shots >= prevShots then
                fail(bowName .. " fewer shots than the previous bow tier",
                     string.format("%.2f is not < previous %.2f", shots, prevShots))
            else
                print(string.format("      %-46s %.4f", bowName .. " shots to kill", shots))
            end
            prevShots = shots
        end
    end

    checkNear("RadHornBow ties RadCompoundBow (deliberate tie, bow-damage-model.md)",
        (function()
            local hmin, hmax = readBowDamage("RadHornBow")
            local hscaling = RadArchery.BowArcheryScaling.RadHornBow
            return RadArchery.shotsToKill(hmin, hmax, hscaling.crit, 0,
                                          fine.damageMulti, fine.critMulti, HP)
        end)(),
        (function()
            local cmin, cmax = readBowDamage("RadCompoundBow")
            local cscaling = RadArchery.BowArcheryScaling.RadCompoundBow
            return RadArchery.shotsToKill(cmin, cmax, cscaling.crit, 0,
                                          fine.damageMulti, fine.critMulti, HP)
        end)())
end

print("The manufactured recurve sits between the crafted Recurve and Horn:")
do
    local fine = RadArchery.BowArrows.fletched
    local M, R, H, C = "RadManufacturedRecurveBow", "RadRecurveBow", "RadHornBow", "RadCompoundBow"
    local mmin, mmax = readBowDamage(M)
    local hmin, hmax = readBowDamage(H)
    local rmin, rmax = readBowDamage(R)
    local ms, rs, hs, cs = RadArchery.BowArcheryScaling[M], RadArchery.BowArcheryScaling[R],
                           RadArchery.BowArcheryScaling[H], RadArchery.BowArcheryScaling[C]
    if mmin == nil or mmax == nil or hmin == nil or rmin == nil then
        fail("Manufactured / Horn / Recurve Min/MaxDamage", "not found -- the block cannot run")
    elseif ms == nil or rs == nil or hs == nil or cs == nil then
        fail("Manufactured / Recurve / Horn / Compound scaling", "missing from the registry")
    else
        -- (a) the damage roll ties Horn exactly; everything else separates them.
        check("manufactured MinDamage ties Horn", mmin, hmin)
        check("manufactured MaxDamage ties Horn", mmax, hmax)

        -- (b) shots-to-kill strictly between: the crit step (15 vs 16) is all that parts it from Horn.
        local mShots = RadArchery.shotsToKill(mmin, mmax, ms.crit, 0, fine.damageMulti, fine.critMulti, HP)
        local rShots = RadArchery.shotsToKill(rmin, rmax, rs.crit, 0, fine.damageMulti, fine.critMulti, HP)
        local hShots = RadArchery.shotsToKill(hmin, hmax, hs.crit, 0, fine.damageMulti, fine.critMulti, HP)
        if rShots > mShots and mShots > hShots then
            print(string.format("      %-46s %.4f", "manufactured shots, Recurve > it > Horn", mShots))
        else
            fail("manufactured shots between Recurve and Horn",
                 string.format("want %.3f > %.3f > %.3f", rShots, mShots, hShots))
        end

        -- (c) and (d): every other number strictly between the crafted Recurve and the light compound.
        local between = {
            { "maxRange",  ms.maxRange,  rs.maxRange,  cs.maxRange },
            { "hitChance", ms.hitChance, rs.hitChance, cs.hitChance },
            { "crit",      ms.crit,      rs.crit,      cs.crit },
            { "BowNockMs", RadArchery.BowNockMs[M], RadArchery.BowNockMs[R], RadArchery.BowNockMs[C] },
            { "BowStrain", RadArchery.BowStrain[M], RadArchery.BowStrain[R], RadArchery.BowStrain[C] },
        }
        for _, row in ipairs(between) do
            local name, mv, lo, hi = row[1], row[2], row[3], row[4]
            if type(mv) == "number" and type(lo) == "number" and type(hi) == "number"
                    and lo < mv and mv < hi then
                print(string.format("      %-46s %s", "manufactured " .. name .. " between Recurve, Compound", tostring(mv)))
            else
                fail("manufactured " .. name .. " between Recurve, Compound",
                     string.format("want %s < %s < %s", tostring(lo), tostring(mv), tostring(hi)))
            end
        end

        -- (e) a recurve has no let-off; a stem leaking into the compound set would cut its drain x0.30.
        check("manufactured has no strain let-off",
              RadArchery.StrainLetOffFamilies[RadArchery.strainBowFamily(M) or ""], nil)
    end
end

print("The engine's 2.0 crit floor, tested on the function rather than on today's data:")
checkNear("expectedCritFactor floors a sub-2.0 multiplier at 2.0",
    RadArchery.expectedCritFactor(20, 0, 1.5),
    RadArchery.expectedCritFactor(20, 0, 2.0))

print("Every shipped arrow respects the floor the formula relies on:")
for key, entry in pairs(RadArchery.BowArrows) do
    if type(entry.critMulti) ~= "number" then
        fail(key .. " critMulti", "missing or not a number: " .. tostring(entry.critMulti))
    elseif entry.critMulti < 2.0 then
        fail(key .. " critMulti",
             string.format("%.2f is below the engine's 2.0 floor", entry.critMulti))
    end
end

-- CROSSBOW (2026-10-18-crossbow-plan.md). Its stats COPY vanilla MSR7T_Rifle (weapon.txt:19566),
-- so the literal table below is the vanilla rifle's, not a third copy of a balance number of ours.
local MSR7T = {
    MinDamage = 1.2, MaxDamage = 2.0, CriticalChance = 35, CritDmgMultiplier = 4.0,
    HitChance = 50, MaxRange = 40, MinRange = 0.61, RecoilDelay = 21,
    AimingPerkCritModifier = 6, AimingPerkHitChanceModifier = 4,
    AimingPerkMinAngleModifier = 0.01, AimingPerkRangeModifier = 0,
    MinSightRange = 2, MaxSightRange = 10.0,
}

local function readCrossbowScript()
    local f = io.open(here .. "/../42/media/scripts/crossbows/Crossbow_Standard.txt", "r")
    if f == nil then return nil end
    local text = f:read("*a")
    f:close()
    local fields = {}
    for name in pairs(MSR7T) do
        fields[name] = tonumber(text:match("\n%s*" .. name .. "%s*=%s*([%-%d%.]+)"))
    end
    fields.StrainModifier = tonumber(text:match("\n%s*StrainModifier%s*=%s*([%-%d%.]+)"))
    return fields
end

print("Crossbow -- the script copies the MSR7T, and m = 1.0 kills exactly as the rifle does:")
local xb = readCrossbowScript()
if xb == nil then
    fail("Crossbow_Standard.txt", "not found -- the crossbow block cannot run")
else
    local names = {}
    for name in pairs(MSR7T) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        checkNear("script " .. name .. " = MSR7T", xb[name], MSR7T[name])
    end
    check("script StrainModifier = 0 (the cock is the strain)", xb.StrainModifier, 0)
    checkNear("CrossbowRange.RadCrossbow = script MaxRange",
              RadArchery.CrossbowRange.RadCrossbow, xb.MaxRange)
    checkNear("CrossbowSight.RadCrossbow.min = script",
              RadArchery.CrossbowSight.RadCrossbow.min, xb.MinSightRange)
    checkNear("CrossbowSight.RadCrossbow.max = script",
              RadArchery.CrossbowSight.RadCrossbow.max, xb.MaxSightRange)
    checkNear("CrossbowCritChance.RadCrossbow = script CriticalChance",
              RadArchery.CrossbowCritChance.RadCrossbow, xb.CriticalChance)
    checkNear("CrossbowHitChance.RadCrossbow = script HitChance",
              RadArchery.CrossbowHitChance.RadCrossbow, xb.HitChance)
    local xbPerk = RadArchery.CrossbowAimingPerk.RadCrossbow
    checkNear("CrossbowAimingPerk.RadCrossbow.hitChance = script",
              xbPerk.hitChance, xb.AimingPerkHitChanceModifier)
    checkNear("CrossbowAimingPerk.RadCrossbow.crit = script",
              xbPerk.crit, xb.AimingPerkCritModifier)
    checkNear("CrossbowAimingPerk.RadCrossbow.range = script",
              xbPerk.range, xb.AimingPerkRangeModifier)
    checkNear("CrossbowAimingPerk.RadCrossbow.minAngle = script",
              xbPerk.minAngle, xb.AimingPerkMinAngleModifier)
    check("the crossbow has NO range perk, so the mirror writes no MaxRange", xbPerk.range, 0)

    check("GripCrossbow = 1.0 (no off-hand display arrow)", RadArchery.GripCrossbow, 1.0)
    check("GripBow = 0.5 (the off-hand display arrow)",     RadArchery.GripBow, 0.5)

    -- The rifle reference: a multiplier of 1.0 on this script IS an MSR7T shot.
    if xb.MinDamage == nil or xb.MaxDamage == nil then
        fail("MSR7T reference", "missing script damage")
    else
        local function rifle(hitFactor, facing)
            return (RadArchery.crossbowShotsToKill(xb.MinDamage, xb.MaxDamage, 1.0, hitFactor,
                                                   facing, RadArchery.GripCrossbow))
        end
        check("m = 1.0 facing: 3 body shots (the MSR7T)", rifle(1.0, 1.0), 3)
        check("m = 1.0 facing: 1 head shot (the MSR7T)", rifle(RadArchery.HeadHitMultiplier, 1.0), 1)
        -- The offline proof that the report which started the retune needs no sync bug.
        check("m = 1.0 from the side = 2 body shots: the observation that started this",
              rifle(1.0, RadArchery.NotFacingBonus), 2)
        check("m = 1.0 from the side: 1 head shot",
              rifle(RadArchery.HeadHitMultiplier, RadArchery.NotFacingBonus), 1)
    end
end

print("Every bolt: crit multiplier 4.0 (= the script's), at or above the engine floor:")
for key, entry in pairs(RadArchery.CrossbowBolts) do
    check(key .. " critMulti = 4.0", entry.critMulti, 4.0)
    check(key .. " critMulti >= 2.0", type(entry.critMulti) == "number" and entry.critMulti >= 2.0,
          true)
end

-- The design intent: typical non-crit body / head shots on a FACING Normal zombie (crossbow.md).
-- The multipliers live only in the registry; this table is what they must produce.
local BOLT_EXPECTED = {
    fletched = { 5, 2 }, firecracker = { 5, 2 }, metalTipped = { 4, 2 },
    stoneTipped = { 4, 2 }, boneTipped = { 4, 2 }, bodkin = { 3, 1 }, broadhead = { 3, 1 },
    pinpointCarbon = { 3, 1 }, bulletPointCarbon = { 2, 1 }, broadheadCarbon = { 2, 1 },
}

-- User decision 2026-10-21: the carbon top bolts beat the MSR7T on body shots on purpose.
local CARBON_TOP = { bulletPointCarbon = true, broadheadCarbon = true }

-- The arrows' order; each deliberate tie (stone = bone, broadhead = pinpoint) is one entry.
local BOLT_ORDER = { "fletched", "metalTipped", "stoneTipped", "bodkin", "broadhead",
                     "bulletPointCarbon", "broadheadCarbon" }

local function boltShots(m, hitFactor, facing)
    if xb == nil or xb.MinDamage == nil or xb.MaxDamage == nil then return nil end
    return RadArchery.crossbowShotsToKill(xb.MinDamage, xb.MaxDamage, m, hitFactor, facing,
                                          RadArchery.GripCrossbow)
end

local XB = RadArchery.CrossbowBolts
local boltKeys = {}
for key in pairs(XB) do boltKeys[#boltKeys + 1] = key end
table.sort(boltKeys)

print("Bolt shots to kill -- typical body / head, facing, non-crit, Normal health:")
local ladderKeys = 0
local topMulti = 0
for _, key in ipairs(boltKeys) do
    ladderKeys = ladderKeys + 1
    local bolt = XB[key]
    local want = BOLT_EXPECTED[key]
    local m = bolt.damageMulti
    local body, best, worst = boltShots(m, 1.0, 1.0)
    local head = (boltShots(m, RadArchery.HeadHitMultiplier, 1.0))
    if key == "carved" then
        -- Out of scope, and may be removed: the Carved Bolt is exempt by name.
        print("      carved (exempt)                                body " .. tostring(body)
              .. " / head " .. tostring(head))
    elseif want == nil then
        fail("bolt " .. key, "no row in BOLT_EXPECTED -- a new bolt needs a designed count")
    elseif body == nil or head == nil then
        fail("bolt " .. key, "no shots-to-kill (missing script damage or a bad damageMulti)")
    else
        if m > topMulti then topMulti = m end
        check(key .. " typical body shots", body, want[1])
        check(key .. " typical head shots", head, want[2])
        -- The floor: nothing kills faster than 2 body / 1 head, nor out-crits the script.
        check(key .. " floor: body >= 2", body >= 2, true)
        check(key .. " floor: head >= 1", head >= 1, true)
        check(key .. " critMulti <= script CritDmgMultiplier",
              bolt.critMulti <= xb.CritDmgMultiplier, true)
        check(key .. " best <= typical <= worst", best <= body and body <= worst, true)
        if CARBON_TOP[key] then
            check(key .. " carbon top: exactly 2 body", body, 2)
            check(key .. " carbon top: exactly 1 head", head, 1)
            -- 1.5 is the old top value: a cap, so a carbon row cannot creep upward unnoticed.
            check(key .. " carbon top: damageMulti <= 1.5", m <= 1.5, true)
        else
            check(key .. " rifle ceiling: body >= 3", body >= 3, true)
            check(key .. " rifle ceiling: damageMulti <= 1.0", m <= 1.0, true)
            check(key .. " rifle ceiling: head >= 1", head >= 1, true)
        end
        -- Margin: +/-3% must not move a count, so no row sits on a threshold's knife edge.
        for _, f in ipairs({ 0.97, 1.03 }) do
            local label = string.format("%s counts hold at m x %.2f", key, f)
            check(label, (boltShots(m * f, 1.0, 1.0)) == body
                         and (boltShots(m * f, RadArchery.HeadHitMultiplier, 1.0)) == head, true)
        end
    end
end
check("the ladder spans eleven bolts", ladderKeys, 11)
checkNear("highest bolt damageMulti (carved aside) = 1.5", topMulti, 1.5)

print("Bolt ladder in the arrows' order -- multiplier rises, shots never do:")
for i = 2, #BOLT_ORDER do
    local lo, hi = XB[BOLT_ORDER[i - 1]], XB[BOLT_ORDER[i]]
    local pair = BOLT_ORDER[i - 1] .. " < " .. BOLT_ORDER[i]
    if lo == nil or hi == nil then
        fail(pair, "missing bolt row")
    else
        check(pair .. " (damageMulti)", hi.damageMulti > lo.damageMulti, true)
        local loBody = boltShots(lo.damageMulti, 1.0, 1.0)
        local hiBody = boltShots(hi.damageMulti, 1.0, 1.0)
        local loHead = boltShots(lo.damageMulti, RadArchery.HeadHitMultiplier, 1.0)
        local hiHead = boltShots(hi.damageMulti, RadArchery.HeadHitMultiplier, 1.0)
        check(pair .. " (body never rises)",
              loBody ~= nil and hiBody ~= nil and hiBody <= loBody, true)
        check(pair .. " (head never rises)",
              loHead ~= nil and hiHead ~= nil and hiHead <= loHead, true)
    end
end

-- The arrows' two deliberate ties carry over, and the Firecracker Bolt tracks the Fletched.
print("Bolt ties:")
check("stoneTipped bolt = boneTipped bolt", XB.stoneTipped.damageMulti, XB.boneTipped.damageMulti)
check("broadhead bolt = pinpointCarbon bolt", XB.broadhead.damageMulti,
      XB.pinpointCarbon.damageMulti)
check("firecracker bolt = fletched bolt (damageMulti)", XB.firecracker.damageMulti,
      XB.fletched.damageMulti)
check("firecracker bolt = fletched bolt (critMulti)", XB.firecracker.critMulti, XB.fletched.critMulti)

-- CROSSBOW USES ARCHERY (2026-10-21-crossbow-uses-archery-plan.md). ON mirrors the script's
-- own Aiming terms onto Archery; OFF writes the script's numbers back whatever the level.
print("Crossbow Uses Archery -- the mirror, the 95 cap and the revert:")
if xb == nil then
    fail("Crossbow Uses Archery", "no crossbow script -- the mirror cannot be checked")
else
    for lvl = 0, 10 do
        local hit, crit, ph, pc, pr, pa = RadArchery.crossbowAimingStats("RadCrossbow", lvl, true)
        check("N=" .. lvl .. " ON hit = script HitChance + 4N", hit,
              xb.HitChance + xb.AimingPerkHitChanceModifier * lvl)
        -- 95 is CombatConfigKey.java:28 MAXIMUM_START_TO_HIT_CHANCE, an engine constant.
        check("N=" .. lvl .. " ON hit is under the engine's 95 cap (so min() is the identity)",
              hit <= 95, true)
        checkNear("N=" .. lvl .. " ON crit = script CriticalChance + 6N", crit,
                  xb.CriticalChance + xb.AimingPerkCritModifier * lvl)
        check("N=" .. lvl .. " ON zeroes all four perk fields",
              ph == 0 and pc == 0 and pr == 0 and pa == 0, true)

        local oh, oc, oph, opc, opr, opa = RadArchery.crossbowAimingStats("RadCrossbow", lvl, false)
        check("N=" .. lvl .. " OFF hit = script HitChance", oh, xb.HitChance)
        checkNear("N=" .. lvl .. " OFF crit = script CriticalChance", oc, xb.CriticalChance)
        checkNear("N=" .. lvl .. " OFF perk hit = script", oph, xb.AimingPerkHitChanceModifier)
        checkNear("N=" .. lvl .. " OFF perk crit = script", opc, xb.AimingPerkCritModifier)
        checkNear("N=" .. lvl .. " OFF perk range = script", opr, xb.AimingPerkRangeModifier)
        checkNear("N=" .. lvl .. " OFF perk minAngle = script", opa,
                  xb.AimingPerkMinAngleModifier)
    end

    local h0, c0 = RadArchery.crossbowAimingStats("RadCrossbow", 0, true)
    local h10, c10 = RadArchery.crossbowAimingStats("RadCrossbow", 10, true)
    local hLow, cLow = RadArchery.crossbowAimingStats("RadCrossbow", -3, true)
    local hHigh, cHigh = RadArchery.crossbowAimingStats("RadCrossbow", 99, true)
    local hStr, cStr = RadArchery.crossbowAimingStats("RadCrossbow", "7", true)
    check("level -3 = level 0 (hit)", hLow, h0)
    check("level -3 = level 0 (crit)", cLow, c0)
    check("level 99 = level 10 (hit)", hHigh, h10)
    check("level 99 = level 10 (crit)", cHigh, c10)
    check("a non-number level reads as 0 (hit)", hStr, h0)
    check("a non-number level reads as 0 (crit)", cStr, c0)
    check("a bow type has no crossbow fold",
          RadArchery.crossbowAimingStats("RadCrudeCarvedBow", 5, true), nil)
    check("a nil type has no crossbow fold", RadArchery.crossbowAimingStats(nil, 5, true), nil)
end

print("Crossbow Uses Archery -- scope guards:")
check("the crossbow is not in Bows", RadArchery.Bows.RadCrossbow, nil)
check("the crossbow has no BowArcheryScaling row", RadArchery.BowArcheryScaling.RadCrossbow, nil)

print("Crossbow Uses Archery -- the predicate truth table:")
local bowCount = 0
for bowType in pairs(RadArchery.Bows) do
    bowCount = bowCount + 1
    check(bowType .. " OFF -> true", RadArchery.usesArchery(bowType, false), true)
    check(bowType .. " ON -> true", RadArchery.usesArchery(bowType, true), true)
end
check("the truth table saw every bow", bowCount > 0, true)
check("RadCrossbow OFF -> false", RadArchery.usesArchery("RadCrossbow", false), false)
check("RadCrossbow ON -> true", RadArchery.usesArchery("RadCrossbow", true), true)
check("RadCrossbow nil -> false", RadArchery.usesArchery("RadCrossbow", nil), false)
check("RadCrossbow 1 -> false (== true only)", RadArchery.usesArchery("RadCrossbow", 1), false)
check("RadCrossbow \"true\" -> false", RadArchery.usesArchery("RadCrossbow", "true"), false)
check("Pistol OFF -> false", RadArchery.usesArchery("Pistol", false), false)
check("Pistol ON -> false", RadArchery.usesArchery("Pistol", true), false)
check("nil type OFF -> false", RadArchery.usesArchery(nil, false), false)
check("nil type ON -> false", RadArchery.usesArchery(nil, true), false)

print("Crossbow Uses Archery -- the sandbox reader and the weapon wrapper:")
local savedSandboxVars = SandboxVars
local function readWith(vars)
    SandboxVars = vars
    return RadArchery.getCrossbowUsesArchery()
end
check("SandboxVars = nil -> false", readWith(nil), false)
check("SandboxVars = {} -> false", readWith({}), false)
check("no CrossbowUsesArchery key -> false", readWith({ RadArchery = {} }), false)
check("true -> true", readWith({ RadArchery = { CrossbowUsesArchery = true } }), true)
check("false -> false", readWith({ RadArchery = { CrossbowUsesArchery = false } }), false)
check("\"true\" -> false", readWith({ RadArchery = { CrossbowUsesArchery = "true" } }), false)
check("1 -> false", readWith({ RadArchery = { CrossbowUsesArchery = 1 } }), false)

local fakeCrossbow = { getType = function() return "RadCrossbow" end }
local fakeBow = { getType = function() return "RadCrudeCarvedBow" end }
SandboxVars = { RadArchery = { CrossbowUsesArchery = false } }
check("weaponUsesArchery(crossbow) OFF -> false", RadArchery.weaponUsesArchery(fakeCrossbow), false)
check("weaponUsesArchery(bow) OFF -> true", RadArchery.weaponUsesArchery(fakeBow), true)
SandboxVars = { RadArchery = { CrossbowUsesArchery = true } }
check("weaponUsesArchery(crossbow) ON -> true", RadArchery.weaponUsesArchery(fakeCrossbow), true)
check("weaponUsesArchery(bow) ON -> true", RadArchery.weaponUsesArchery(fakeBow), true)
check("weaponUsesArchery(nil) -> false", RadArchery.weaponUsesArchery(nil), false)
check("weaponUsesArchery({}) -> false (no getType)", RadArchery.weaponUsesArchery({}), false)
SandboxVars = savedSandboxVars

-- SLINGSHOT (2026-10-22-slingshot-plan.md). NOT in BOW_FILE: the family is separate, and its
-- script lives in scripts/slingshots/, which the bow-only checks above never read.
local function readScript(relPath, names)
    local f = io.open(here .. "/../42/media/scripts/" .. relPath, "r")
    if f == nil then return nil end
    local text = f:read("*a")
    f:close()
    local fields = {}
    for _, name in ipairs(names) do
        fields[name] = tonumber(text:match("\n%s*" .. name .. "%s*=%s*([%-%d%.]+)"))
    end
    return fields
end

-- A dedicated server never runs lua/client, so its weapon copy keeps the SCRIPT HitChance while
-- the client folds in the registry's. A mismatch silently reopens the animal-miss bug on servers
-- only (2026-11-04-animal-hit-chance-plan.md). The level table is printed, not asserted.
print("Hit chance -- each bow's script = registry:")
local HIT_ORDER = { "RadCrudeCarvedBow", "RadCarvedBow", "RadFineCarvedBow", "RadRecurveBow",
                    "RadManufacturedRecurveBow", "RadHornBow", "RadCompoundBow",
                    "RadHeavyCompoundBow" }
for _, id in ipairs(HIT_ORDER) do
    local file = BOW_FILE[id]
    local scaling = RadArchery.BowArcheryScaling[id]
    local s = file and readScript("bows/" .. file, { "HitChance" })
    if s == nil or s.HitChance == nil then
        fail(tostring(file) .. " HitChance", "not found -- the script = registry pin cannot run")
    elseif scaling == nil then
        fail(id .. " BowArcheryScaling row", "missing from the registry")
    else
        checkNear(id .. " script HitChance = registry", s.HitChance, scaling.hitChance)
    end
end

-- The same server-copy reason: an omitted sight key leaves the instance's band at 0 / 0
-- (Item.java:1642-1643), the 2026-12-11 five-tile cliff. A missing key is the bug, so it fails.
print("Sight band -- each bow's script = registry (Archery 0, no arrow):")
for _, id in ipairs(HIT_ORDER) do
    local file = BOW_FILE[id]
    local scaling = RadArchery.BowArcheryScaling[id]
    local s = file and readScript("bows/" .. file, { "MinSightRange", "MaxSightRange" })
    if s == nil or s.MinSightRange == nil or s.MaxSightRange == nil then
        fail(tostring(file) .. " Min/MaxSightRange", "not found -- the band is 0 / 0 on a server")
    elseif scaling == nil then
        fail(id .. " BowArcheryScaling row", "missing from the registry")
    else
        checkNear(id .. " script MaxSightRange = SightRangeFraction x MaxRange",
                  s.MaxSightRange, RadArchery.SightRangeFraction * scaling.maxRange)
        checkNear(id .. " script MinSightRange = SightRangeMin",
                  s.MinSightRange, RadArchery.SightRangeMin)
    end
end

-- Vanilla's Pistol (media/scripts/generated/items/weapon.txt: MinSightRange = 2,
-- MaxSightRange = 6.0, MaxRange = 15.0) -- vanilla's literals, like MSR7T, not a copy of ours.
print("Sight band -- the anchor:")
do
    local mn, mx = RadArchery.bowSightRange("RadCrudeCarvedBow", 0, 1.0)
    checkNear("Crude Carved A0 band = vanilla Pistol 2/6 (min)", mn, 2.0)
    checkNear("Crude Carved A0 band = vanilla Pistol 2/6 (max)", mx, 6.0)
end

-- A MIRROR of the decompile at 42.23 RC4, not the engine: re-check against the jar when the game
-- updates. CombatManager.getDistanceModifierSightless (:2474), getDistanceModifier (:2503), max()
-- of the two (:2736), the 95 start cap (:2647), int() and the 5..100 clamp (:2787-2789), with the
-- combat/CombatConfigKey.java defaults. Aim delay 0, standing still, no moodles, dist >= 3.5.
local PB, PB_DROP, SIGHTLESS_BASE, PB_BONUS = 3.5, 0.7, 15.0, 40.0
local OPT_BONUS, OPT_DROP, OPT_INC = 15.0, 4.0, 0.3
local function sightlessTerm(dist)
    if dist > PB then
        return (PB - dist) * (SIGHTLESS_BASE + (PB - dist) * -PB_DROP)
    elseif dist < PB then
        return (PB - dist) / PB * PB_BONUS
    end
    return 0.0
end
local function sightsTerm(dist, min, max)
    if dist < min then
        if dist > PB then return (dist - min) * (OPT_DROP + (dist - min) * -OPT_INC) end
        return 0.0
    elseif dist > max then
        return -((dist - max) * (OPT_DROP + (dist - max) * OPT_INC))
    end
    local scale = (max - min) * 0.5
    local off = dist - (min + scale)
    local width = 2.0 * ((max - min) / 7.0)
    return OPT_BONUS * math.exp(-(off * off) / (width * width))
end
local function distanceTerm(dist, min, max)
    return math.max(sightlessTerm(dist), sightsTerm(dist, min, max))
end
local function trunc(x) if x < 0 then return math.ceil(x) end return math.floor(x) end
local function hitAt(base, dist, min, max)
    local h = trunc(math.min(base, 95) + distanceTerm(dist, min, max))
    if h < 5 then return 5 end
    if h > 100 then return 100 end
    return h
end

print("Sight band -- the bug: today's 0 / 0 band falls off a cliff past ~5 tiles:")
check("0/0 band, base 50, 4 tiles", hitAt(50, 4, 0, 0), 42)
check("0/0 band, base 50, 6 tiles", hitAt(50, 6, 0, 0), 15)
check("0/0 band, base 50, 8 tiles", hitAt(50, 8, 0, 0), 5)

local function corners(label, base, mn, mx, dists, wants)
    for i, d in ipairs(dists) do
        check(string.format("%s at %d tiles", label, d), hitAt(base, d, mn, mx), wants[i])
    end
end

print("Sight band -- the fix, per distance:")
do
    local crude = RadArchery.BowArcheryScaling.RadCrudeCarvedBow
    local mn, mx = RadArchery.bowSightRange("RadCrudeCarvedBow", 0, 1.0)
    corners("Crude A0 (base " .. crude.hitChance .. ")", crude.hitChance, mn, mx,
            { 4, 6, 8, 10, 12, 15 }, { 65, 50, 40, 29, 15, 5 })

    local heavy = RadArchery.BowArcheryScaling.RadHeavyCompoundBow
    local heavyBase = math.floor(heavy.hitChance + heavy.hitChancePerLevel * 10)
    check("Heavy A10 base hit chance", heavyBase, 114)
    mn, mx = RadArchery.bowSightRange("RadHeavyCompoundBow", 10, 1.0)
    corners("Heavy A10", heavyBase, mn, mx, { 4, 6, 10, 15, 20 }, { 98, 100, 100, 96, 74 })

    local xbBase = RadArchery.CrossbowHitChance.RadCrossbow
    mn, mx = RadArchery.crossbowSightRange("RadCrossbow", 0, false)
    corners("Crossbow A0 / off (base " .. xbBase .. ")", xbBase, mn, mx,
            { 4, 6, 10, 15 }, { 56, 65, 50, 22 })
end

print("Sight band -- no penalty inside 6 tiles, and the edge is the base, for every weapon:")
for _, id in ipairs(HIT_ORDER) do
    local scaling = RadArchery.BowArcheryScaling[id]
    local mn, mx = RadArchery.bowSightRange(id, 0, 1.0)
    if scaling == nil or mx == nil then
        fail(id .. " sight band", "no BowArcheryScaling row")
    else
        local base = scaling.hitChance
        check(id .. " at 6 tiles >= base", hitAt(base, 6, mn, mx) >= base, true)
        check(id .. " at its sight edge = min(base, 95)", hitAt(base, mx, mn, mx),
              math.min(base, 95))
    end
end
do
    local slScale = RadArchery.BowArcheryScaling.RadSlingshot
    local mn, mx = RadArchery.bowSightRange("RadSlingshot", 0, 1.0)
    check("RadSlingshot at its sight edge = min(base, 95)",
          hitAt(slScale.hitChance, mx, mn, mx), math.min(slScale.hitChance, 95))
    for _, on in ipairs({ false, true }) do
        for _, lvl in ipairs({ 0, 10 }) do
            mn, mx = RadArchery.crossbowSightRange("RadCrossbow", lvl, on)
            local hit = RadArchery.crossbowAimingStats("RadCrossbow", lvl, on)
            check(string.format("RadCrossbow %s A%d at its sight edge = min(base, 95)",
                                on and "on" or "off", lvl),
                  hitAt(hit, mx, mn, mx), math.min(hit, 95))
        end
    end
end
print("Hit chance at Archery 0 / 5 / 10, min(95, base + slope x L), no ammo bonus:")
local HIT_ROWS = { "RadSlingshot" }
for _, id in ipairs(HIT_ORDER) do HIT_ROWS[#HIT_ROWS + 1] = id end
for _, id in ipairs(HIT_ROWS) do
    local scaling = RadArchery.BowArcheryScaling[id]
    if scaling ~= nil then
        local row = {}
        for _, lvl in ipairs({ 0, 5, 10 }) do
            row[#row + 1] = math.min(95, math.floor(scaling.hitChance
                                                    + scaling.hitChancePerLevel * lvl))
        end
        print(string.format("      %-46s %d / %d / %d", id, row[1], row[2], row[3]))
    end
end

print("Slingshot -- the registry duplicates of the script:")
local sl = readScript("slingshots/Slingshot_Standard.txt",
                      { "MinDamage", "MaxDamage", "MaxRange", "HitChance", "CriticalChance",
                        "AimingPerkHitChanceModifier", "AimingPerkCritModifier",
                        "AimingPerkRangeModifier", "AimingPerkMinAngleModifier",
                        "MinSightRange", "MaxSightRange" })
local slScaling = RadArchery.BowArcheryScaling.RadSlingshot
local marble = RadArchery.SlingshotAmmo and RadArchery.SlingshotAmmo.marble
if sl == nil or sl.MinDamage == nil or sl.MaxDamage == nil then
    fail("Slingshot_Standard.txt Min/MaxDamage", "not found -- the slingshot block cannot run")
elseif slScaling == nil or marble == nil then
    fail("RadSlingshot scaling / marble row", "missing from the registry")
else
    checkNear("BowArcheryScaling.RadSlingshot.maxRange = script MaxRange",
              slScaling.maxRange, sl.MaxRange)
    checkNear("BowArcheryScaling.RadSlingshot.hitChance = script HitChance",
              slScaling.hitChance, sl.HitChance)
    checkNear("BowArcheryScaling.RadSlingshot.crit = script CriticalChance",
              slScaling.crit, sl.CriticalChance)
    local slPerk = RadArchery.SlingshotAimingPerk.RadSlingshot
    checkNear("SlingshotAimingPerk.RadSlingshot.hitChance = script",
              slPerk.hitChance, sl.AimingPerkHitChanceModifier)
    checkNear("SlingshotAimingPerk.RadSlingshot.crit = script", slPerk.crit, sl.AimingPerkCritModifier)
    checkNear("SlingshotAimingPerk.RadSlingshot.range = script",
              slPerk.range, sl.AimingPerkRangeModifier)
    checkNear("SlingshotAimingPerk.RadSlingshot.minAngle = script",
              slPerk.minAngle, sl.AimingPerkMinAngleModifier)
    if sl.MinSightRange == nil or sl.MaxSightRange == nil then
        fail("Slingshot_Standard.txt Min/MaxSightRange", "not found -- the band is 0 / 0 on a server")
    else
        checkNear("RadSlingshot script MaxSightRange = SightRangeFraction x MaxRange",
                  sl.MaxSightRange, RadArchery.SightRangeFraction * slScaling.maxRange)
        checkNear("RadSlingshot script MinSightRange = SightRangeMin",
                  sl.MinSightRange, RadArchery.SightRangeMin)
    end

    -- PINNED TO THE MODEL, not to play. 2026-10-22 in game, 150 HP zombies, the old 0.36/0.44
    -- killed in ~2 head shots where this model said 2.55: play runs ~1.28x stronger, cause not
    -- yet found. So a modelled 4-5 (typical) is the felt 3-4; this catches drift, not the feel.
    local HP_MEASURED = 150
    print("Slingshot -- head shots to kill, hp 150 as measured in game, Archery 0..10:")
    local hpN = RadArchery.ZombieHealthNormal
    local function inTypical(v) return v == 4 or v == 5 end
    local function inSpread(v) return v >= 3 and v <= 5 end
    for lvl = 0, 10 do
        local typical = RadArchery.headShotsToKill(sl.MinDamage, sl.MaxDamage, slScaling.crit, lvl,
                                                   marble.damageMulti, marble.critMulti, HP_MEASURED)
        local best = RadArchery.headShotsToKill(sl.MaxDamage, sl.MaxDamage, slScaling.crit, lvl,
                                                marble.damageMulti, marble.critMulti, HP_MEASURED)
        local worst = RadArchery.headShotsToKill(sl.MinDamage, sl.MinDamage, slScaling.crit, lvl,
                                                 marble.damageMulti, marble.critMulti, HP_MEASURED)
        if type(typical) ~= "number" or type(best) ~= "number" or type(worst) ~= "number" then
            fail("A" .. lvl .. " head shots", "headShotsToKill returned a non-number")
        elseif inTypical(math.ceil(typical)) and inSpread(math.ceil(best))
               and inSpread(math.ceil(worst)) then
            print(string.format("      %-46s %.2f (best %.2f, worst %.2f)",
                                "A" .. lvl .. " head shots, hp 150", typical, best, worst))
        else
            fail("A" .. lvl .. " head shots: typical in [4,5], best/worst in [3,5]",
                 string.format("typical %.2f, best %.2f, worst %.2f", typical, best, worst))
        end
    end
    check("ZombieHealthNormal = 180 / 210 / 195", hpN.min == 180 and hpN.max == 210
          and hpN.mean == 195, true)
    check("HeadHitMultiplier = 3.0 (CombatConfigKey.java:12)", RadArchery.HeadHitMultiplier, 3.0)
    checkNear("headShotsToKill defaults grip to GripBow",
              RadArchery.headShotsToKill(sl.MinDamage, sl.MaxDamage, slScaling.crit, 0,
                                         marble.damageMulti, marble.critMulti, 195),
              RadArchery.headShotsToKill(sl.MinDamage, sl.MaxDamage, slScaling.crit, 0,
                                         marble.damageMulti, marble.critMulti, 195,
                                         RadArchery.GripBow))
    check("headShotsToKill of a zero roll -> nil",
          RadArchery.headShotsToKill(0, 0, 0, 0, 1.0, 2.0, 195), nil)
end

print("Slingshot -- lighter than the crude bow on the nock and the strain:")
local crudeMs, slMs = RadArchery.BowNockMs.RadCrudeCarvedBow, RadArchery.BowNockMs.RadSlingshot
local crudeStrain, slStrain = RadArchery.BowStrain.RadCrudeCarvedBow, RadArchery.BowStrain.RadSlingshot
check("BowNockMs.RadSlingshot <= the crude bow's", type(slMs) == "number" and slMs <= crudeMs, true)
check("BowStrain.RadSlingshot <= the crude bow's",
      type(slStrain) == "number" and slStrain <= crudeStrain, true)
check("BowReloadAnim.RadSlingshot = bownock", RadArchery.BowReloadAnim.RadSlingshot,
      RadArchery.BowReloadAnim.RadCrudeCarvedBow)

print("Slingshot -- scope guards (a separate family, the bow PATH):")
local slCount = 0
for t in pairs(RadArchery.Slingshots) do
    slCount = slCount + 1
    check(t .. " is not in Bows", RadArchery.Bows[t], nil)
    check(t .. " is not in Crossbows", RadArchery.Crossbows[t], nil)
end
check("Slingshots has 1 entry", slCount, 1)
check("Launchers.RadSlingshot", RadArchery.Launchers.RadSlingshot, true)
check("BowLike.RadSlingshot", RadArchery.BowLike.RadSlingshot, true)
check("BowLike has no crossbow", RadArchery.BowLike.RadCrossbow, nil)
local fakeSling = { getType = function() return "RadSlingshot" end }
check("isBowLike(bow) -> true", RadArchery.isBowLike(fakeBow), true)
check("isBowLike(slingshot) -> true", RadArchery.isBowLike(fakeSling), true)
check("isBowLike(crossbow) -> false", RadArchery.isBowLike(fakeCrossbow), false)
check("isBowLike(nil) -> false", RadArchery.isBowLike(nil), false)
check("isBowLike({}) -> false (no getType)", RadArchery.isBowLike({}), false)
check("isBowLikeType(\"RadSlingshot\") -> true", RadArchery.isBowLikeType("RadSlingshot"), true)
check("isBowLikeType(\"RadCrossbow\") -> false", RadArchery.isBowLikeType("RadCrossbow"), false)
check("isBowLikeType(nil) -> false", RadArchery.isBowLikeType(nil), false)
check("isSlingshot(slingshot) -> true", RadArchery.isSlingshot(fakeSling), true)
check("isSlingshot(bow) -> false", RadArchery.isSlingshot(fakeBow), false)
check("usesArchery(\"RadSlingshot\", false) -> true", RadArchery.usesArchery("RadSlingshot", false), true)
SandboxVars = { RadArchery = { CrossbowUsesArchery = false } }
check("weaponUsesArchery(slingshot) OFF -> true", RadArchery.weaponUsesArchery(fakeSling), true)
SandboxVars = savedSandboxVars

-- SLINGSHOT USES AIMING (2026-10-23-slingshot-uses-aiming-plan.md).
print("Slingshot Uses Aiming -- the predicate's third flag:")
local ua = RadArchery.usesArchery
check("RadSlingshot (false, true) -> false", ua("RadSlingshot", false, true), false)
check("RadSlingshot (nil, true) -> false", ua("RadSlingshot", nil, true), false)
check("RadSlingshot (false, false) -> true", ua("RadSlingshot", false, false), true)
check("RadSlingshot (false, nil) -> true", ua("RadSlingshot", false, nil), true)
check("RadSlingshot (false, 1) -> true (== true only)", ua("RadSlingshot", false, 1), true)
check("RadSlingshot (false, \"true\") -> true", ua("RadSlingshot", false, "true"), true)
check("RadCrudeCarvedBow (false, true) -> true", ua("RadCrudeCarvedBow", false, true), true)
check("RadCrossbow (true, true) -> true", ua("RadCrossbow", true, true), true)
check("RadCrossbow (false, true) -> false", ua("RadCrossbow", false, true), false)
check("2-arg RadSlingshot false -> true (today)", ua("RadSlingshot", false), true)
check("2-arg RadSlingshot true -> true (today)", ua("RadSlingshot", true), true)
check("2-arg RadCrossbow true -> true (today)", ua("RadCrossbow", true), true)
check("2-arg RadCrossbow false -> false (today)", ua("RadCrossbow", false), false)
check("2-arg RadCrudeCarvedBow false -> true (today)", ua("RadCrudeCarvedBow", false), true)

print("Slingshot Uses Aiming -- Archery and the Aiming scale are exclusive:")
local FLAG_CELLS = { false, true, "nil" }
local function cell(v) if v == "nil" then return nil end return v end
local exclusiveFails, launcherCount = 0, 0
for t in pairs(RadArchery.Launchers) do
    launcherCount = launcherCount + 1
    for ci = 1, #FLAG_CELLS do
        for si = 1, #FLAG_CELLS do
            local c, s = cell(FLAG_CELLS[ci]), cell(FLAG_CELLS[si])
            local archery = RadArchery.usesArchery(t, c, s)
            local aiming = RadArchery.aimingXpScale(t, s) ~= nil
            if archery and aiming then
                exclusiveFails = exclusiveFails + 1
                fail(t .. " c=" .. tostring(c) .. " s=" .. tostring(s), "Archery AND Aiming scale")
            end
            if t == "RadSlingshot" and archery == aiming then
                exclusiveFails = exclusiveFails + 1
                fail(t .. " c=" .. tostring(c) .. " s=" .. tostring(s), "not exactly one skill")
            end
            if t ~= "RadSlingshot" and aiming then
                exclusiveFails = exclusiveFails + 1
                fail(t .. " s=" .. tostring(s), "a non-slingshot got an Aiming scale")
            end
        end
    end
end
check("every Launcher x 9 flag cells exclusive", exclusiveFails, 0)
check("the exclusivity sweep saw the launchers", launcherCount > 2, true)

print("Slingshot Uses Aiming -- the sandbox reader and the weapon wrappers:")
local function readSling(vars)
    SandboxVars = vars
    return RadArchery.getSlingshotUsesAiming()
end
check("SandboxVars = nil -> false", readSling(nil), false)
check("SandboxVars = {} -> false", readSling({}), false)
check("no SlingshotUsesAiming key -> false", readSling({ RadArchery = {} }), false)
check("true -> true", readSling({ RadArchery = { SlingshotUsesAiming = true } }), true)
check("false -> false", readSling({ RadArchery = { SlingshotUsesAiming = false } }), false)
check("\"true\" -> false", readSling({ RadArchery = { SlingshotUsesAiming = "true" } }), false)
check("1 -> false", readSling({ RadArchery = { SlingshotUsesAiming = 1 } }), false)
check("CrossbowUsesArchery alone leaves it false",
      readSling({ RadArchery = { CrossbowUsesArchery = true } }), false)
SandboxVars = { RadArchery = { SlingshotUsesAiming = true } }
check("SlingshotUsesAiming alone leaves the crossbow false",
      RadArchery.getCrossbowUsesArchery(), false)
SandboxVars = nil
check("weaponUsesArchery(slingshot) no option -> true", RadArchery.weaponUsesArchery(fakeSling), true)
check("weaponAimingXpScale(slingshot) no option -> nil",
      RadArchery.weaponAimingXpScale(fakeSling), nil)
SandboxVars = { RadArchery = { SlingshotUsesAiming = true } }
check("weaponUsesArchery(slingshot) ON -> false", RadArchery.weaponUsesArchery(fakeSling), false)
check("weaponUsesArchery(bow) slingshot ON -> true", RadArchery.weaponUsesArchery(fakeBow), true)
check("weaponUsesArchery(crossbow) slingshot ON -> false",
      RadArchery.weaponUsesArchery(fakeCrossbow), false)
check("weaponAimingXpScale(slingshot) ON -> scale", RadArchery.weaponAimingXpScale(fakeSling),
      RadArchery.SlingshotAimingXpScale)
check("weaponAimingXpScale(bow) slingshot ON -> nil", RadArchery.weaponAimingXpScale(fakeBow), nil)
check("weaponAimingXpScale(crossbow) slingshot ON -> nil",
      RadArchery.weaponAimingXpScale(fakeCrossbow), nil)
check("weaponAimingXpScale(nil) -> nil", RadArchery.weaponAimingXpScale(nil), nil)
check("weaponAimingXpScale({}) -> nil", RadArchery.weaponAimingXpScale({}), nil)
SandboxVars = { RadArchery = { SlingshotUsesAiming = false } }
check("weaponUsesArchery(slingshot) OFF -> true", RadArchery.weaponUsesArchery(fakeSling), true)
check("weaponAimingXpScale(slingshot) OFF -> nil", RadArchery.weaponAimingXpScale(fakeSling), nil)
SandboxVars = { RadArchery = { CrossbowUsesArchery = true, SlingshotUsesAiming = true } }
check("weaponUsesArchery(crossbow) both ON -> true", RadArchery.weaponUsesArchery(fakeCrossbow), true)
check("weaponUsesArchery(slingshot) both ON -> false", RadArchery.weaponUsesArchery(fakeSling), false)
SandboxVars = savedSandboxVars

print("Slingshot Uses Aiming -- the XP scale and amount mirror vanilla:")
check("SlingshotAimingXpScale = 0.5 (user, 2026-10-23)", RadArchery.SlingshotAimingXpScale, 0.5)
local scale = RadArchery.SlingshotAimingXpScale
-- Vanilla restated independently: XpUpdate.lua:80-85, the ranged branch of onWeaponHitXp.
local function vanillaAiming(level, hitCount)
    local xp = hitCount
    if level < 5 then xp = xp * 2.7 end
    return xp
end
for lvl = 0, 10 do
    checkNear("aimingXpAmount(" .. lvl .. ") = vanilla fed hitCount*scale",
              RadArchery.aimingXpAmount(lvl, 1, scale), vanillaAiming(lvl, 1 * scale))
    checkNear("aimingXpAmount(" .. lvl .. ") = half of vanilla's own",
              RadArchery.aimingXpAmount(lvl, 1, scale), vanillaAiming(lvl, 1) * scale)
end
checkNear("aimingXpAmount(Aiming 4) = 1.35", RadArchery.aimingXpAmount(4, 1, scale), 1.35)
checkNear("aimingXpAmount(Aiming 5) = 0.5", RadArchery.aimingXpAmount(5, 1, scale), 0.5)
checkNear("aimingXpAmount(-3) clamps to 0", RadArchery.aimingXpAmount(-3, 1, scale),
          vanillaAiming(0, scale))
checkNear("aimingXpAmount(99) clamps to 10", RadArchery.aimingXpAmount(99, 1, scale),
          vanillaAiming(10, scale))
checkNear("aimingXpAmount(nil) reads as 0", RadArchery.aimingXpAmount(nil, 1, scale),
          vanillaAiming(0, scale))

print("Slingshot Uses Aiming -- the pure fold (script values back):")
if sl == nil or sl.HitChance == nil or marble == nil or sl.AimingPerkHitChanceModifier == nil then
    fail("slingshotAimingStats", "script or marble row missing -- the fold block cannot run")
else
    local hit, crit, range, ph, pc, pr, pa =
        RadArchery.slingshotAimingStats("RadSlingshot", marble.hitBonus, marble.rangeMulti)
    check("ON hit = script HitChance + marble hitBonus", hit, sl.HitChance + marble.hitBonus)
    check("ON crit = script CriticalChance", crit, sl.CriticalChance)
    checkNear("ON range = script MaxRange x marble rangeMulti", range,
              sl.MaxRange * marble.rangeMulti)
    checkNear("ON AimingPerkHitChanceModifier = script", ph, sl.AimingPerkHitChanceModifier)
    checkNear("ON AimingPerkCritModifier = script", pc, sl.AimingPerkCritModifier)
    checkNear("ON AimingPerkRangeModifier = script", pr, sl.AimingPerkRangeModifier)
    checkNear("ON AimingPerkMinAngleModifier = script", pa, sl.AimingPerkMinAngleModifier)
    -- 95 is the engine's hit-chance cap (CombatConfigKey.java:28); above it min() would bite.
    check("hit + 10 x AimingPerkHitChanceModifier <= 95 (CombatConfigKey.java:28), so min() is the identity",
          type(hit) == "number" and hit + 10 * ph <= 95, true)
    local bh, bc, br = RadArchery.slingshotAimingStats("RadSlingshot", 0, 1.0)
    check("bare hit = script HitChance", bh, sl.HitChance)
    check("bare crit = script CriticalChance", bc, sl.CriticalChance)
    checkNear("bare range = script MaxRange", br, sl.MaxRange)
    check("unknown type -> nil", RadArchery.slingshotAimingStats("RadCrudeCarvedBow", 0, 1.0), nil)
    check("nil type -> nil", RadArchery.slingshotAimingStats(nil, 0, 1.0), nil)
    checkNear("ON range = today's Archery-0 range", range,
              RadArchery.effectiveBowRange("RadSlingshot", 0, marble.rangeMulti))

    print("Slingshot Uses Aiming -- head shots to kill under either skill:")
    local HP = 150
    local function onAt(lvl)
        return RadArchery.slingshotHeadShotsToKill("RadSlingshot", sl.MinDamage, sl.MaxDamage, lvl,
            true, marble.damageMulti, marble.critMulti, HP)
    end
    local function offAt(lvl)
        return RadArchery.slingshotHeadShotsToKill("RadSlingshot", sl.MinDamage, sl.MaxDamage, lvl,
            false, marble.damageMulti, marble.critMulti, HP)
    end
    for lvl = 0, 10 do
        checkNear("OFF head shots A" .. lvl .. " = headShotsToKill", offAt(lvl),
                  RadArchery.headShotsToKill(sl.MinDamage, sl.MaxDamage, slScaling.crit, lvl,
                      marble.damageMulti, marble.critMulti, HP))
    end
    checkNear("ON at level 0 = OFF at level 0", onAt(0), offAt(0))
    check("ON at level 10 <= OFF at level 10 (crit 64 vs 34)",
          type(onAt(10)) == "number" and onAt(10) <= offAt(10), true)
    check("slingshotHeadShotsToKill unknown type -> nil",
          RadArchery.slingshotHeadShotsToKill("RadCrudeCarvedBow", sl.MinDamage, sl.MaxDamage, 0,
              true, marble.damageMulti, marble.critMulti, HP), nil)
end

print("Slingshot -- the marble row:")
if marble == nil then
    fail("SlingshotAmmo.marble", "missing")
else
    check("marble groundOnly", marble.groundOnly, true)
    check("marble has no broken twin", marble.broken, nil)
    check("marble has no sandboxKey", marble.sandboxKey, nil)
    check("marble is not in ArrowByItemKey", RadArchery.ArrowByItemKey[marble.item], nil)
    check("marble is not in BoltByItemKey", RadArchery.BoltByItemKey[marble.item], nil)
    local inBowArrows = false
    for _, entry in pairs(RadArchery.BowArrows) do
        if entry.item == marble.item then inBowArrows = true end
    end
    check("marble is not a BowArrows row", inBowArrows, false)
    check("marble critMulti >= 2.0", type(marble.critMulti) == "number" and marble.critMulti >= 2.0,
          true)
    local rf = io.open(here .. "/../42/media/registries.lua", "r")
    local rtext = rf and rf:read("*a") or ""
    if rf then rf:close() end
    local needle = 'AmmoType.register("' .. marble.ammoType .. '", "' .. marble.item .. '")'
    check("marble ammoType registered in registries.lua",
          rtext:find(needle, 1, true) ~= nil, true)
end

-- The PRIMER (2026-10-25-shotgun-primers-plan.md): "never kills in practice", pinned to the
-- model with the real head-shot curve -- 140+ mean head shots at every Archery level (146.7 at A10).
local function readText(relPath)
    local f = io.open(here .. "/../42/media/scripts/" .. relPath, "r")
    if f == nil then return nil end
    local text = f:read("*a")
    f:close()
    return text
end

print("Slingshot -- the primer row:")
local primer = RadArchery.SlingshotAmmo and RadArchery.SlingshotAmmo.primer
if primer == nil or marble == nil or sl == nil or sl.MinDamage == nil or slScaling == nil then
    fail("SlingshotAmmo.primer", "row, marble row or slingshot script missing")
else
    check("primer damageMulti = 0.06", primer.damageMulti, 0.06)
    check("primer critMulti >= 2.0", type(primer.critMulti) == "number" and primer.critMulti >= 2.0,
          true)
    check("primer rangeMulti = 1.0", primer.rangeMulti, 1.0)
    check("primer hitBonus = 2", primer.hitBonus, 2)
    check("primer ammoType", primer.ammoType, "radarchery:shotgun_primer")
    check("primer has no sandboxKey", primer.sandboxKey, nil)
    check("primer has no broken twin", primer.broken, nil)
    check("primer bang", primer.bang, true)
    check("primer is not in ArrowByItemKey", RadArchery.ArrowByItemKey[primer.item], nil)
    check("primer is not in BoltByItemKey", RadArchery.BoltByItemKey[primer.item], nil)
    local inBowArrows = false
    for _, entry in pairs(RadArchery.BowArrows) do
        if entry.item == primer.item then inBowArrows = true end
    end
    check("primer is not a BowArrows row", inBowArrows, false)
    local rf = io.open(here .. "/../42/media/registries.lua", "r")
    local rtext = rf and rf:read("*a") or ""
    if rf then rf:close() end
    local needle = 'AmmoType.register("' .. primer.ammoType .. '", "' .. primer.item .. '")'
    check("primer ammoType registered in registries.lua",
          rtext:find(needle, 1, true) ~= nil, true)

    print("Slingshot -- primer head shots to kill (mean hp 195; best = max roll, hp 180):")
    local hpN = RadArchery.ZombieHealthNormal
    for lvl = 0, 10 do
        local mean = RadArchery.headShotsToKill(sl.MinDamage, sl.MaxDamage, slScaling.crit, lvl,
            primer.damageMulti, primer.critMulti, hpN.mean)
        local best = RadArchery.headShotsToKill(sl.MaxDamage, sl.MaxDamage, slScaling.crit, lvl,
            primer.damageMulti, primer.critMulti, hpN.min)
        print(string.format("      A%-2d  mean %6.1f  best %6.1f", lvl, mean or -1, best or -1))
        check("A" .. lvl .. " mean head shots >= 140",
              type(mean) == "number" and math.ceil(mean) >= 140, true)
        check("A" .. lvl .. " best head shots >= 115",
              type(best) == "number" and math.ceil(best) >= 115, true)
    end
    check("primer damageMulti x 20 <= marble damageMulti",
          primer.damageMulti * 20 <= marble.damageMulti, true)
end

-- The bang profile: the audit's item regex skips PrimerBangItem (capital I), so its declaration
-- and its instant, noise-only shape are guarded here. OBSOLETE drops the script at load.
print("Slingshot -- the primer's bang script:")
local bang = readText("ammo/Primer_Bang.txt")
if bang == nil then
    fail("Primer_Bang.txt", "not found")
else
    check("declares item RadPrimerBang", bang:find("\n%s*item%s+RadPrimerBang%s") ~= nil, true)
    check("PrimerBangItem = Base.RadPrimerBang", RadArchery.PrimerBangItem, "Base.RadPrimerBang")
    check("NoiseRange = 30", tonumber(bang:match("\n%s*NoiseRange%s*=%s*([%d%.]+)")), 30)
    local sound = bang:match("\n%s*ExplosionSound%s*=%s*([%w_]+)")
    check("ExplosionSound is non-empty", sound ~= nil and sound ~= "", true)
    check("ItemType = base:weapon", bang:find("\n%s*ItemType%s*=%s*base:weapon") ~= nil, true)
    local lower = bang:lower()
    for _, key in ipairs({ "explosionTimer", "sensorRange", "canBeRemote", "CanBeReused",
                           "explosionDuration", "explosionRange", "smokeRange", "noiseDuration",
                           "placedSprite", "remoteController", "triggerExplosionTimer",
                           "OBSOLETE" }) do
        check("no " .. key .. " key", lower:find("\n%s*" .. key:lower() .. "%s*=") ~= nil, false)
    end
    local fireRange = bang:match("\n%s*FireRange%s*=%s*([%d%.]+)")
    check("any FireRange is 0", fireRange == nil or tonumber(fireRange) == 0, true)
end

print("Slingshot -- the primer and pack scripts:")
local primerText = readText("ammo/Primer_Shotgun.txt")
local packText = readText("ammo/Pack_Primer.txt")
if primerText == nil or packText == nil then
    fail("Primer_Shotgun.txt / Pack_Primer.txt", "not found")
else
    check("declares item RadShotgunPrimer",
          primerText:find("\n%s*item%s+RadShotgunPrimer%s") ~= nil, true)
    check("primer has no Tags line", primerText:find("\n%s*Tags%s*=") ~= nil, false)
    check("primer Weight = 0.005",
          tonumber(primerText:match("\n%s*Weight%s*=%s*([%d%.]+)")), 0.005)
    check("declares item RadShotgunPrimerPack",
          packText:find("\n%s*item%s+RadShotgunPrimerPack%s") ~= nil, true)
    check("pack has no Tags line", packText:find("\n%s*Tags%s*=") ~= nil, false)
    local packWeight = tonumber(packText:match("\n%s*Weight%s*=%s*([%d%.]+)"))
    check("pack Weight < 20 x 0.005", type(packWeight) == "number" and packWeight < 20 * 0.005,
          true)
end

-- The BEARING and the ROCK (2026-10-26-slingshot-ammo-tiers-plan.md): one tier either side of
-- the marble, felt in head shots. Pinned with the real headShotsToKill, as the marble and primer.
print("Slingshot -- the bearing and the rock rows:")
local bearing = RadArchery.SlingshotAmmo and RadArchery.SlingshotAmmo.bearing
local rock = RadArchery.SlingshotAmmo and RadArchery.SlingshotAmmo.rock
if bearing == nil or rock == nil or marble == nil or sl == nil or sl.MinDamage == nil
   or slScaling == nil then
    fail("SlingshotAmmo.bearing / rock", "row, marble row or slingshot script missing")
else
    check("bearing damageMulti = 2.7", bearing.damageMulti, 2.7)
    check("rock damageMulti = 1.6", rock.damageMulti, 1.6)
    local rf = io.open(here .. "/../42/media/registries.lua", "r")
    local rtext = rf and rf:read("*a") or ""
    if rf then rf:close() end
    for _, case in ipairs({ { "bearing", bearing, "radarchery:ball_bearing" },
                            { "rock", rock, "radarchery:slingshot_rock" } }) do
        local name, row, ammoType = case[1], case[2], case[3]
        check(name .. " critMulti >= 2.0",
              type(row.critMulti) == "number" and row.critMulti >= 2.0, true)
        check(name .. " rangeMulti = 1.0", row.rangeMulti, 1.0)
        check(name .. " hitBonus = 2", row.hitBonus, 2)
        check(name .. " groundOnly", row.groundOnly, true)
        check(name .. " nockedDisplay", row.nockedDisplay, "Base.RadNockedMarble")
        check(name .. " launcher", row.launcher, "slingshot")
        check(name .. " has no sandboxKey", row.sandboxKey, nil)
        check(name .. " has no broken twin", row.broken, nil)
        check(name .. " has no bang", row.bang, nil)
        check(name .. " has no detonates", row.detonates, nil)
        check(name .. " is not in ArrowByItemKey", RadArchery.ArrowByItemKey[row.item], nil)
        check(name .. " is not in BoltByItemKey", RadArchery.BoltByItemKey[row.item], nil)
        local inBowArrows = false
        for _, entry in pairs(RadArchery.BowArrows) do
            if entry.item == row.item then inBowArrows = true end
        end
        check(name .. " is not a BowArrows row", inBowArrows, false)
        check(name .. " ammoType", row.ammoType, ammoType)
        local needle = 'AmmoType.register("' .. row.ammoType .. '", "' .. row.item .. '")'
        check(name .. " ammoType registered in registries.lua",
              rtext:find(needle, 1, true) ~= nil, true)
    end
    check("rock < marble < bearing (damageMulti)",
          rock.damageMulti < marble.damageMulti and marble.damageMulti < bearing.damageMulti, true)

    local function hs(minD, maxD, lvl, row, hp)
        return RadArchery.headShotsToKill(minD, maxD, slScaling.crit, lvl, row.damageMulti,
                                          row.critMulti, hp)
    end
    local function within(v, lo, hi) return type(v) == "number" and v >= lo and v <= hi end
    print("Slingshot -- rock / marble / bearing head shots (mean hp 195; best = max roll, hp 180):")
    local hpN = RadArchery.ZombieHealthNormal
    for lvl = 0, 10 do
        local r = hs(sl.MinDamage, sl.MaxDamage, lvl, rock, hpN.mean)
        local m = hs(sl.MinDamage, sl.MaxDamage, lvl, marble, hpN.mean)
        local b = hs(sl.MinDamage, sl.MaxDamage, lvl, bearing, hpN.mean)
        local rBest = hs(sl.MaxDamage, sl.MaxDamage, lvl, rock, hpN.min)
        local bBest = hs(sl.MaxDamage, sl.MaxDamage, lvl, bearing, hpN.min)
        if type(r) ~= "number" or type(m) ~= "number" or type(b) ~= "number"
           or type(rBest) ~= "number" or type(bBest) ~= "number" then
            fail("A" .. lvl .. " tier head shots", "headShotsToKill returned a non-number")
        else
            print(string.format("      A%-2d  rock %.2f  marble %.2f  bearing %.2f  (best %.2f / %.2f)",
                                lvl, r, m, b, rBest, bBest))
            check("A" .. lvl .. " ceil rock > marble > bearing",
                  math.ceil(r) > math.ceil(m) and math.ceil(m) > math.ceil(b), true)
            check("A" .. lvl .. " rock - marble >= 1.0", r - m >= 1.0, true)
            check("A" .. lvl .. " marble - bearing >= 0.5", m - b >= 0.5, true)
            check("A" .. lvl .. " rock ceil in [6, 8]", within(math.ceil(r), 6, 8), true)
            check("A" .. lvl .. " bearing ceil in [4, 5]", within(math.ceil(b), 4, 5), true)
            check("A" .. lvl .. " best rock ceil in [5, 6]", within(math.ceil(rBest), 5, 6), true)
            check("A" .. lvl .. " best bearing ceil in [3, 4]", within(math.ceil(bBest), 3, 4), true)
        end
    end
    print("Slingshot -- rock / bearing head shots, hp 150 as the marble's pin:")
    for lvl = 0, 10 do
        local rT = hs(sl.MinDamage, sl.MaxDamage, lvl, rock, 150)
        local rB = hs(sl.MaxDamage, sl.MaxDamage, lvl, rock, 150)
        local rW = hs(sl.MinDamage, sl.MinDamage, lvl, rock, 150)
        local bT = hs(sl.MinDamage, sl.MaxDamage, lvl, bearing, 150)
        local bB = hs(sl.MaxDamage, sl.MaxDamage, lvl, bearing, 150)
        local bW = hs(sl.MinDamage, sl.MinDamage, lvl, bearing, 150)
        if type(rT) ~= "number" or type(rB) ~= "number" or type(rW) ~= "number"
           or type(bT) ~= "number" or type(bB) ~= "number" or type(bW) ~= "number" then
            fail("A" .. lvl .. " hp 150 tier head shots", "headShotsToKill returned a non-number")
        else
            print(string.format("      A%-2d  rock %.2f (%.2f..%.2f)  bearing %.2f (%.2f..%.2f)",
                                lvl, rT, rB, rW, bT, bB, bW))
            check("A" .. lvl .. " rock typical ceil in {5, 6}", within(math.ceil(rT), 5, 6), true)
            check("A" .. lvl .. " rock best/worst ceil in [4, 7]",
                  within(math.ceil(rB), 4, 7) and within(math.ceil(rW), 4, 7), true)
            check("A" .. lvl .. " bearing typical ceil in {3, 4}", within(math.ceil(bT), 3, 4), true)
            check("A" .. lvl .. " bearing best/worst ceil in [3, 4]",
                  within(math.ceil(bB), 3, 4) and within(math.ceil(bW), 3, 4), true)
        end
    end
end

-- The new scripts. A Tags line on any of them is a promise to every recipe that matches it:
-- base:stone / base:hammerstone on the rock would feed vanilla masonry and hammer recipes.
print("Slingshot -- the bearing, pack and rock scripts, and the chisel recipe:")
local function stripComments(text) return (text:gsub("/%*.-%*/", "")) end
local bearingText = readText("ammo/Bearing_Steel.txt")
local bearingPackText = readText("ammo/Pack_Bearing.txt")
local rockText = readText("ammo/Rock_Slingshot.txt")
local rockRecipe = readText("crafting/RadArcherySlingshotRecipes.txt")
if bearingText == nil or bearingPackText == nil or rockText == nil or rockRecipe == nil then
    fail("Bearing_Steel / Pack_Bearing / Rock_Slingshot / RadArcherySlingshotRecipes", "not found")
else
    check("declares item RadBallBearing",
          bearingText:find("\n%s*item%s+RadBallBearing%s") ~= nil, true)
    check("bearing Weight = 0.02",
          tonumber(bearingText:match("\n%s*Weight%s*=%s*([%d%.]+)")), 0.02)
    check("bearing has no Tags line", bearingText:find("\n%s*Tags%s*=") ~= nil, false)
    check("declares item RadBallBearingPack",
          bearingPackText:find("\n%s*item%s+RadBallBearingPack%s") ~= nil, true)
    check("bearing pack has no Tags line", bearingPackText:find("\n%s*Tags%s*=") ~= nil, false)
    local bpWeight = tonumber(bearingPackText:match("\n%s*Weight%s*=%s*([%d%.]+)"))
    check("bearing pack Weight < 20 x 0.02", type(bpWeight) == "number" and bpWeight < 20 * 0.02,
          true)
    check("bearing pack DoubleClickRecipe = RadArcheryOpenBallBearingPack",
          bearingPackText:find("\n%s*DoubleClickRecipe%s*=%s*RadArcheryOpenBallBearingPack%s*,")
              ~= nil, true)
    local rockCode = stripComments(rockText)
    check("declares item RadSlingshotRock",
          rockText:find("\n%s*item%s+RadSlingshotRock%s") ~= nil, true)
    check("rock Icon = Rock", rockText:find("\n%s*Icon%s*=%s*Rock%s*,") ~= nil, true)
    check("rock has no Tags line", rockText:find("\n%s*Tags%s*=") ~= nil, false)
    check("rock code names no base:stone", rockCode:find("base:stone", 1, true) ~= nil, false)
    check("rock code names no base:hammerstone",
          rockCode:find("base:hammerstone", 1, true) ~= nil, false)
    check("rock model block on the vanilla Stone mesh",
          rockCode:find("\n%s*model%s+RadSlingshotRock%s") ~= nil
          and rockCode:find("mesh%s*=%s*WorldItems/Stone%s*,") ~= nil, true)

    local recipeCode = stripComments(rockRecipe)
    check("declares craftRecipe ChiselSlingshotRocks",
          recipeCode:find("\n%s*craftRecipe%s+ChiselSlingshotRocks%s") ~= nil, true)
    for _, tag in ipairs({ "base:carpentrychisel", "base:masonschisel", "base:metalworkingchisel",
                           "base:crudechisel" }) do
        check("recipe takes " .. tag, recipeCode:find(tag, 1, true) ~= nil, true)
    end
    check("recipe keeps the chisel", recipeCode:find("mode:keep", 1, true) ~= nil, true)
    check("recipe wears the chisel (MayDegradeLight)",
          recipeCode:find("MayDegradeLight", 1, true) ~= nil, true)
    check("recipe takes [Base.Stone2]", recipeCode:find("[Base.Stone2]", 1, true) ~= nil, true)
    check("recipe makes item 5 Base.RadSlingshotRock",
          recipeCode:find("item 5 Base.RadSlingshotRock", 1, true) ~= nil, true)
    check("recipe has no xpAward", recipeCode:find("xpAward", 1, true) ~= nil, false)
    check("recipe has no SkillRequired", recipeCode:find("SkillRequired", 1, true) ~= nil, false)
    check("recipe is not Fletching", recipeCode:find("Fletching", 1, true) ~= nil, false)
    check("recipe takes no tags[base:stone",
          recipeCode:find("tags[base:stone", 1, true) ~= nil, false)
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
