-- Shared registry for RadArchery. The archery client handlers read these tables and
-- never need to change when you add a bow or arrow — just edit the data here.
--

RadArchery = RadArchery or {}
local type = type
local mathMin = math.min
local mathFloor = math.floor

-- Development flag. Ships false. True also runs the loot audit on world init; see loot.md.
RadArchery.Debug = false

-- The eight arrows. hitBonus is applied by RadArcheryAiming.lua, not here (mod-inventory.md).

-- `broken` is read ONLY by the loss branch; those items are untagged so nothing can nock one.
RadArchery.BowArrows = {
    carved  = { ammoType = "radarchery:carved_arrow",        item = "Base.RadCarvedArrow",        recoverChance = 25, sandboxKey = "CarvedArrowRecovery",       damageMulti = 0.1, critMulti = 2.0, rangeMulti = 0.5, hitBonus = 0, nockedDisplay = "Base.RadNockedArrowCarved", broken = "Base.RadBrokenCarvedArrow" },
    fletched = { ammoType = "radarchery:fletched_arrow",   item = "Base.RadFletchedArrow",    recoverChance = 40, sandboxKey = "FletchedArrowRecovery",   damageMulti = 0.4, critMulti = 2.0, rangeMulti = 0.7, hitBonus = 3, nockedDisplay = "Base.RadNockedArrowFletched", broken = "Base.RadBrokenFletchedArrow" },
    stoneTipped = { ammoType = "radarchery:stone_tipped_arrow",  item = "Base.RadStoneTippedArrow",   recoverChance = 50, sandboxKey = "StoneTippedArrowRecovery",  damageMulti = 1.4, critMulti = 2.4, rangeMulti = 1.0, hitBonus = 3, nockedDisplay = "Base.RadNockedArrowStoneTipped", broken = "Base.RadBrokenStoneTippedArrow" },
    boneTipped = { ammoType = "radarchery:bone_tipped_arrow",   item = "Base.RadBoneTippedArrow",    recoverChance = 50, sandboxKey = "BoneTippedArrowRecovery",   damageMulti = 1.4, critMulti = 2.4, rangeMulti = 1.0, hitBonus = 3, nockedDisplay = "Base.RadNockedArrowBoneTipped", broken = "Base.RadBrokenBoneTippedArrow" },
    metalTipped = { ammoType = "radarchery:metal_tipped_arrow", item = "Base.RadMetalTippedArrow",  recoverChance = 55, sandboxKey = "MetalTippedArrowRecovery", damageMulti = 1.0, critMulti = 2.2, rangeMulti = 1.0, hitBonus = 3, nockedDisplay = "Base.RadNockedArrowMetalTipped", broken = "Base.RadBrokenMetalTippedArrow" },
    pinpointCarbon = { ammoType = "radarchery:pinpoint_carbon_arrow",       item = "Base.RadPinpointCarbonArrow", recoverChance = 90, sandboxKey = "PinpointCarbonArrowRecovery",      damageMulti = 2.0, critMulti = 2.6, rangeMulti = 1.1, hitBonus = 5, nockedDisplay = "Base.RadNockedArrowPinpointCarbon", broken = "Base.RadBrokenPinpointCarbonArrow" },
    bodkin    = { ammoType = "radarchery:bodkin_arrow",    item = "Base.RadBodkinArrow",    recoverChance = 75, sandboxKey = "BodkinArrowRecovery",    damageMulti = 1.8, critMulti = 2.6, rangeMulti = 1.0, hitBonus = 4, nockedDisplay = "Base.RadNockedArrowBodkin", broken = "Base.RadBrokenBodkinArrow" },
    broadhead = { ammoType = "radarchery:broadhead_arrow", item = "Base.RadBroadheadArrow", recoverChance = 65, sandboxKey = "BroadheadArrowRecovery", damageMulti = 2.0, critMulti = 2.6, rangeMulti = 1.0, hitBonus = 4, nockedDisplay = "Base.RadNockedArrowBroadhead", broken = "Base.RadBrokenBroadheadArrow" },
    bulletPointCarbon = { ammoType = "radarchery:bullet_point_carbon_arrow",    item = "Base.RadBulletPointCarbonArrow", recoverChance = 90, sandboxKey = "BulletPointCarbonArrowRecovery",    damageMulti = 2.1, critMulti = 2.6, rangeMulti = 1.1, hitBonus = 5, nockedDisplay = "Base.RadNockedArrowBulletPointCarbon", broken = "Base.RadBrokenBulletPointCarbonArrow" },
    broadheadCarbon = { ammoType = "radarchery:broadhead_carbon_arrow", item = "Base.RadBroadheadCarbonArrow", recoverChance = 85, sandboxKey = "BroadheadCarbonArrowRecovery", damageMulti = 2.2, critMulti = 2.6, rangeMulti = 1.1, hitBonus = 5, nockedDisplay = "Base.RadNockedArrowBroadheadCarbon", broken = "Base.RadBrokenBroadheadCarbonArrow" },
    -- detonates: goes off where it stops, ALWAYS breaks -- no roll, no sandboxKey, fletched's twin.
    firecracker = { ammoType = "radarchery:firecracker_arrow", item = "Base.RadFirecrackerArrow", recoverChance = 0, damageMulti = 0.4, critMulti = 2.0, rangeMulti = 0.7, hitBonus = 3, nockedDisplay = "Base.RadNockedArrowFletched", broken = "Base.RadBrokenFletchedArrow", detonates = true },
}

-- Keyed by entry.item, NOT ammoType: getAmmoType() returns an OBJECT and would miss silently.
RadArchery.ArrowByItemKey = {}
for _, entry in pairs(RadArchery.BowArrows) do
    RadArchery.ArrowByItemKey[entry.item] = entry
end

-- Literals for 5/4/3/2 body shots in the arrows' order; only carbon beats an MSR7T (crossbow.md).

