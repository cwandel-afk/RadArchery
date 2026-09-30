-- Shared registry for RadArchery. The archery client handlers read these tables and
-- never need to change when you add a bow or arrow — just edit the data here.
--

RadArchery = RadArchery or {}

-- Development flag. Ships false. True also runs the loot audit on world init; see loot.md.
RadArchery.Debug = false

-- The eight arrows. hitBonus is applied by RadArcheryAiming.lua, not here (mod-inventory.md).

-- `broken` is read ONLY by the loss branch; those items are untagged so nothing can nock one.
RadArchery.BowArrows = {
    carved  = { ammoType = "radarchery:carved_arrow",        item = "Base.CarvedArrow",        recoverChance = 25, sandboxKey = "CarvedArrowRecovery",       damageMulti = 0.1, critMulti = 2.0, rangeMulti = 0.5, hitBonus = 0, nockedDisplay = "Base.NockedArrowCarved", broken = "Base.BrokenCarvedArrow" },
    fine    = { ammoType = "radarchery:fine_carved_arrow",   item = "Base.FineCarvedArrow",    recoverChance = 40, sandboxKey = "FineCarvedArrowRecovery",   damageMulti = 0.4, critMulti = 2.0, rangeMulti = 0.7, hitBonus = 3, nockedDisplay = "Base.NockedArrowHunting", broken = "Base.BrokenFineCarvedArrow" },
    stone   = { ammoType = "radarchery:stone_tipped_arrow",  item = "Base.StoneTippedArrow",   recoverChance = 50, sandboxKey = "StoneTippedArrowRecovery",  damageMulti = 1.4, critMulti = 2.4, rangeMulti = 1.0, hitBonus = 3, nockedDisplay = "Base.NockedArrowStoneTipped", broken = "Base.BrokenStoneTippedArrow" },
    bone    = { ammoType = "radarchery:bone_tipped_arrow",   item = "Base.BoneTippedArrow",    recoverChance = 50, sandboxKey = "BoneTippedArrowRecovery",   damageMulti = 1.4, critMulti = 2.4, rangeMulti = 1.0, hitBonus = 3, nockedDisplay = "Base.NockedArrowBoneTipped", broken = "Base.BrokenBoneTippedArrow" },
    tipped  = { ammoType = "radarchery:tipped_carved_arrow", item = "Base.TippedCarvedArrow",  recoverChance = 55, sandboxKey = "TippedCarvedArrowRecovery", damageMulti = 1.0, critMulti = 2.2, rangeMulti = 1.0, hitBonus = 3, nockedDisplay = "Base.NockedArrowTippedCarved", broken = "Base.BrokenTippedCarvedArrow" },
    hunting = { ammoType = "radarchery:hunting_arrow",       item = "Base.CarbonHuntingArrow", recoverChance = 90, sandboxKey = "HuntingArrowRecovery",      damageMulti = 2.0, critMulti = 2.6, rangeMulti = 1.1, hitBonus = 5, nockedDisplay = "Base.NockedArrowCarbon", broken = "Base.BrokenCarbonHuntingArrow" },
    bodkin    = { ammoType = "radarchery:bodkin_arrow",    item = "Base.BodkinArrow",    recoverChance = 75, sandboxKey = "BodkinArrowRecovery",    damageMulti = 1.8, critMulti = 2.6, rangeMulti = 1.0, hitBonus = 4, nockedDisplay = "Base.NockedArrowBodkin", broken = "Base.BrokenBodkinArrow" },
    broadhead = { ammoType = "radarchery:broadhead_arrow", item = "Base.BroadheadArrow", recoverChance = 65, sandboxKey = "BroadheadArrowRecovery", damageMulti = 2.0, critMulti = 2.6, rangeMulti = 1.0, hitBonus = 4, nockedDisplay = "Base.NockedArrowBroadhead", broken = "Base.BrokenBroadheadArrow" },
    bodkinMFD    = { ammoType = "radarchery:bodkin_mfd_arrow",    item = "Base.RadBulletPointCarbonArrow", recoverChance = 90, sandboxKey = "BodkinArrowMFDRecovery",    damageMulti = 2.1, critMulti = 2.6, rangeMulti = 1.1, hitBonus = 5, nockedDisplay = "Base.RadNockedArrowCarbonBulletPoint", broken = "Base.RadBrokenBulletPointCarbonArrow" },
    broadheadMFD = { ammoType = "radarchery:broadhead_mfd_arrow", item = "Base.RadBroadheadCarbonArrow", recoverChance = 85, sandboxKey = "BroadheadArrowMFDRecovery", damageMulti = 2.2, critMulti = 2.6, rangeMulti = 1.1, hitBonus = 5, nockedDisplay = "Base.RadNockedArrowCarbonBroadhead", broken = "Base.RadBrokenBroadheadCarbonArrow" },
}

-- Keyed by entry.item, NOT ammoType: getAmmoType() returns an OBJECT and would miss silently.
RadArchery.ArrowByItemKey = {}
for _, entry in pairs(RadArchery.BowArrows) do
    RadArchery.ArrowByItemKey[entry.item] = entry
end

