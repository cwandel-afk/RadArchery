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
        check("m = 1.0 facing: 1 head shot (the MSR7T)", rifle(RadArchery.HeadHitFactor, 1.0), 1)
        -- The offline proof that the report which started the retune needs no sync bug.
        check("m = 1.0 from the side = 2 body shots: the observation that started this",
              rifle(1.0, RadArchery.NotFacingBonus), 2)
        check("m = 1.0 from the side: 1 head shot",
              rifle(RadArchery.HeadHitFactor, RadArchery.NotFacingBonus), 1)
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
    local head = (boltShots(m, RadArchery.HeadHitFactor, 1.0))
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
                         and (boltShots(m * f, RadArchery.HeadHitFactor, 1.0)) == head, true)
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
        local loHead = boltShots(lo.damageMulti, RadArchery.HeadHitFactor, 1.0)
        local hiHead = boltShots(hi.damageMulti, RadArchery.HeadHitFactor, 1.0)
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

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