-- PARALLEL to BowArrows, never rows in it: four tests and the bow radial iterate that table.
RadArchery.CrossbowBolts = {
    carved = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadCarvedBolt", recoverChance = 25, sandboxKey = "CarvedArrowRecovery", damageMulti = 0.9167, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenCarvedBolt", launcher = "crossbow", lookIndex = 2 },
    fletched = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadFletchedBolt", recoverChance = 40, sandboxKey = "FletchedArrowRecovery", damageMulti = 0.60, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenFletchedBolt", launcher = "crossbow", lookIndex = 3 },
    stoneTipped = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadStoneTippedBolt", recoverChance = 50, sandboxKey = "StoneTippedArrowRecovery", damageMulti = 0.78, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenStoneTippedBolt", launcher = "crossbow", lookIndex = 5 },
    boneTipped = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadBoneTippedBolt", recoverChance = 50, sandboxKey = "BoneTippedArrowRecovery", damageMulti = 0.78, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenBoneTippedBolt", launcher = "crossbow", lookIndex = 6 },
    metalTipped = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadMetalTippedBolt", recoverChance = 55, sandboxKey = "MetalTippedArrowRecovery", damageMulti = 0.72, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenMetalTippedBolt", launcher = "crossbow", lookIndex = 7 },
    pinpointCarbon = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadPinpointCarbonBolt", recoverChance = 90, sandboxKey = "PinpointCarbonArrowRecovery", damageMulti = 1.00, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenPinpointCarbonBolt", launcher = "crossbow", lookIndex = 8 },
    bodkin = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadBodkinBolt", recoverChance = 75, sandboxKey = "BodkinArrowRecovery", damageMulti = 0.95, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenBodkinBolt", launcher = "crossbow", lookIndex = 9 },
    broadhead = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadBroadheadBolt", recoverChance = 65, sandboxKey = "BroadheadArrowRecovery", damageMulti = 1.00, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenBroadheadBolt", launcher = "crossbow", lookIndex = 10 },
    bulletPointCarbon = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadBulletPointCarbonBolt", recoverChance = 90, sandboxKey = "BulletPointCarbonArrowRecovery", damageMulti = 1.45, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenBulletPointCarbonBolt", launcher = "crossbow", lookIndex = 11 },
    broadheadCarbon = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadBroadheadCarbonBolt", recoverChance = 85, sandboxKey = "BroadheadCarbonArrowRecovery", damageMulti = 1.5, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenBroadheadCarbonBolt", launcher = "crossbow", lookIndex = 12 },
    -- detonates: always breaks into the Fletched Bolt's twin -- no roll, no sandboxKey.
    firecracker = { ammoType = "radarchery:crossbow_bolt", item = "Base.RadFirecrackerBolt", recoverChance = 0, damageMulti = 0.60, critMulti = 4.0, rangeMulti = 1.0, hitBonus = 0, broken = "Base.RadBrokenFletchedBolt", launcher = "crossbow", lookIndex = 4, detonates = true },
}

-- Auto-pick order, strongest first; same logic as BowArrowPreference.
RadArchery.CrossbowBoltPreference = { "broadheadCarbon", "bulletPointCarbon", "pinpointCarbon", "bodkin", "broadhead", "stoneTipped", "boneTipped", "metalTipped", "fletched", "carved", "firecracker" }

RadArchery.BoltByItemKey = {}
for _, entry in pairs(RadArchery.CrossbowBolts) do
    RadArchery.BoltByItemKey[entry.item] = entry
end

-- The AttachedLocation the loaded bolt is shown at. Applied per client, never sent on the network.
RadArchery.CrossbowBoltLocation = "zRadBolt Rail"
-- The character attachment it binds to; every bolt model's item-side block must carry this name.
RadArchery.CrossbowBoltAttachment = "Bip01_Prop1"

RadArchery.BoltByLookIndex = {}
for _, entry in pairs(RadArchery.CrossbowBolts) do
    RadArchery.BoltByLookIndex[entry.lookIndex] = entry
end

-- PARALLEL to BowArrows/CrossbowBolts; groundOnly: never lodged, no broken twin, no sandboxKey.
RadArchery.SlingshotAmmo = {
    marble = { ammoType = "radarchery:marble", item = "Base.RadMarble", recoverChance = 80, damageMulti = 2.1, critMulti = 2.0, rangeMulti = 1.0, hitBonus = 2, nockedDisplay = "Base.RadNockedMarble", launcher = "slingshot", groundOnly = true },
    bearing = { ammoType = "radarchery:ball_bearing", item = "Base.RadBallBearing", recoverChance = 90, damageMulti = 2.7, critMulti = 2.0, rangeMulti = 1.0, hitBonus = 2, nockedDisplay = "Base.RadNockedMarble", launcher = "slingshot", groundOnly = true },
    rock = { ammoType = "radarchery:slingshot_rock", item = "Base.RadSlingshotRock", recoverChance = 60, damageMulti = 1.6, critMulti = 2.0, rangeMulti = 1.0, hitBonus = 2, nockedDisplay = "Base.RadNockedMarble", launcher = "slingshot", groundOnly = true },
    -- bang: goes off where it stops (RadArchery.bangPrimer), leaves nothing; never with groundOnly.
    primer = { ammoType = "radarchery:shotgun_primer", item = "Base.RadShotgunPrimer", recoverChance = 0, damageMulti = 0.06, critMulti = 2.0, rangeMulti = 1.0, hitBonus = 2, nockedDisplay = "Base.RadNockedMarble", launcher = "slingshot", bang = true },
}
RadArchery.SlingshotAmmoPreference = { "bearing", "marble", "rock", "primer" }
RadArchery.MarbleByItemKey = {}
for _, entry in pairs(RadArchery.SlingshotAmmo) do RadArchery.MarbleByItemKey[entry.item] = entry end

-- Arrows, bolts AND marbles, read only by loadedArrow; ArrowByItemKey stays arrows-only.
RadArchery.AmmoByItemKey = {}
for itemKey, entry in pairs(RadArchery.ArrowByItemKey) do
    RadArchery.AmmoByItemKey[itemKey] = entry
end
for itemKey, entry in pairs(RadArchery.BoltByItemKey) do
    RadArchery.AmmoByItemKey[itemKey] = entry
end
for itemKey, entry in pairs(RadArchery.MarbleByItemKey) do RadArchery.AmmoByItemKey[itemKey] = entry end

-- What is nocked, or the sticky choice while empty. ONE key, NEVER cleared (arrow-nocking.md).
function RadArchery.loadedArrow(weapon)
    if weapon == nil then return nil end

    local md = weapon.getModData and weapon:getModData()
    local key = md and md.RadArchery_loadedArrow
    if type(key) == "string" then
        local entry = RadArchery.AmmoByItemKey[key]
        if entry ~= nil then return entry end
    end

    -- getItemKey() is the stable string identity; the raw object misses silently every call.
    local at = weapon.getAmmoType and weapon:getAmmoType()
    if at ~= nil then
        local entry = RadArchery.AmmoByItemKey[at:getItemKey()]
        if entry ~= nil then return entry end
    end

    -- An unresolved crossbow must lodge a BOLT; a stub with no getType is still a bow.
    if weapon.getType ~= nil and RadArchery.Crossbows[weapon:getType()] then
        return RadArchery.CrossbowBolts.fletched
    end

    -- An unresolved slingshot must drop a MARBLE, never an arrow.
    if weapon.getType ~= nil and RadArchery.Slingshots[weapon:getType()] then
        return RadArchery.SlingshotAmmo.marble
    end

    -- Fletched, not legacy carved: 0.0 was inert, a 0.4x multiplier is not (bow-damage-model.md).
    return RadArchery.BowArrows.fletched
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