-- What is nocked, or the sticky choice while empty. ONE key, NEVER cleared (arrow-nocking.md).
function RadArchery.loadedArrow(weapon)
    if weapon == nil then return nil end

    local md = weapon.getModData and weapon:getModData()
    local key = md and md.RadArchery_loadedArrow
    if type(key) == "string" then
        local entry = RadArchery.ArrowByItemKey[key]
        if entry ~= nil then return entry end
    end

    -- getItemKey() is the stable string identity; the raw object misses silently every call.
    local at = weapon.getAmmoType and weapon:getAmmoType()
    if at ~= nil then
        local entry = RadArchery.ArrowByItemKey[at:getItemKey()]
        if entry ~= nil then return entry end
    end

    -- Fletched, not legacy carved: 0.0 was inert, a 0.4x multiplier is not (bow-damage-model.md).
    return RadArchery.BowArrows.fine
end

-- Matched by both doors -- rename this and RadArcheryNockAction's derive() string together.
RadArchery.NockActionType = "RadArcheryNockAction"
RadArchery.UnnockActionType = "RadArcheryUnnockAction"

-- CALL ONLY from inside a closure -- ISTimedActionQueue is a lua/client global, nil on a server.
function RadArchery.actionQueued(character, actionType)
    return character ~= nil and ISTimedActionQueue ~= nil
        and ISTimedActionQueue.hasActionType(character, actionType)
end

-- The ladder is deliberately NOT ascending, and every value must match its sandbox default.

-- carved and tipped SHARE a mesh; carved is the weakest row in the table (bow-damage-model.md).

-- Auto-pick order while the bow is empty; first carried match wins, and the LAST is the fallback.
RadArchery.BowArrowPreference = { "broadheadMFD", "bodkinMFD", "hunting", "bodkin", "broadhead", "stone", "bone", "tipped", "fine", "carved" }

-- Effective recovery percent. THE FALLBACK IS THE WHOLE POINT -- 0% looks exactly like a bug.
function RadArchery.getRecoverChance(entry)
    if entry == nil then return 0 end
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and entry.sandboxKey and vars[entry.sandboxKey]
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 100 then return 100 end
        return value
    end
    return entry.recoverChance
end

-- Every bow item type the handlers gate on. ADD EVERY NEW BOW (mod-inventory.md).
RadArchery.Bows = {
    CrudeCarvedBow         = true,
    CarvedBow              = true,
    FineCarvedBow          = true,
    RadRecurveBow             = true,
    RadHornBow                = true,
    CompoundBowRed         = true,
    CompoundBowBlue        = true,
    CompoundBowGreen       = true,
    CompoundBowTan         = true,
    CompoundBowWhite       = true,
    CompoundBowBlack       = true,
    CompoundBowYellow      = true,
    CompoundBowPink        = true,
    CompoundBowHeavyRed    = true,
    CompoundBowHeavyBlue   = true,
    CompoundBowHeavyGreen  = true,
    CompoundBowHeavyTan    = true,
    CompoundBowHeavyWhite  = true,
    CompoundBowHeavyBlack  = true,
    CompoundBowHeavyYellow = true,
    CompoundBowHeavyPink   = true,
}

-- Synthetic knowledge markers -- never a real craftRecipe name. bowyer-magazines.md.
RadArchery.BowyerMag1Marker = "RadArcheryBowyerMag1Learned"
RadArchery.BowyerMag2Marker = "RadArcheryBowyerMag2Learned"

-- nil knownList (character unavailable) reads as "has not read this magazine" -- always boolean.
function RadArchery.isBowyerMag1Known(knownList)
    return knownList ~= nil and knownList:contains(RadArchery.BowyerMag1Marker)
end

function RadArchery.isBowyerMag2Known(knownList)
    return knownList ~= nil and knownList:contains(RadArchery.BowyerMag2Marker)
end

-- Visible until magazine 1 known. nil -> not known -> true (pre-magazine default).
function RadArchery.bowyerSlowSingleVisible(knownList)
    return not RadArchery.isBowyerMag1Known(knownList)
end

-- Visible once magazine 1 known. nil -> false (hidden) -- bowyer-magazines.md explains why safe.
function RadArchery.bowyerFastSingleVisible(knownList)
    return RadArchery.isBowyerMag1Known(knownList)
end

-- Visible once magazine 2 known, until magazine 1 is ALSO known.
function RadArchery.bowyerShortcutSlowVisible(knownList)
    return RadArchery.isBowyerMag2Known(knownList) and not RadArchery.isBowyerMag1Known(knownList)
end

-- Visible only once BOTH magazines known.
function RadArchery.bowyerShortcutFastVisible(knownList)
    return RadArchery.isBowyerMag1Known(knownList) and RadArchery.isBowyerMag2Known(knownList)
end

-- Engine-object glue, not unit tested -- only a nil character yields nil; a missing method errors.
local function radArcheryKnownListOf(character)
    return character and character:getKnownRecipes() or nil
end

-- OnAddToMenu: ONE table argument (LuaManager.java callLuaBool). bowyer-magazines.md.
function RadArcheryBowyerSlowSingleMenuGate(params)
    return RadArchery.bowyerSlowSingleVisible(radArcheryKnownListOf(params and params.player))
end

-- OnTest: TWO positional arguments (item, character) -- CraftRecipe.java:1010,1027.
function RadArcheryBowyerSlowSingleTestGate(inventoryItem, character)
    return RadArchery.bowyerSlowSingleVisible(radArcheryKnownListOf(character))
end