-- Auto-pick order, first carried match wins; specials go after carved so tap-R never prefers one.
RadArchery.BowArrowPreference = { "broadheadCarbon", "bulletPointCarbon", "pinpointCarbon", "bodkin", "broadhead", "stoneTipped", "boneTipped", "metalTipped", "fletched", "carved", "firecracker" }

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
    RadCrudeCarvedBow         = true,
    RadCarvedBow              = true,
    RadFineCarvedBow          = true,
    RadRecurveBow             = true,
    RadHornBow                = true,
    RadManufacturedRecurveBow = true,
    RadCompoundBow            = true,
    RadHeavyCompoundBow       = true,
}

-- NOT bows: a crossbow joins only the handlers that test Launchers, never one that tests Bows.
RadArchery.Crossbows = {
    RadCrossbow = true,
}

-- NOT bows either: a slingshot takes the bow PATH through BowLike, never the Bows roster.
RadArchery.Slingshots = {
    RadSlingshot = true,
}

-- Bows, crossbows and slingshots: the shot, recovery, target and miss handlers serve all three.
RadArchery.Launchers = {}
for bowType in pairs(RadArchery.Bows) do
    RadArchery.Launchers[bowType] = true
end
for crossbowType in pairs(RadArchery.Crossbows) do
    RadArchery.Launchers[crossbowType] = true
end
for slingType in pairs(RadArchery.Slingshots) do
    RadArchery.Launchers[slingType] = true
end

-- Bow-like = the bow PATH; Bows stays the bow ROSTER (handbook, balance, strain). slingshot.md
RadArchery.BowLike = {}
for t in pairs(RadArchery.Bows) do RadArchery.BowLike[t] = true end
for t in pairs(RadArchery.Slingshots) do RadArchery.BowLike[t] = true end
function RadArchery.isBowLikeType(typeName) return type(typeName) == "string" and RadArchery.BowLike[typeName] == true end
function RadArchery.isBowLike(item) return item ~= nil and item.getType ~= nil and RadArchery.BowLike[item:getType()] ~= nil end
function RadArchery.isSlingshot(item) return item ~= nil and item.getType ~= nil and RadArchery.Slingshots[item:getType()] ~= nil end

function RadArchery.isLauncher(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Launchers[item:getType()] ~= nil
end

function RadArchery.isCrossbow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Crossbows[item:getType()] ~= nil
end

-- The crossbow's runtime WeaponReloadType per step -- ours, never breakaction or bownock.
RadArchery.CrossbowReloadAnim = {
    cock = "crossbowcock",
    load = "crossbowload",
    unload = "crossbowunload",
}

-- Must equal each action file's derive() string: NetTimedAction resolves the global by name.
RadArchery.CrossbowActionTypes = {
    cock = "RadArcheryCrossbowCockAction",
    load = "RadArcheryCrossbowLoadAction",
    unload = "RadArcheryCrossbowUnloadAction",
}

-- modData flag on the crossbow item; ammo cannot tell cocked-empty from uncocked.
RadArchery.CrossbowCockedKey = "RadArchery_cocked"

-- PURE. Ammo wins, so an inconsistent save can never produce an unfireable state.
function RadArchery.crossbowState(cocked, ammoCount)
    if type(ammoCount) == "number" and ammoCount > 0 then return "loaded" end
    if cocked == true then return "cocked" end
    return "uncocked"
end

-- PURE. The LOOK index (synced; crossbowModelIndex maps it to a model); frozen once saves exist.
function RadArchery.crossbowLookIndex(state, boltRow)
    if state == "cocked" then return 1 end
    if state == "loaded" then
        return (boltRow and boltRow.lookIndex) or RadArchery.CrossbowBolts.fletched.lookIndex
    end
    return 0
end

-- PURE. Inverse of crossbowLookIndex: 2-12 -> its bolt row, else nil. Observers hold only an index.
function RadArchery.crossbowBoltByLookIndex(index)
    if type(index) ~= "number" then return nil end
    return RadArchery.BoltByLookIndex[index]
end

-- PURE. Look -> model index: 0 uncocked, 1 cocked AND every loaded look (rail bolt); else nil.
function RadArchery.crossbowModelIndex(index)
    if type(index) ~= "number" then return nil end
    if index == 0 then return 0 end
    if index == 1 or RadArchery.BoltByLookIndex[index] ~= nil then return 1 end
    return nil
end

-- PURE. What one R tap does in each state.
function RadArchery.crossbowNextStep(state)
    if state == "uncocked" then return "cock" end
    if state == "cocked" then return "load" end
    if state == "loaded" then return "unload" end
    return nil
end

-- Options -> Mods id (RadArcheryCrossbowMessages.lua); a ModOptions.ini key, FROZEN once released.
RadArchery.ModOptionsId = "RadArcheryRestrung"

-- The cock-interrupted tick box id; also a ModOptions.ini key, frozen likewise.
RadArchery.CrossbowMessageOptions = {
    cockFailed = "crossbowMsgCockFailed",
}

-- The text raised on the owning client when a cock ends without completing.
RadArchery.CrossbowCockFailedKey = "IGUI_RadArchery_CrossbowNotCocked"

-- Translation keys for the Mods panel; MainOptions passes each through getText.
RadArchery.CrossbowMessageOptionText = {
    title = "IGUI_RadArchery_ModOptionsTitle",
    cockFailed = "IGUI_RadArchery_OptCrossbowCockFailed",
    cockFailedTip = "IGUI_RadArchery_OptCrossbowCockFailedTip",
}

-- Bob_RadNock_Crossbow / Bob_RadReload_Crossbow; reload-timing-audit.py re-derives both.
RadArchery.CrossbowCockClipMs = 2000
RadArchery.CrossbowLoadClipMs = 1000

-- = the crossbow nodes' m_BlendTime; the client's end event fires this early.
RadArchery.CrossbowBlendOutMs = 200

-- A non-positive emulated delay fires every server tick, not once.
RadArchery.CrossbowStepFloorMs = 100

-- PURE. The instant the client's end event fires. Divided by speed HERE and nowhere else.
function RadArchery.crossbowStepMs(clipMs, speed)
    local s = type(speed) == "number" and speed or 1.0
    if s ~= s or s < 0.05 then s = 0.05 end
    local ms = clipMs / s - RadArchery.CrossbowBlendOutMs
    if ms ~= ms or ms < RadArchery.CrossbowStepFloorMs then
        return RadArchery.CrossbowStepFloorMs
    end
    return ms
end

-- Strain per completed cock, per primary arm part, before scaling (muscle-strain.md).
RadArchery.CrossbowCockStrain = {
    RadCrossbow = 4.2,
}

-- DUPLICATES the script's MaxRange; bow-balance-test.lua compares the two.
RadArchery.CrossbowRange = {
    RadCrossbow = 40.0,
}

-- DUPLICATE the script's CriticalChance / HitChance: Item has no getter for either field.
RadArchery.CrossbowCritChance = {
    RadCrossbow = 35,
}
RadArchery.CrossbowHitChance = {
    RadCrossbow = 50,
}

-- DUPLICATE the script's four AimingPerk* values; Item has no getter. Pinned in bow-balance-test.
RadArchery.CrossbowAimingPerk = {
    RadCrossbow = { hitChance = 4, crit = 6, range = 0, minAngle = 0.01 },
}

-- The engine's one-handed halving: bows lose half to the off-hand display arrow, crossbows none.
RadArchery.GripBow = 0.5
RadArchery.GripCrossbow = 1.0

-- Who sees the held look: observers poll remote players this often.
RadArchery.CrossbowLookPollTicks = 5

-- PLACEHOLDER until the crossbow's own sound ships.
RadArchery.CrossbowFireSound = "BowRelease"

-- The slingshot's release; a script sound in radarchery_sounds.txt.
RadArchery.SlingshotFireSound = "SlingshotRelease"

-- The slingshot's held looks: the WeaponSpritesByIndex index AND the synced value. Frozen.
RadArchery.SlingshotLooks = { rest = 0, drawn = 1 }

-- Observers poll remote players this often (OnTick); the equip event covers a swap between polls.
RadArchery.SlingshotLookPollTicks = 5

-- The slingshot's own AttachmentType, admitted only by the two hip holster slots below.
RadArchery.SlingshotAttachmentType = "RadSlingshot"
RadArchery.SlingshotHolsterSlots = { HolsterRight = "Holster Right", HolsterLeft = "Holster Left" }

-- PURE. Drawn only for a literal true aim while not busy (a release or a reload); else Rest.
function RadArchery.slingshotLookIndex(aiming, busy)
    if aiming == true and busy ~= true then return RadArchery.SlingshotLooks.drawn end
    return RadArchery.SlingshotLooks.rest
end

-- PURE. The synced string back to a look; nil, "" and anything unknown are Rest, never an error.
function RadArchery.slingshotLookFromVar(value)
    if value == tostring(RadArchery.SlingshotLooks.drawn) then return RadArchery.SlingshotLooks.drawn end
    return RadArchery.SlingshotLooks.rest
end

-- Translation keys per launcher family; the three ArrowSelect call sites read them via verbKey.
RadArchery.LauncherVerbKeys = {
    bow = { nock = "IGUI_RadArchery_Nock", unnock = "IGUI_RadArchery_Unnock", nockIn = "IGUI_RadArchery_NockInBow" },
    slingshot = { nock = "IGUI_RadArchery_Load", unnock = "IGUI_RadArchery_Unload", nockIn = "IGUI_RadArchery_LoadInSlingshot" },
}

-- PURE. A slingshot reads Load/Unload, a bow Nock; anything else or an unknown verb is nil.
function RadArchery.verbKey(launcherType, verb)
    if type(launcherType) ~= "string" or type(verb) ~= "string" then return nil end
    local row
    if RadArchery.Slingshots[launcherType] then
        row = RadArchery.LauncherVerbKeys.slingshot
    elseif RadArchery.Bows[launcherType] then
        row = RadArchery.LauncherVerbKeys.bow
    end
    return row and row[verb]
end

-- Synthetic knowledge markers -- never a real craftRecipe name. bowyer-magazines.md.
RadArchery.BowyerMag1Marker = "RadArcheryBowyerMag1Learned"
RadArchery.BowyerMag2Marker = "RadArcheryBowyerMag2Learned"
RadArchery.BowyerMag3Marker = "RadArcheryBowyerMag3Learned"

-- nil knownList (character unavailable) reads as "has not read this magazine" -- always boolean.
function RadArchery.isBowyerMag1Known(knownList)
    return knownList ~= nil and knownList:contains(RadArchery.BowyerMag1Marker)
end

function RadArchery.isBowyerMag2Known(knownList)
    return knownList ~= nil and knownList:contains(RadArchery.BowyerMag2Marker)
end

function RadArchery.isBowyerMag3Known(knownList)
    return knownList ~= nil and knownList:contains(RadArchery.BowyerMag3Marker)
end

-- The crossbow field guide: cock time x0.65 once read. The marker is frozen once saves exist.
RadArchery.CrossbowCockMagTimeFactor = 0.65
RadArchery.CrossbowCockMagMarker = "RadArcheryUnidentifiedFlyingBoltsLearned"
RadArchery.CrossbowCockMagItem = "Base.RadMagazineUnidentifiedFlyingBolts"

-- nil knownList reads as "has not read it" -- always a boolean, like the Bowyer helpers.
function RadArchery.isCrossbowCockMagKnown(knownList)
    return knownList ~= nil and knownList:contains(RadArchery.CrossbowCockMagMarker)
end

-- PURE. The cock's ReloadSpeed once the magazine is read. A non-number passes through unchanged.
function RadArchery.crossbowCockSpeed(speed, knownList)
    if type(speed) ~= "number" or speed ~= speed then return speed end
    if not RadArchery.isCrossbowCockMagKnown(knownList) then return speed end
    return speed / RadArchery.CrossbowCockMagTimeFactor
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

-- Special-arrow recipes: visible once magazine 3 known, independent of magazines 1 and 2.
function RadArchery.bowyerSpecialVisible(knownList)
    return RadArchery.isBowyerMag3Known(knownList)
end

-- Engine-object glue, not unit tested -- only a nil character yields nil; a missing method errors.
local function radArcheryKnownListOf(character)
    return character and character:getKnownRecipes() or nil
end

-- Call ONLY between setReloadSpeed (its reset stops compounding) and the step read / setActionAnim.
function RadArchery.applyCrossbowCockMagazine(character)
    if character == nil then return end
    local known = radArcheryKnownListOf(character)
    local base = character:getVariableFloat("ReloadSpeed", 1.0)
    local boosted = RadArchery.crossbowCockSpeed(base, known)
    if RadArchery.Debug then
        print(string.format(
            "[RadArchery] crossbow cock: field guide read=%s ReloadSpeed %.3f -> %.3f (server=%s)",
            tostring(RadArchery.isCrossbowCockMagKnown(known)), base, boosted, tostring(isServer())))
    end
    if boosted ~= base then character:setVariable("ReloadSpeed", boosted) end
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

function RadArcheryBowyerSpecialMenuGate(params)
    return RadArchery.bowyerSpecialVisible(radArcheryKnownListOf(params and params.player))
end

function RadArcheryBowyerSpecialTestGate(inventoryItem, character)
    return RadArchery.bowyerSpecialVisible(radArcheryKnownListOf(character))
end

-- Bow type -> the WeaponReloadType value the nock action forces, which selects LoadBow.xml.
RadArchery.BowReloadAnim = {
    RadSlingshot              = "bownock",
    RadCrudeCarvedBow         = "bownock",
    RadCarvedBow              = "bownock",
    RadFineCarvedBow          = "bownock",
    RadRecurveBow             = "bownock",
    RadHornBow                = "bownock",
    RadManufacturedRecurveBow = "bownock",
    RadCompoundBow            = "bownock",
    RadHeavyCompoundBow       = "bownock",
}

-- BOW NOCK SPEED: target durations in MILLISECONDS, speed derived from them (reload-speed.md).
RadArchery.BowNockMs = {
    RadSlingshot              = 1118,

    RadCrudeCarvedBow         = 1368,
    RadCarvedBow              = 1420,
    RadFineCarvedBow          = 1438,

    RadRecurveBow             = 1460,
    RadHornBow                = 1500,

    RadManufacturedRecurveBow = 1474,

    RadCompoundBow            = 1486,

    RadHeavyCompoundBow       = 1550,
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
    -- Marbles never go in a quiver, so a worn one never speeds a slingshot.
    if hasQuiver and not RadArchery.Slingshots[bowType] then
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
    RadSlingshot              = { hitChance = 51, hitChancePerLevel = 4, crit = 4,  maxRange = 12.0 },

    RadCrudeCarvedBow         = { hitChance = 50, hitChancePerLevel = 4, crit = 4,  maxRange = 15.0 },
    RadCarvedBow              = { hitChance = 54, hitChancePerLevel = 4, crit = 8,  maxRange = 18.0 },
    RadFineCarvedBow          = { hitChance = 57, hitChancePerLevel = 5, crit = 12, maxRange = 19.0 },

    RadRecurveBow             = { hitChance = 59, hitChancePerLevel = 5, crit = 14, maxRange = 21.0 },
    RadHornBow                = { hitChance = 62, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },

    RadManufacturedRecurveBow = { hitChance = 60, hitChancePerLevel = 5, crit = 15, maxRange = 22.0 },

    RadCompoundBow            = { hitChance = 62, hitChancePerLevel = 5, crit = 16, maxRange = 23.0 },

    RadHeavyCompoundBow       = { hitChance = 64, hitChancePerLevel = 5, crit = 16, maxRange = 28.0 },
}

-- DUPLICATES the slingshot script's AimingPerk* values; Item has no getter. Pinned by test.
RadArchery.SlingshotAimingPerk = {
    RadSlingshot = { hitChance = 4, crit = 6, range = 1, minAngle = 0.05 },
}

-- 0..10 for a perk level; a non-number reads as 0, the same shape as bowNockMs's own clamp.
local function clampPerkLevel(value)
    if type(value) ~= "number" then return 0 end
    if value < 0 then return 0 end
    if value > 10 then return 10 end
    return value
end

-- The Arrow Repair window's success chance. Deliberately NOT a sandbox option (arrow-crafting.md).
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
    -- A detonating row shares a plain twin; pairs() order is unspecified, so it must not write.
    if entry.broken ~= nil and not entry.detonates then
        RadArchery.BrokenToArrowKey[entry.broken] = key
    end
end

-- The bolts' twin of BrokenToArrowKey, built the same way.
RadArchery.BrokenToBoltKey = {}
for key, entry in pairs(RadArchery.CrossbowBolts) do
    if entry.broken ~= nil and not entry.detonates then
        RadArchery.BrokenToBoltKey[entry.broken] = key
    end
end

-- Broken full type -> the WHOLE row, arrows and bolts: the repair roster's one lookup.
RadArchery.BrokenToAmmo = {}
for broken, key in pairs(RadArchery.BrokenToArrowKey) do
    RadArchery.BrokenToAmmo[broken] = RadArchery.BowArrows[key]
end
for broken, key in pairs(RadArchery.BrokenToBoltKey) do
    RadArchery.BrokenToAmmo[broken] = RadArchery.CrossbowBolts[key]
end

-- The ONE firecracker profile set off, whichever went into the recipe -- ammo cannot remember.
RadArchery.FirecrackerItem = "Base.Firecracker"
-- The primer's hidden bang profile; capital I keeps it out of the audit regex (bow-balance-test).
RadArchery.PrimerBangItem = "Base.RadPrimerBang"
-- Igniter uses spent per detonation, at impact and never at nock.
RadArchery.IgnitionUses = 1
-- Matches by type; lighters by tag in RadArcheryFirecracker.lua. NOT base:startfire (candles).
RadArchery.IgniterTypes = { ["Base.Matches"] = true, ["Base.Matchbox"] = true }

-- PURE. Every hook asks this; none compares an item id.
function RadArchery.arrowDetonates(entry)
    return entry ~= nil and entry.detonates == true
end

-- PURE. Asked only by the three stop points; a bang round never meets the igniter gate.
function RadArchery.ammoBangs(entry) return entry ~= nil and entry.bang == true end

-- PURE. The ONE exclusive lookup: a slingshot only marbles, a bow only arrows, anything else nil.
function RadArchery.ammoRowFor(launcherType, itemKey)
    if type(launcherType) ~= "string" or type(itemKey) ~= "string" then return nil end
    if RadArchery.Slingshots[launcherType] then return RadArchery.MarbleByItemKey[itemKey] end
    if RadArchery.Bows[launcherType] then return RadArchery.ArrowByItemKey[itemKey] end
    return nil
end

-- PURE. A ground-only round is never lodged in a zombie or a target face.
function RadArchery.ammoGroundOnly(entry)
    return entry ~= nil and entry.groundOnly == true
end

-- PURE. roll is ZombRand(100), 0..99: chance 0 never keeps, 100 always does, as recovery does.
function RadArchery.groundOnlyKept(entry, roll)
    return type(roll) == "number" and roll < RadArchery.getRecoverChance(entry)
end

-- PURE. Always a real boolean: a lighter-tagged or listed item with a use left to spend.
function RadArchery.isIgniter(fullType, hasLighterTag, uses)
    return type(uses) == "number" and uses >= RadArchery.IgnitionUses
        and (hasLighterTag == true or RadArchery.IgniterTypes[fullType] == true)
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
    return mathMin(RadArchery.MaxEffectiveRange, raw)
end

-- Bows fold Archery in; a crossbow has no Archery. nil here makes a missed shot VANISH.
function RadArchery.launcherRange(launcherType, archeryLevel, ammoRangeMulti)
    local bowRange = RadArchery.effectiveBowRange(launcherType, archeryLevel, ammoRangeMulti)
    if bowRange ~= nil then return bowRange end
    local crossbowRange = launcherType and RadArchery.CrossbowRange[launcherType]
    if type(crossbowRange) ~= "number" then return nil end
    return mathMin(RadArchery.MaxEffectiveRange, crossbowRange)
end

-- Sight band anchor: vanilla Pistol, MaxRange 15 / MinSightRange 2 / MaxSightRange 6.0 (0.4).
RadArchery.SightRangeFraction = 0.4
RadArchery.SightRangeMin = 2.0

-- DUPLICATES the crossbow script, a copy of vanilla MSR7T_Rifle's; Item has no getter. Pinned.
RadArchery.CrossbowSight = {
    RadCrossbow = { min = 2.0, max = 10.0 },
}

-- PURE. An omitted script key leaves the base 0 (Item.java:1642-1643), so every tick writes this.
function RadArchery.bowSightRange(weaponType, archeryLevel, arrowRangeMulti)
    local range = RadArchery.effectiveBowRange(weaponType, archeryLevel, arrowRangeMulti)
    if range == nil then return nil, nil end
    return RadArchery.SightRangeMin, RadArchery.SightRangeFraction * range
end

-- PURE. ON mirrors Aiming's 1 -/+ L/30; the engine still scales by Aiming (HandWeapon.java:1606).
function RadArchery.crossbowSightRange(crossbowType, archeryLevel, archeryOn)
    local base = crossbowType and RadArchery.CrossbowSight[crossbowType]
    if base == nil then return nil, nil end
    if archeryOn then
        local level = clampPerkLevel(archeryLevel)
        return base.min * (1 - level / 30), base.max * (1 + level / 30)
    end
    return base.min, base.max
end

-- Fraction of vanilla's ranged Aiming award a slingshot hit earns on Aiming (XpUpdate.lua:80).
RadArchery.SlingshotAimingXpScale = 0.5

-- PURE. A bow always; the slingshot unless on Aiming; the crossbow only while on Archery.
function RadArchery.usesArchery(weaponType, crossbowOn, slingshotAimingOn)
    if weaponType == nil then return false end
    if RadArchery.Bows[weaponType] ~= nil then return true end
    if RadArchery.Slingshots[weaponType] ~= nil then return slingshotAimingOn ~= true end
    return crossbowOn == true and RadArchery.Crossbows[weaponType] ~= nil
end

-- The only place the SandboxVars key is spelled. A real boolean; anything else reads as OFF.
function RadArchery.getCrossbowUsesArchery()
    local vars = SandboxVars and SandboxVars.RadArchery
    return vars ~= nil and vars.CrossbowUsesArchery == true
end

-- The only place this SandboxVars key is spelled. A real boolean; anything else reads as OFF.
function RadArchery.getSlingshotUsesAiming()
    local vars = SandboxVars and SandboxVars.RadArchery
    return vars ~= nil and vars.SlingshotUsesAiming == true
end

-- The one call the XP hook, the target hook and the slingshot fold all make.
function RadArchery.weaponUsesArchery(weapon)
    if weapon == nil or weapon.getType == nil then return false end
    return RadArchery.usesArchery(weapon:getType(), RadArchery.getCrossbowUsesArchery(),
        RadArchery.getSlingshotUsesAiming())
end

-- PURE. The fraction of vanilla's Aiming award a hit earns, or nil when vanilla pays in full.
function RadArchery.aimingXpScale(weaponType, slingshotAimingOn)
    if slingshotAimingOn ~= true or weaponType == nil then return nil end
    if RadArchery.Slingshots[weaponType] == nil then return nil end
    return RadArchery.SlingshotAimingXpScale
end

-- The wrapper's call: the type test first, so any other weapon never reads SandboxVars.
function RadArchery.weaponAimingXpScale(weapon)
    if weapon == nil or weapon.getType == nil then return nil end
    local weaponType = weapon:getType()
    if RadArchery.Slingshots[weaponType] == nil then return nil end
    return RadArchery.aimingXpScale(weaponType, RadArchery.getSlingshotUsesAiming())
end

-- PURE. XpUpdate.lua:80-85 with hitCount * scale: x2.7 below Aiming 5. The target path's award.
function RadArchery.aimingXpAmount(aimingLevel, hitCount, scale)
    local xp = hitCount * scale
    if clampPerkLevel(aimingLevel) < 5 then xp = xp * 2.7 end
    return xp
end

-- PURE. hit, crit, maxRange, then the four AimingPerk* to write while the slingshot uses Aiming.
function RadArchery.slingshotAimingStats(slingType, arrowHit, arrowRangeMulti)
    local scaling = slingType and RadArchery.BowArcheryScaling[slingType]
    local perk = slingType and RadArchery.SlingshotAimingPerk[slingType]
    if scaling == nil or perk == nil then return nil end
    return mathFloor(scaling.hitChance + arrowHit), scaling.crit,
        RadArchery.effectiveBowRange(slingType, 0, arrowRangeMulti),
        perk.hitChance, perk.crit, perk.range, perk.minAngle
end

-- PURE. hit, crit, then the four AimingPerk* to write. ON mirrors Aiming; OFF is the script's own.
function RadArchery.crossbowAimingStats(crossbowType, archeryLevel, archeryOn)
    local hit = crossbowType and RadArchery.CrossbowHitChance[crossbowType]
    local crit = crossbowType and RadArchery.CrossbowCritChance[crossbowType]
    local perk = crossbowType and RadArchery.CrossbowAimingPerk[crossbowType]
    if hit == nil or crit == nil or perk == nil then return nil end
    if archeryOn then
        local level = clampPerkLevel(archeryLevel)
        return mathFloor(hit + perk.hitChance * level), crit + perk.crit * level, 0, 0, 0, 0
    end
    return hit, crit, perk.hitChance, perk.crit, perk.range, perk.minAngle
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

-- HEAD_HIT_DAMAGE_SPLIT_MODIFIER, 3.0F (CombatConfigKey.java:12).
RadArchery.HeadHitMultiplier = 3.0

-- Normal toughness, x100 sheet scale: 1.8-2.1 engine units (IsoZombie.java:4506, :553).
RadArchery.ZombieHealthNormal = { min = 180, max = 210, mean = 195 }

-- PURE. Shots to kill with a HEAD hit, grip included. hp is a parameter: never the stale 150.
function RadArchery.headShotsToKill(minS, maxS, crit, archeryLevel, dmgMulti, critMulti, hp, grip)
    local dmg = RadArchery.expectedDamagePerShot(minS, maxS, crit, archeryLevel, dmgMulti, critMulti)
    if type(dmg) ~= "number" or dmg <= 0 then return nil end
    local g = type(grip) == "number" and grip or RadArchery.GripBow
    return hp / (dmg * g * RadArchery.HeadHitMultiplier)
end

-- PURE. headShotsToKill under either skill; Aiming adds its own 6 per level, not the ladder.
function RadArchery.slingshotHeadShotsToKill(slingType, minS, maxS, level, aimingOn,
                                             dmgMulti, critMulti, hp)
    local scaling = slingType and RadArchery.BowArcheryScaling[slingType]
    local perk = slingType and RadArchery.SlingshotAimingPerk[slingType]
    if scaling == nil or perk == nil then return nil end
    if aimingOn == true then
        return RadArchery.headShotsToKill(minS, maxS,
            scaling.crit + perk.crit * clampPerkLevel(level), 0, dmgMulti, critMulti, hp)
    end
    return RadArchery.headShotsToKill(minS, maxS, scaling.crit, level, dmgMulti, critMulti, hp)
end

-- Applied whenever the zombie is NOT facing the shooter (IsoGameCharacter.java:6905-6906).
RadArchery.NotFacingBonus = 1.5

-- PURE. Script-scale roll in; typical, best, worst non-crit shots on a real Normal zombie.
function RadArchery.crossbowShotsToKill(minScript, maxScript, damageMulti, hitFactor,
                                        facingFactor, grip)
    local args = { minScript, maxScript, damageMulti, hitFactor, facingFactor, grip }
    for i = 1, 6 do
        if type(args[i]) ~= "number" or args[i] <= 0 then return nil end
    end
    local health = RadArchery.ZombieHealthNormal
    local factor = RadArchery.ShotsToKillK * hitFactor * facingFactor * grip * damageMulti * 100
    local meanHealth = (health.min + health.max) / 2
    -- The 1e-9 keeps an exact integer quotient from being bumped up a shot by float noise.
    local typical = math.ceil(meanHealth / (((minScript + maxScript) / 2) * factor) - 1e-9)
    local best = math.ceil(health.min / (maxScript * factor) - 1e-9)
    local worst = math.ceil(health.max / (minScript * factor) - 1e-9)
    return typical, best, worst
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

-- MISSED ARROWS LAND: a shot that hits no zombie drops one (2026-10-05-missed-arrows-land-plan.md).

-- Samples per tile along the shot line; the target raycast's density, so both see the same squares.
RadArchery.MissStepsPerTile = 4

-- With nothing in the way the arrow lands in this fraction of its effective range, never at feet.
RadArchery.MissBandLow = 0.85
RadArchery.MissBandHigh = 1.0

-- Mirrors sandbox-options.txt's default; the fallback when the option cannot be read, NEVER 0.
RadArchery.MissBreakChanceDefault = 90

-- getTargetRecoverChance's shape: absent or non-numeric falls back to the default, NEVER to 0.
function RadArchery.getMissBreakChance()
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and vars.MissedArrowBreakChance
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 100 then return 100 end
        return value
    end
    return RadArchery.MissBreakChanceDefault
end

-- PURE. roll is ZombRand(100), 0..99: BELOW the chance breaks -- the mirror of recovery's test.
function RadArchery.rollMissBroken(chance, roll)
    return roll < chance
end

-- PURE. The index of the last sample still in a clear square; 0 is the shooter's own square.
function RadArchery.missWalk(steps, squareKeyAt, isBlocked)
    local prevKey = squareKeyAt(0)
    if prevKey == nil then return 0 end
    for i = 1, steps do
        local key = squareKeyAt(i)
        -- A nil square is an unloaded chunk or the map edge: it stops the arrow like a wall.
        if key == nil then return i - 1 end
        if key ~= prevKey then
            if isBlocked(prevKey, key) then return i - 1 end
            prevKey = key
        end
    end
    return steps
end

-- PURE. A blocker nearer than the random band stops the arrow; nothing ever carries it past one.
function RadArchery.missLandingStep(lastClear, steps, roll01)
    local low, high = RadArchery.MissBandLow, RadArchery.MissBandHigh
    local bandStep = math.floor(steps * (low + roll01 * (high - low)))
    local k = math.min(lastClear, bandStep)
    if k < 0 then return 0 end
    return k
end

-- LODGING BY BODY PART: the arrow sticks where the zombie's hit reaction says it was shot.

-- Explicit pairs, never a computed transform: a name on one layer and not the other is THE bug.
RadArchery.LodgeAnchors = {
    { attachment = "zradarrow_head1",     location = "zRadArrow Head1" },
    { attachment = "zradarrow_head2",     location = "zRadArrow Head2" },
    { attachment = "zradarrow_head3",     location = "zRadArrow Head3" },
    { attachment = "zradarrow_head4",     location = "zRadArrow Head4" },
    { attachment = "zradarrow_shoulder1", location = "zRadArrow Shoulder1" },
    { attachment = "zradarrow_shoulder2", location = "zRadArrow Shoulder2" },
    { attachment = "zradarrow_shoulder3", location = "zRadArrow Shoulder3" },
    { attachment = "zradarrow_shoulder4", location = "zRadArrow Shoulder4" },
    { attachment = "zradarrow_shoulder5", location = "zRadArrow Shoulder5" },
    { attachment = "zradarrow_stomach1",  location = "zRadArrow Stomach1" },
    { attachment = "zradarrow_stomach2",  location = "zRadArrow Stomach2" },
    { attachment = "zradarrow_stomach3",  location = "zRadArrow Stomach3" },
    { attachment = "zradarrow_leftarm1",  location = "zRadArrow LeftArm1" },
    { attachment = "zradarrow_leftarm2",  location = "zRadArrow LeftArm2" },
    { attachment = "zradarrow_leftarm3",  location = "zRadArrow LeftArm3" },
    { attachment = "zradarrow_rightarm1", location = "zRadArrow RightArm1" },
    { attachment = "zradarrow_rightarm2", location = "zRadArrow RightArm2" },
    { attachment = "zradarrow_rightarm3", location = "zRadArrow RightArm3" },
    { attachment = "zradarrow_leftleg1",  location = "zRadArrow LeftLeg1" },
    { attachment = "zradarrow_leftleg2",  location = "zRadArrow LeftLeg2" },
    { attachment = "zradarrow_leftleg3",  location = "zRadArrow LeftLeg3" },
    { attachment = "zradarrow_rightleg1", location = "zRadArrow RightLeg1" },
    { attachment = "zradarrow_rightleg2", location = "zRadArrow RightLeg2" },
    { attachment = "zradarrow_rightleg3", location = "zRadArrow RightLeg3" },
}

-- Fixed order, first free wins; a full list falls to the ground drop, never to another part.
RadArchery.LodgeLocations = {
    Head = { "zRadArrow Head3", "zRadArrow Head1", "zRadArrow Head2", "zRadArrow Head4" },
    LeftArm = { "zRadArrow LeftArm1", "zRadArrow LeftArm2", "zRadArrow LeftArm3" },
    RightArm = { "zRadArrow RightArm1", "zRadArrow RightArm2", "zRadArrow RightArm3" },
    LeftLeg = { "zRadArrow LeftLeg1", "zRadArrow LeftLeg2", "zRadArrow LeftLeg3" },
    RightLeg = { "zRadArrow RightLeg1", "zRadArrow RightLeg2", "zRadArrow RightLeg3" },
    Torso_Upper = {
        "zRadArrow Shoulder1", "zRadArrow Shoulder2", "zRadArrow Shoulder3", "zRadArrow Shoulder4",
        "zRadArrow Shoulder5", "zRadArrow Stomach3", "zRadArrow Stomach2", "zRadArrow Stomach1",
    },
    Torso_Lower = {
        "zRadArrow Stomach1", "zRadArrow Stomach2", "zRadArrow Stomach3", "zRadArrow Shoulder5",
        "zRadArrow Shoulder4", "zRadArrow Shoulder3", "zRadArrow Shoulder2", "zRadArrow Shoulder1",
    },
}

-- The guarded fallback: vanilla pre-registers all 7, so these never throw. Union 7 is that cap.
RadArchery.LodgeVanillaLocations = {
    Torso_Upper = {
        "Knife Stomach", "Stomach", "Belt Left", "Belt Right", "Wrench Right",
        "Knife Left Leg", "Knife Right Leg",
    },
    Torso_Lower = {
        "Stomach", "Knife Stomach", "Belt Right", "Belt Left", "Wrench Right",
        "Knife Left Leg", "Knife Right Leg",
    },
    default = {
        "Stomach", "Knife Stomach", "Belt Right", "Belt Left", "Wrench Right",
        "Knife Left Leg", "Knife Right Leg",
    },
}

-- getHitReaction()'s Shot* strings (CombatManager); any other name, real or not, falls back.
RadArchery.LodgeReactionCategory = {
    ShotHeadFwd = "Head", ShotHeadFwd02 = "Head", ShotHeadBwd = "Head",
    ShotChest = "Torso_Upper", ShotChestL = "Torso_Upper", ShotChestR = "Torso_Upper",
    ShotChestStepL = "Torso_Upper", ShotChestStepR = "Torso_Upper",
    ShotBelly = "Torso_Lower", ShotBellyStep = "Torso_Lower", ShotBellyStepBehind = "Torso_Lower",
    ShotShoulderL = "LeftArm", ShotShoulderStepL = "LeftArm",
    ShotShoulderR = "RightArm", ShotShoulderStepR = "RightArm",
    ShotLegL = "LeftLeg", ShotLegR = "RightLeg",
}

-- PURE, no ZombRand. The event's Head is a random roll (IsoZombie.java:1364-1373): torso only.
function RadArchery.lodgeCategory(reaction, bodyPartName)
    local category = type(reaction) == "string" and RadArchery.LodgeReactionCategory[reaction]
    if category then return category, "reaction" end
    return bodyPartName == "Torso_Lower" and "Torso_Lower" or "Torso_Upper", "fallback"
end

-- Bow muscle strain: the engine did this badly off Aiming, and StrainModifier = 0 took it over.

-- Base per PRIMARY arm part, keyed to DRAW WEIGHT and calibrated in shots-to-Pain-moodle.
RadArchery.BowStrain = {
    RadSlingshot              = 0.58,

    RadCrudeCarvedBow         = 1.15,
    RadCarvedBow              = 1.30,
    RadFineCarvedBow          = 1.35,

    RadRecurveBow             = 1.42,
    RadHornBow                = 1.55,

    RadManufacturedRecurveBow = 1.46,

    RadCompoundBow            = 1.50,

    RadHeavyCompoundBow       = 1.70,
}

-- AIM-HOLD RETUNE 2026-09-02: the ladder is unchanged; everything below derives from it.

-- Charged once on the draw. Calibrated so a RadCarvedBow draw costs 0.60 -- snap-shooting is cheap.
RadArchery.StrainImpulseScale = 0.4615

-- Per SECOND of held aim, pre let-off; ~12.5 s to the Pain moodle, measured (muscle-strain.md).
RadArchery.StrainHoldScale = 3.5587

-- The compound let-off. This is the whole point of the feature: the bow you can wait with.
RadArchery.StrainCompoundLetOff = 0.30

-- Keyed by FAMILY STEM; the two compound tiers are the only families with a let-off.
RadArchery.StrainLetOffFamilies = { RadCompoundBow = true, RadHeavyCompoundBow = true }

-- Longest first as a safeguard only: since 2026-10-02 no stem prefixes another (muscle-strain.md).
RadArchery.StrainBowFamilyStems = {
    "RadManufacturedRecurveBow",
    "RadHeavyCompoundBow",
    "RadCompoundBow",
    "RadFineCarvedBow",
    "RadRecurveBow",
    "RadHornBow",
    "RadCarvedBow",
    "RadCrudeCarvedBow",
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

-- The cock is a LEFT-arm pull: the crossbow swaps which side takes the full share.
RadArchery.CrossbowStrainParts        = { "Hand_L", "ForeArm_L", "UpperArm_L" }
RadArchery.CrossbowStrainPartsOffHand = { "Hand_R", "ForeArm_R" }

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

    local stems = RadArchery.StrainBowFamilyStems
    for i = 1, #stems do
        local stem = stems[i]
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

-- One completed cock. Archery is passed as 0: the crossbow gets no Archery relief.
function RadArchery.strainCockImpulse(crossbowType, strengthLevel)
    local base = crossbowType and RadArchery.CrossbowCockStrain[crossbowType]
    if type(base) ~= "number" then return 0 end

    return base * RadArchery.StrainImpulseScale * strainScale(0, strengthLevel)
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
    RadLeatherQuiver = {},
    RadLeatherQuiverGray = {},
    RadLeatherQuiverGreen = {},
}

-- Display buckets. THE PROP SUFFIX IS THE COUNT ITS MESH DRAWS; the top tier is open-ended.
RadArchery.QuiverArrowTiers = {
    { min = 10, prop = "RadQuiverArrows10" },
    { min = 7,  prop = "RadQuiverArrows07" },
    { min = 5,  prop = "RadQuiverArrows05" },
    { min = 4,  prop = "RadQuiverArrows04" },
    { min = 3,  prop = "RadQuiverArrows03" },
    { min = 2,  prop = "RadQuiverArrows02" },
    { min = 1,  prop = "RadQuiverArrows01" },
}

-- The display prop for an arrow count, or nil. Pure, so every boundary is checkable offline.
function RadArchery.quiverProp(count)
    if type(count) ~= "number" or count <= 0 then return nil end
    local tiers = RadArchery.QuiverArrowTiers
    for i = 1, #tiers do
        local tier = tiers[i]
        if count >= tier.min then return tier.prop end
    end
    return nil
end