function RadArcheryBowyerFastSingleMenuGate(params)
    return RadArchery.bowyerFastSingleVisible(radArcheryKnownListOf(params and params.player))
end

function RadArcheryBowyerFastSingleTestGate(inventoryItem, character)
    return RadArchery.bowyerFastSingleVisible(radArcheryKnownListOf(character))
end

function RadArcheryBowyerShortcutSlowMenuGate(params)
    return RadArchery.bowyerShortcutSlowVisible(radArcheryKnownListOf(params and params.player))
end

function RadArcheryBowyerShortcutSlowTestGate(inventoryItem, character)
    return RadArchery.bowyerShortcutSlowVisible(radArcheryKnownListOf(character))
end

function RadArcheryBowyerShortcutFastMenuGate(params)
    return RadArchery.bowyerShortcutFastVisible(radArcheryKnownListOf(params and params.player))
end

function RadArcheryBowyerShortcutFastTestGate(inventoryItem, character)
    return RadArchery.bowyerShortcutFastVisible(radArcheryKnownListOf(character))
end

-- Bow type -> the WeaponReloadType value the nock action forces, which selects LoadBow.xml.
RadArchery.BowReloadAnim = {
    CrudeCarvedBow         = "bownock",
    CarvedBow              = "bownock",
    FineCarvedBow          = "bownock",
    RadRecurveBow             = "bownock",
    RadHornBow                = "bownock",
    CompoundBowRed         = "bownock",
    CompoundBowBlue        = "bownock",
    CompoundBowGreen       = "bownock",
    CompoundBowTan         = "bownock",
    CompoundBowWhite       = "bownock",
    CompoundBowBlack       = "bownock",
    CompoundBowYellow      = "bownock",
    CompoundBowPink        = "bownock",
    CompoundBowHeavyRed    = "bownock",
    CompoundBowHeavyBlue   = "bownock",
    CompoundBowHeavyGreen  = "bownock",
    CompoundBowHeavyTan    = "bownock",
    CompoundBowHeavyWhite  = "bownock",
    CompoundBowHeavyBlack  = "bownock",
    CompoundBowHeavyYellow = "bownock",
    CompoundBowHeavyPink   = "bownock",
}

-- BOW NOCK SPEED: target durations in MILLISECONDS, speed derived from them (reload-speed.md).
RadArchery.BowNockMs = {
    CrudeCarvedBow         = 1368,
    CarvedBow              = 1420,
    FineCarvedBow          = 1438,

    RadRecurveBow             = 1460,
    RadHornBow                = 1500,

    CompoundBowRed         = 1486,
    CompoundBowBlue        = 1486,
    CompoundBowGreen       = 1486,
    CompoundBowTan         = 1486,
    CompoundBowWhite       = 1486,
    CompoundBowBlack       = 1486,
    CompoundBowYellow      = 1486,
    CompoundBowPink        = 1486,

    CompoundBowHeavyRed    = 1550,
    CompoundBowHeavyBlue   = 1550,
    CompoundBowHeavyGreen  = 1550,
    CompoundBowHeavyTan    = 1550,
    CompoundBowHeavyWhite  = 1550,
    CompoundBowHeavyBlack  = 1550,
    CompoundBowHeavyYellow = 1550,
    CompoundBowHeavyPink   = 1550,
}

-- Length of Bob_RadReload_Bow; reload-timing-audit.py re-derives it from the .glb.
RadArchery.NockClipMs = 1133

-- Visually inert, but load-bearing for TIMING: dropping it shifts every duration 200 ms.
RadArchery.NockBlendOutMs = 200

-- Archery's payoff: +2.7% speed per level, so 1.27x at level 10.
RadArchery.NockArcheryPerLevel = 0.12

-- Panic's cost, MULTIPLICATIVE unlike vanilla's flat subtraction -- our band is narrower.
RadArchery.NockPanicPerLevel = 0.05

-- A worn quiver's bonus; vanilla's own ammo-strap check is dead code for bows (reload-speed.md).
RadArchery.NockQuiverBonus = 1.15

-- Floor on the composite factor: a non-positive duration fires every server tick, not once.
RadArchery.NockFactorFloor = 0.25

-- PURE, and nil for an unknown bow so the caller falls back to vanilla (reload-speed.md).
function RadArchery.bowNockMs(bowType, archeryLevel, panicLevel, hasQuiver)
    local base = bowType and RadArchery.BowNockMs[bowType]
    if type(base) ~= "number" then return nil end

    local function clamp(value, lo, hi)
        if type(value) ~= "number" then return lo end
        if value < lo then return lo end
        if value > hi then return hi end
        return value
    end

    local factor = (1 + clamp(archeryLevel, 0, 10) * RadArchery.NockArcheryPerLevel)
                 * (1 - clamp(panicLevel, 0, 4) * RadArchery.NockPanicPerLevel)
    if hasQuiver then
        factor = factor * RadArchery.NockQuiverBonus
    end
    if factor < RadArchery.NockFactorFloor then
        factor = RadArchery.NockFactorFloor
    end

    return base / factor
end

-- THIS IS WHY THE TABLE IS IN MILLISECONDS: deriving speed cancels the blend term at every speed.
function RadArchery.bowNockSpeed(ms)
    if type(ms) ~= "number" or ms <= 0 then return 1.0 end
    return RadArchery.NockClipMs / (ms + RadArchery.NockBlendOutMs)
end

-- Writes the anim variable and returns the duration. wornQuiver resolves at CALL TIME (cycle).
function RadArchery.setBowNockSpeed(character, gun)
    if character == nil or character.getPerkLevel == nil then return nil end

    local archery = 0
    if Perks and Perks.Archery then
        archery = character:getPerkLevel(Perks.Archery)
    end

    local ms = RadArchery.bowNockMs(
        gun and gun:getType(),
        archery,
        character:getMoodles():getMoodleLevel(MoodleType.PANIC),
        RadArchery.wornQuiver(character) ~= nil)
    if ms == nil then return nil end

    local speed = RadArchery.bowNockSpeed(ms)
    character:setVariable("ReloadSpeed", speed)

        -- Keep this: the two causes need opposite fixes and look identical (reload-speed.md).
    if RadArchery.Debug then
        print(string.format(
            "[RadArchery] nock %s: Archery %d, panic %d, quiver %s -> %.0f ms, ReloadSpeed %.2f",
            tostring(gun and gun:getType()), archery,
            character:getMoodles():getMoodleLevel(MoodleType.PANIC),
            tostring(RadArchery.wornQuiver(character) ~= nil), ms, speed))
    end

    return ms
end

-- The server's stand-in for returning the arrow at Start. Never 0 -- emulated events REPEAT.
RadArchery.UnnockReturnMs = 100

-- Watchdog margin. Nothing else time-bounds a single-player client whose clip never played.
RadArchery.NockWatchdogMarginMs = 3000

-- PURE. A nil expectedMs floors at 1000, so an unlisted weapon still gets a bounded watchdog.
function RadArchery.nockWatchdogExpired(startMs, expectedMs, nowMs)
    local budget = (expectedMs or 1000) + RadArchery.NockWatchdogMarginMs
    local now = nowMs or getTimestampMs()
    return (now - startMs) > budget
end

-- Seated bound. 8000 ms clears vanilla's worst legitimate seated reload (5208 ms); never lower it.
RadArchery.VehicleActionWatchdogMs = 8000

-- PURE, like nockWatchdogExpired -- bow-reload-test.lua asserts its corners with no engine clock.
function RadArchery.vehicleActionExpired(startMs, nowMs)
    local now = nowMs or getTimestampMs()
    return (now - startMs) > RadArchery.VehicleActionWatchdogMs
end

-- HEALTH CHECK: unregistered clips leave the archer unable to MOVE (bow-anim-health-check.md).
RadArchery.AnimHealthCheckSettleMs = 1500

-- Minimum spacing, so five failures are five observations rather than five reads of one frame.
RadArchery.AnimHealthCheckSampleIntervalMs = 250

-- Consecutive spaced failures required; one mid-transition frame is not evidence.
RadArchery.AnimHealthCheckRequiredFailures = 5

-- Session verdict. RadArcheryAnimHealthCheck.lua is the only writer; BowAnim only reads it.
RadArchery.animClipsUnavailable = false

-- SAVE-BREAK NOTICE: main takes save-breaking changes from 2.0 (radarchery19-legacy-split).
RadArchery.SaveBreakNoticeMainVersion = "2.0"
RadArchery.SaveBreakNoticeSplitDate = "2026-09-30"

-- RadArchery19's Workshop id, NEVER main's 3775407541 -- backwards sends a save to the breaker.
RadArchery.SaveBreakNoticeFrozenModName = "RadArchery [OLD v1.9 - FROZEN, for old saves only]"
RadArchery.SaveBreakNoticeFrozenWorkshopId = "3810857130"

-- Per install, in the Lua cache dir: outside every mod folder, so a Workshop update keeps it.
RadArchery.SaveBreakNoticeFile = "RadArcherySaveBreakNotice.ini"
RadArchery.SaveBreakNoticeDismissedLine = "dismissed=true"

-- Fixed and non-zero: ISModalRichText mouse-centres on 0, where the anim-health modal spawns.
RadArchery.SaveBreakNoticeX = 40
RadArchery.SaveBreakNoticeY = 40
RadArchery.SaveBreakNoticeWidth = 560
RadArchery.SaveBreakNoticeHeight = 320

-- THE AMMO COUNT ONE SHOT LATER, or nil. A MIRROR of vanilla's guard block (arrow-nocking.md).
function RadArchery.ammoAfterShot(current, perShot, rackAfterShoot)
    if rackAfterShoot then return nil end
    if type(current) ~= "number" or type(perShot) ~= "number" then return nil end
    if perShot <= 0 then return nil end
    if current < perShot then return nil end
    return current - perShot
end

-- DUPLICATED from each bow script -- those Item fields have no getters. Drift is silent.
RadArchery.BowArcheryScaling = {
    CrudeCarvedBow         = { hitChance = 26, hitChancePerLevel = 4, crit = 4,  maxRange = 15.0 },
    CarvedBow              = { hitChance = 34, hitChancePerLevel = 4, crit = 8,  maxRange = 18.0 },
    FineCarvedBow          = { hitChance = 40, hitChancePerLevel = 5, crit = 12, maxRange = 19.0 },

    RadRecurveBow             = { hitChance = 44, hitChancePerLevel = 5, crit = 14, maxRange = 21.0 },
    RadHornBow                = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },

    CompoundBowRed         = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },
    CompoundBowBlue        = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },
    CompoundBowGreen       = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },
    CompoundBowTan         = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },
    CompoundBowWhite       = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },
    CompoundBowBlack       = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },
    CompoundBowYellow      = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },
    CompoundBowPink        = { hitChance = 50, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },

    CompoundBowHeavyRed    = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
    CompoundBowHeavyBlue   = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
    CompoundBowHeavyGreen  = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
    CompoundBowHeavyTan    = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
    CompoundBowHeavyWhite  = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
    CompoundBowHeavyBlack  = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
    CompoundBowHeavyYellow = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
    CompoundBowHeavyPink   = { hitChance = 55, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
}

-- 0..10 for a perk level; a non-number reads as 0, the same shape as bowNockMs's own clamp.
local function clampPerkLevel(value)
    if type(value) ~= "number" then return 0 end
    if value < 0 then return 0 end
    if value > 10 then return 10 end
    return value
end

-- RepairBroken<Arrow>'s success chance. Deliberately NOT a sandbox option (arrow-crafting.md).
RadArchery.ArrowRepairChanceBase = 20
RadArchery.ArrowRepairChancePerLevel = 4.5

-- PURE. 0..10 Fletching -> 20..65%, clamped. Never re-spell 20/4.5 as literals elsewhere.
function RadArchery.arrowRepairChance(fletchingLevel)
    local level = clampPerkLevel(fletchingLevel)
    local chance = RadArchery.ArrowRepairChanceBase
        + level * RadArchery.ArrowRepairChancePerLevel
    if chance < 0 then chance = 0 end
    if chance > 100 then chance = 100 end
    return chance
end

-- The Arrow Repair modal's numbers. Flat XP per attempt, win or lose -- ISRepairClothing's shape.
RadArchery.ArrowRepairXpPerAttempt = 6
RadArchery.ArrowRepairTimePerArrow = 50
-- ISEntityUI.FindCraftSurface's own radius at its call site, ISHandCraftPanel.lua:153.
RadArchery.ArrowRepairSurfaceRadius = 2

-- ORDERED. `material`, never `item`: arrow-selection-audit.py reads every item = as an arrow.
RadArchery.ArrowRepairMaterials = {
    { material = "Base.Twine",        costPerArrow = 1 },
    { material = "Base.DentalFloss",  costPerArrow = 1 },
    { material = "Base.Thread_Sinew", costPerArrow = 1 },
    { material = "Base.Thread",       costPerArrow = 2 },
    { material = "Base.Glue",         costPerArrow = 1 },
    { material = "Base.DuctTape",     costPerArrow = 1 },
}

-- PURE. Uses per arrow for a material, nil for anything the modal does not offer.
function RadArchery.arrowRepairMaterialCost(itemType)
    if type(itemType) ~= "string" then return nil end
    for _, row in ipairs(RadArchery.ArrowRepairMaterials) do
        if row.material == itemType then return row.costPerArrow end
    end
    return nil
end

-- PURE. Arrows a pool of uses pays for; a bad cost is 0, never a divide by zero.
function RadArchery.arrowRepairMaxFromUses(totalUses, costPerArrow)
    if type(totalUses) ~= "number" or type(costPerArrow) ~= "number" then return 0 end
    if totalUses <= 0 or costPerArrow <= 0 then return 0 end
    return math.floor(totalUses / costPerArrow)
end

-- PURE. The stack button's count: whichever runs out first, broken arrows or material.
function RadArchery.arrowRepairCappedCount(brokenCount, maxFromMaterial)
    if type(brokenCount) ~= "number" or type(maxFromMaterial) ~= "number" then return 0 end
    local n = math.min(brokenCount, maxFromMaterial)
    if n < 0 then return 0 end
    return n
end

-- The ONLY roster of broken ids -- the context menu and the action both look an item up here.
RadArchery.BrokenToArrowKey = {}
for key, entry in pairs(RadArchery.BowArrows) do
    if entry.broken ~= nil then
        RadArchery.BrokenToArrowKey[entry.broken] = key
    end
end

-- Flat per-level Archery bonuses, added AFTER the arrow's own range multiplier is applied.

-- Index = Archery level 1..10; level 0 is always +0, handled in the helpers below.
RadArchery.ArcheryRangeLadder = { 1, 2, 3, 4, 5, 7, 9, 11, 13, 15 }
RadArchery.ArcheryCritLadder  = { 2, 4, 6, 8, 12, 15, 18, 21, 25, 30 }

function RadArchery.archeryRangeBonus(level)
    local l = clampPerkLevel(level)
    if l <= 0 then return 0 end
    return RadArchery.ArcheryRangeLadder[l]
end

function RadArchery.archeryCritBonus(level)
    local l = clampPerkLevel(level)
    if l <= 0 then return 0 end
    return RadArchery.ArcheryCritLadder[l]
end

-- No engine clamp on setMaxRange (HandWeapon.java:961-975); this 40-tile ceiling is ours alone.

-- Matched to where HuntingRifle/AssaultRifle cap; a Heavy Compound + carbon at A10 wants 45.8.
RadArchery.MaxEffectiveRange = 40

-- THE ONE COPY of the Archery range fold: RadArcheryAiming.lua is client-only; range checks aren't.
function RadArchery.effectiveBowRange(bowType, archeryLevel, arrowRangeMulti)
    local scaling = bowType and RadArchery.BowArcheryScaling[bowType]
    if not scaling then return nil end
    local level = clampPerkLevel(archeryLevel)
    local multi = type(arrowRangeMulti) == "number" and arrowRangeMulti or 1.0
    local raw = scaling.maxRange * multi + RadArchery.archeryRangeBonus(level)
    return math.min(RadArchery.MaxEffectiveRange, raw)
end

-- SHOTS-TO-KILL: the design sheet's OWN predictive model, never a copy of the damage pipeline.

-- K = NON_PLAYER_RECEIVED_DAMAGE_MULTIPLIER (1.5) x BASE_WEAPON_DAMAGE_MULTIPLIER (0.3).

-- Facing-you case (no turned-back x1.5), armour 1, torso hit. bow-damage-model.md.
RadArchery.ShotsToKillK = 0.45

-- The engine's own floor: IsoGameCharacter.java:6916 does Math.max(2.0F, critMultiplier).
function RadArchery.expectedCritFactor(bowCritChance, archeryLevel, arrowCritMulti)
    local c = (bowCritChance + RadArchery.archeryCritBonus(archeryLevel)) / 100
    local m = math.max(2.0, arrowCritMulti or 2.0)
    return 1 + c * (m - 1)
end

-- bowMinScript/bowMaxScript are SCRIPT scale (0.30, 0.50); the x100 to sheet scale is done here.
function RadArchery.expectedDamagePerShot(bowMinScript, bowMaxScript, bowCritChance,
                                          archeryLevel, arrowDamageMulti, arrowCritMulti)
    local avgSheet = (bowMinScript + bowMaxScript) / 2 * 100
    local critFactor = RadArchery.expectedCritFactor(bowCritChance, archeryLevel, arrowCritMulti)
    return avgSheet * arrowDamageMulti * RadArchery.ShotsToKillK * critFactor
end

function RadArchery.shotsToKill(bowMinScript, bowMaxScript, bowCritChance, archeryLevel,
                                arrowDamageMulti, arrowCritMulti, hp)
    local dmg = RadArchery.expectedDamagePerShot(bowMinScript, bowMaxScript, bowCritChance,
                                                 archeryLevel, arrowDamageMulti, arrowCritMulti)
    if type(dmg) ~= "number" or dmg <= 0 then return nil end
    return hp / dmg
end

-- ARCHERY TARGET: its XP rate, cap and recovery chance (2026-09-14-archery-target-plan.md).

-- LANDED per hit, like RadArcheryXP.lua's ARCHERY_XP_PER_HIT. Raised from 0.4 in play-testing.
RadArchery.TargetArcheryXpPerHit = 0.5

-- Mirrors sandbox-options.txt's default. 0 means NO CAP, never "capped at level 0".
RadArchery.TargetXpCapLevelDefault = 5

-- Mirrors sandbox-options.txt's default; the fallback when the option cannot be read.
RadArchery.TargetArrowRecoveryDefault = 90

-- PURE, and awardArchery's arithmetic in the SAME ORDER -- a zombie hit must land what it did.
function RadArchery.archeryXpAmount(archeryLevel, perkBoostIsZero, hitCount, xpPerHit)
    local xp = hitCount * xpPerHit
    if archeryLevel >= 5 then
        xp = xp / 2.7
    end
    if perkBoostIsZero then
        xp = xp * 4
    end
    return xp
end

-- getRecoverChance's shape, 0..10. Zero is a real player choice (no cap), so it is returned as is.
function RadArchery.getTargetXpCapLevel()
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and vars.TargetXpCapLevel
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 10 then return 10 end
        return value
    end
    return RadArchery.TargetXpCapLevelDefault
end

-- getRecoverChance's shape: absent or non-numeric falls back to the default, NEVER to 0.
function RadArchery.getTargetRecoverChance()
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and vars.TargetArrowRecovery
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 100 then return 100 end
        return value
    end
    return RadArchery.TargetArrowRecoveryDefault
end

-- Bow muscle strain: the engine did this badly off Aiming, and StrainModifier = 0 took it over.

-- Base per PRIMARY arm part, keyed to DRAW WEIGHT and calibrated in shots-to-Pain-moodle.
RadArchery.BowStrain = {
    CrudeCarvedBow         = 1.15,
    CarvedBow              = 1.30,
    FineCarvedBow          = 1.35,

    RadRecurveBow             = 1.42,
    RadHornBow                = 1.55,

    CompoundBowRed         = 1.50,
    CompoundBowBlue        = 1.50,
    CompoundBowGreen       = 1.50,
    CompoundBowTan         = 1.50,
    CompoundBowWhite       = 1.50,
    CompoundBowBlack       = 1.50,
    CompoundBowYellow      = 1.50,
    CompoundBowPink        = 1.50,

    CompoundBowHeavyRed    = 1.70,
    CompoundBowHeavyBlue   = 1.70,
    CompoundBowHeavyGreen  = 1.70,
    CompoundBowHeavyTan    = 1.70,
    CompoundBowHeavyWhite  = 1.70,
    CompoundBowHeavyBlack  = 1.70,
    CompoundBowHeavyYellow = 1.70,
    CompoundBowHeavyPink   = 1.70,
}

-- AIM-HOLD RETUNE 2026-09-02: the ladder is unchanged; everything below derives from it.

-- Charged once on the draw. Calibrated so a CarvedBow draw costs 0.60 -- snap-shooting is cheap.
RadArchery.StrainImpulseScale = 0.4615

-- Per SECOND of held aim, pre let-off; ~12.5 s to the Pain moodle, measured (muscle-strain.md).
RadArchery.StrainHoldScale = 3.5587

-- The compound let-off. This is the whole point of the feature: the bow you can wait with.
RadArchery.StrainCompoundLetOff = 0.30

-- Keyed by FAMILY STEM, so sixteen compound colours need two entries and a new colour needs none.
RadArchery.StrainLetOffFamilies = { CompoundBow = true, CompoundBowHeavy = true }

-- LONGEST FIRST, and load-bearing: "CompoundBow" also prefixes every heavy one (muscle-strain.md).
RadArchery.StrainBowFamilyStems = {
    "CompoundBowHeavy",
    "CompoundBow",
    "FineCarvedBow",
    "RadRecurveBow",
    "RadHornBow",
    "CarvedBow",
    "CrudeCarvedBow",
}

-- GameTime.getMultiplier() sums to 48 per real second; dividing by it gives a per-frame rate.
RadArchery.StrainMultiplierPerSecond = 48

-- Report throttle. Only the REPORT is throttled -- the local drain still runs every frame.
RadArchery.StrainHoldReportMs = 1000

-- Ceiling on a reported hold, so a lagging client still pays in full (muscle-strain.md).
RadArchery.StrainHoldMaxReportMs = 3000

-- THE SUM IS 1.81 ONLY BECAUSE THE OFF HAND ACCUMULATES -- change that share and this moves.
RadArchery.PainMoodleThresholdStiffness = 19.34

-- The engine's own decay per real second. Named so the test never hardcodes it.
RadArchery.EngineStiffnessDecayPerSecond = 0.096

-- The engine's own firearm parts, kept as STRINGS. Retune the RATIO, never the compensation.
RadArchery.StrainParts        = { "Hand_R", "ForeArm_R", "UpperArm_R" }
RadArchery.StrainPartsOffHand = { "Hand_L", "ForeArm_L" }
RadArchery.StrainOffHandRatio = 0.1

-- Archery relief per level: ten levels halve a shot, deliberately gentler than vanilla's term.
RadArchery.StrainArcheryPerLevel = 0.05

-- Mirrors the sandbox-options.txt default and is the fallback when the option cannot be read.
RadArchery.BowStrainFactorDefault = 100

-- THE CLAMP AT ZERO IS NOT COSMETIC: a negative factor makes addStiffness SUBTRACT.
function RadArchery.getBowStrainFactor()
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and vars.BowStrainFactor
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 1000 then return 1000 end
        return value
    end
    return RadArchery.BowStrainFactorDefault
end

-- Sandbox loot percents: one overall dial plus one per category, 0..1000, read as a percent.

-- shortName is the key under SandboxVars.RadArchery, kept ONCE so no handler spells it twice.
RadArchery.LootCategories = {
    general = { shortName = "LootGeneral", default = 100 },
    bows    = { shortName = "LootBows",    default = 100 },
    arrows  = { shortName = "LootArrows",  default = 100 },
    quiver  = { shortName = "LootQuiver",  default = 100 },
    books   = { shortName = "LootBooks",   default = 100 },
}

-- getBowStrainFactor's shape: absent or non-numeric falls back to the default, NEVER to 0.
local function getLootPercent(shortName, default)
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and vars[shortName]
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 1000 then return 1000 end
        return value
    end
    return default
end

-- A typo'd category is THIS MOD'S bug, not a player choice, so it fails on the first inject.
function RadArchery.getLootCategoryPercent(category)
    local def = RadArchery.LootCategories[category]
    if not def then
        error("RadArchery.getLootCategoryPercent: unknown loot category '"
            .. tostring(category) .. "'")
    end
    return getLootPercent(def.shortName, def.default)
end

-- Pure: base weight in, scaled weight out, or nil meaning "do not insert this at all". loot.md

-- NIL, NEVER 0 -- a 0-weight insert still spawns on zombie density (ItemPickerJava.java:2119).
function RadArchery.scaledLootWeight(baseWeight, category)
    if type(baseWeight) ~= "number" then return nil end
    local general = RadArchery.getLootCategoryPercent("general")
    local cat = RadArchery.getLootCategoryPercent(category)
    if general <= 0 or cat <= 0 then return nil end
    return baseWeight * general / 100 * cat / 100
end

-- A function, not a pattern, because the stems are longest-first (muscle-strain.md).
function RadArchery.strainBowFamily(bowType)
    if type(bowType) ~= "string" then return nil end

    for _, stem in ipairs(RadArchery.StrainBowFamilyStems) do
        if bowType:sub(1, #stem) == stem then return stem end
    end

    return nil
end

-- FILE-LOCAL so the impulse and the drain cannot drift. MuscleStrainFactor falls back to 1.0.
local function strainScale(archeryLevel, strengthLevel)
    local function clampLevel(level)
        if type(level) ~= "number" then return 0 end
        if level < 0 then return 0 end
        if level > 10 then return 10 end
        return level
    end

    local archery = clampLevel(archeryLevel)
    local strength = clampLevel(strengthLevel)

    -- Vanilla's own strength curve, verbatim. Strength 5 is the neutral 1.0 the bases assume.
    local strengthScale = (15 - strength) / 10

    local skillScale = 1 - archery * RadArchery.StrainArcheryPerLevel
    if skillScale < 0 then skillScale = 0 end

    local muscleStrainFactor = SandboxVars and SandboxVars.MuscleStrainFactor
    if type(muscleStrainFactor) ~= "number" then
        muscleStrainFactor = 1.0
    elseif muscleStrainFactor < 0 then
        muscleStrainFactor = 0
    end

    return skillScale * strengthScale * muscleStrainFactor
        * (RadArchery.getBowStrainFactor() / 100)
end

-- One draw's stiffness. NO LET-OFF: the cams only carry the weight once the draw is complete.
function RadArchery.strainDrawImpulse(bowType, archeryLevel, strengthLevel)
    local base = bowType and RadArchery.BowStrain[bowType]
    if type(base) ~= "number" then return 0 end

    return base * RadArchery.StrainImpulseScale * strainScale(archeryLevel, strengthLevel)
end

-- DELIBERATELY NOT MONOTONIC against the full ladder -- the let-off is the point.
function RadArchery.strainHoldPerSecond(bowType, archeryLevel, strengthLevel)
    local base = bowType and RadArchery.BowStrain[bowType]
    if type(base) ~= "number" then return 0 end

    local rate = base * RadArchery.StrainHoldScale

    local family = RadArchery.strainBowFamily(bowType)
    if family and RadArchery.StrainLetOffFamilies[family] then
        rate = rate * RadArchery.StrainCompoundLetOff
    end

    return rate * strainScale(archeryLevel, strengthLevel)
end

-- One frame's share, scaled by the GameTime multiplier so it is framerate-independent.
function RadArchery.strainHoldFrameAmount(ratePerSecond, multiplier)
    if type(ratePerSecond) ~= "number" or ratePerSecond <= 0 then return 0 end
    if type(multiplier) ~= "number" or multiplier <= 0 then return 0 end

    return ratePerSecond * multiplier / RadArchery.StrainMultiplierPerSecond
end

-- NOT rate * ratio: a raw tenth never clears the decay floor. Scaled off the NET gain.
function RadArchery.strainHoldOffHandPerSecond(ratePerSecond)
    if type(ratePerSecond) ~= "number" or ratePerSecond <= 0 then return 0 end

    local net = ratePerSecond - RadArchery.EngineStiffnessDecayPerSecond
    if net <= 0 then return 0 end

    return net * RadArchery.StrainOffHandRatio + RadArchery.EngineStiffnessDecayPerSecond
end

-- The off-hand equivalent of strainHoldFrameAmount, for the client's own per-frame drain.
function RadArchery.strainHoldOffHandFrameAmount(ratePerSecond, multiplier)
    return RadArchery.strainHoldFrameAmount(
        RadArchery.strainHoldOffHandPerSecond(ratePerSecond), multiplier)
end

-- THE elapsedMs CLAMP IS THE SECURITY BOUNDARY, and it lives here alone (muscle-strain.md).
function RadArchery.strainHoldAmount(bowType, archeryLevel, strengthLevel, elapsedMs)
    if type(elapsedMs) ~= "number" or elapsedMs <= 0 then return 0 end
    if elapsedMs > RadArchery.StrainHoldMaxReportMs then
        elapsedMs = RadArchery.StrainHoldMaxReportMs
    end

    local rate = RadArchery.strainHoldPerSecond(bowType, archeryLevel, strengthLevel)
    if rate <= 0 then return 0 end

    return rate * (elapsedMs / 1000)
end

-- DELEGATES rather than re-clamping, so the elapsed bound stays in exactly one place.
function RadArchery.strainHoldOffHandAmount(bowType, archeryLevel, strengthLevel, elapsedMs)
    local amount = RadArchery.strainHoldAmount(bowType, archeryLevel, strengthLevel, elapsedMs)
    if amount <= 0 then return 0 end

    local rate = RadArchery.strainHoldPerSecond(bowType, archeryLevel, strengthLevel)
    if rate <= 0 then return 0 end

    return RadArchery.strainHoldOffHandPerSecond(rate) * (amount / rate)
end

-- WHICH WORN ITEMS ARE QUIVERS, and nothing else -- the count came out on 2026-08-21. quiver.md
RadArchery.Quivers = {
    LeatherQuiver = {},
    LeatherQuiver_Gray = {},
    LeatherQuiver_Green = {},
}

-- Display buckets. THE PROP SUFFIX IS THE COUNT ITS MESH DRAWS; the top tier is open-ended.
RadArchery.QuiverArrowTiers = {
    { min = 10, prop = "RadArcheryQuiverArrows_10" },
    { min = 7,  prop = "RadArcheryQuiverArrows_07" },
    { min = 5,  prop = "RadArcheryQuiverArrows_05" },
    { min = 4,  prop = "RadArcheryQuiverArrows_04" },
    { min = 3,  prop = "RadArcheryQuiverArrows_03" },
    { min = 2,  prop = "RadArcheryQuiverArrows_02" },
    { min = 1,  prop = "RadArcheryQuiverArrows_01" },
}

-- The display prop for an arrow count, or nil. Pure, so every boundary is checkable offline.
function RadArchery.quiverProp(count)
    if type(count) ~= "number" or count <= 0 then return nil end
    for _, tier in ipairs(RadArchery.QuiverArrowTiers) do
        if count >= tier.min then return tier.prop end
    end
    return nil
end
