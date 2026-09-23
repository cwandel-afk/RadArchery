require 'Items/ProceduralDistributions'
require 'Items/Distributions'
require 'Vehicles/VehicleDistributions'

if _G.__RADARCHERY_LOOT_DONE then return end
_G.__RADARCHERY_LOOT_DONE = true

-- A continued SP save has SandboxVars reset to DEFAULTS before world init (MainScreen.lua:938).

-- The chosen values only land one event later, at SandboxOptions.load (IsoWorld.java:1895).

-- OnInitWorld (:1892) injects before that, so the sliders would read 100% every later session.

-- Front-running it with the engine's own idempotent call closes that (SandboxOptions.java:968).

-- A dedicated server is skipped: doMinimumInit already loaded the live config (GameServer:1467).

-- Why each deployment differs, checkpoint by checkpoint: 2026-09-08-sandbox-loot-settings-plan.md
local function refreshSandboxVarsForContinuedSave()
    if isServer() then return end
    getSandboxOptions():load()
end
Events.OnPreDistributionMerge.Add(refreshSandboxVarsForContinuedSave)

-- The log is what RadArcheryLootAudit.lua replays; a misspelled list is otherwise silent.
_G.__RADARCHERY_LOOT_LOG = {}

local function record(scope, listName, itemName, weight, listExists)
    table.insert(_G.__RADARCHERY_LOOT_LOG, {
        scope = scope, list = listName, item = itemName, weight = weight,
        listExists = listExists,
    })
end

-- Container loot: ProceduralDistributions.list[<name>].items
local function addItem(listName, itemName, weight, category)
    local scaled = RadArchery.scaledLootWeight(weight, category)
    if scaled == nil then return end
    local pd = ProceduralDistributions and ProceduralDistributions.list
    local list = pd and pd[listName]
    record("container", listName, itemName, scaled, list and true or false)
    if not list then return end
    table.insert(list.items, itemName)
    table.insert(list.items, scaled)
end

-- Zombie loot -- a different root, so its own accessor and its own log scope. loot.md
local function addOutfit(outfitName, itemName, weight, category)
    local scaled = RadArchery.scaledLootWeight(weight, category)
    if scaled == nil then return end
    local all = Distributions and Distributions[1] and Distributions[1].all
    local outfit = all and all[outfitName]
    record("outfit", outfitName, itemName, scaled, (outfit and outfit.items) and true or false)
    if not (outfit and outfit.items) then return end
    table.insert(outfit.items, itemName)
    table.insert(outfit.items, scaled)
end

-- Vehicle loot -- a third root, invisible to the room-reachability check. loot.md
local function addVehicle(partName, itemName, weight, category)
    local scaled = RadArchery.scaledLootWeight(weight, category)
    if scaled == nil then return end
    local vd = VehicleDistributions
    local part = vd and vd[partName]
    record("vehicle", partName, itemName, scaled, (part and part.items) and true or false)
    if not (part and part.items) then return end
    table.insert(part.items, itemName)
    table.insert(part.items, scaled)
end

-- Weights are fractional per-roll percents; reachability and crowding rule this file. loot.md

-- Colour variants of each compound tier. Mechanically identical; they exist for looks.
local COLORS = { "Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink" }

-- Heavy is half the normal bow's weight everywhere -- the mod's 2:1 tier ratio.
local TIER_SCALE = { normal = 1, heavy = 0.5 }
local TIER_PREFIX = { normal = "CompoundBow", heavy = "CompoundBowHeavy" }

-- Each number is the WHOLE normal tier's weight; addBows splits it across the colours.
local function addBows(lists)
    for listName, baseWeight in pairs(lists) do
        for tier, scale in pairs(TIER_SCALE) do
            local perColor = baseWeight * scale / #COLORS
            for _, color in ipairs(COLORS) do
                addItem(listName, "Base." .. TIER_PREFIX[tier] .. color, perColor, "bows")
            end
        end
    end
end

local function addFlat(itemType, lists, category)
    for listName, weight in pairs(lists) do
        addItem(listName, "Base." .. itemType, weight, category)
    end
end

-- Bows. Only the compound line is lootable; the carved line spawns nowhere. loot.md

local BOW_LISTS = {
    -- Hunting cabins and lodges -- a compound bow's natural home.
    Hunter = 12, HuntingLockers = 12,

    -- Park ranger stations: vanilla stocks them with sporting long guns and field kit.
    RangerStorageGuns = 8, RangerLockers = 6, RangerDesk = 3,

    -- Retail. PawnShopGuns is capped by RadGunMod's share of it, not by taste. loot.md
    PawnShopGuns = 6, PawnShopGunsSpecial = 6, GunStoreGuns = 6,

    -- The storefront lists -- what a player means by searching a gun store. loot.md
    GunStoreRifles = 6, GunStoreShotguns = 5,

    -- CampingStoreGear reaches wider than any other list here: eight room types. loot.md
    CampingStoreGear = 5, CampingStoreCases = 4,

    -- Sport stores. ClosetSportsEquipment and CrateSports are HOUSE lists despite the names.
    SportStoreAccessories = 3,
    ClosetSportsEquipment = 6, CrateSports = 4,

    -- Camping, non-retail. Neither list is a camping store -- see loot.md.
    CampingLockers = 4, CrateCamping = 4,

    -- People who armed themselves: survivalist caches and criminal stashes.
    SurvivalGear = 2.25, PlankStashGun = 2.25, DrugShackWeapons = 1.1,

    -- The generic firearm spread vanilla uses for guns found in ordinary buildings.
    FirearmWeapons = 1.9, FirearmWeapons_Mid = 2.25, FirearmWeapons_Late = 3,

    -- Garages -- deliberately the rarest placement in the mod, ~0.17% per container.
    GarageFirearms = 2.25,
    GarageCarpentry = 0.45, GarageMechanics = 0.45, GarageMetalwork = 0.45, GarageTools = 0.45,

    -- Ordinary household shelving, so a bow can turn up leaning in a random room.
    ShelfGeneric = 0.45, OtherGeneric = 0.45, Locker = 0.45, CrateRandomJunk = 0.45,
}

-- Arrows. Carbon hunting is the only lootable one, and spreads wider than the bows.

local ARROW_LISTS = {
    Hunter = 6.4, HuntingLockers = 6.4,
    RangerStorageGuns = 3.2, RangerLockers = 3.2, RangerDesk = 1.6,

    -- The ammunition counters, where vanilla already stocks boxed rounds.
    GunStoreMagsAmmo = 4.8, GunStoreAmmunition = 3.2, GunStoreAccessories = 3.2,
    GunStoreGuns = 1.6, GunStoreRifles = 1.6,
    GunStoreShotguns = 1.6, GunStorePistols = 1.6,
    PawnShopGuns = 3.2, PawnShopGunsSpecial = 2.4,

    -- Retail floors. RangerStorageTraps is the ranger trap shelf: snares and hunting kit.
    CampingStoreGear = 4.0, CampingStoreCases = 2.4,
    SportStoreAccessories = 2.4, RangerStorageTraps = 3.2,

    ClosetSportsEquipment = 2.4, CrateSports = 1.6,
    CampingLockers = 2.4, CrateCamping = 2.4, SurvivalGear = 2.4,

    PlankStashGun = 1.6, DrugShackWeapons = 0.8,
    FirearmWeapons = 1.2, FirearmWeapons_Mid = 1.2, FirearmWeapons_Late = 1.6,

    GarageFirearms = 1.2,
    GarageCarpentry = 0.4, GarageMechanics = 0.4, GarageMetalwork = 0.4, GarageTools = 0.4,

    ShelfGeneric = 0.4, OtherGeneric = 0.4, Locker = 0.4, CrateRandomJunk = 0.4,
}

-- Packaged arrows. Weight is not supply: every number is derived from a target. loot.md

local PACK_LISTS = {
    Hunter = 0.9, HuntingLockers = 0.9,
    RangerStorageGuns = 0.45, RangerLockers = 0.45, RangerDesk = 0.22,

    GunStoreMagsAmmo = 0.65, GunStoreAmmunition = 0.45, GunStoreAccessories = 0.45,
    GunStoreGuns = 0.22, GunStoreRifles = 0.22,
    GunStoreShotguns = 0.22, GunStorePistols = 0.22,
    PawnShopGuns = 0.45, PawnShopGunsSpecial = 0.35,

    CampingStoreGear = 0.56, CampingStoreCases = 0.34,
    SportStoreAccessories = 0.34, RangerStorageTraps = 0.45,

    ClosetSportsEquipment = 0.35, CrateSports = 0.22,
    CampingLockers = 0.35, CrateCamping = 0.35, SurvivalGear = 0.35,

    PlankStashGun = 0.22, DrugShackWeapons = 0.11,
    FirearmWeapons = 0.17, FirearmWeapons_Mid = 0.17, FirearmWeapons_Late = 0.22,

    GarageFirearms = 0.17,
    GarageCarpentry = 0.06, GarageMechanics = 0.06, GarageMetalwork = 0.06, GarageTools = 0.06,

    ShelfGeneric = 0.06, OtherGeneric = 0.06, Locker = 0.06, CrateRandomJunk = 0.06,
}

-- A crate is shipping stock, so it skips garages, households and every zombie outfit.
local CRATE_LISTS = {
    Hunter = 0.08, HuntingLockers = 0.08,
    RangerStorageGuns = 0.04, RangerLockers = 0.04,

    GunStoreMagsAmmo = 0.05, GunStoreAmmunition = 0.04, GunStoreAccessories = 0.04,
    GunStoreGuns = 0.02, GunStoreRifles = 0.02,
    PawnShopGunsSpecial = 0.03,

    -- Retail stockroom only -- a crate in a glass display case is absurd.
    CampingStoreGear = 0.05, CampingStoreCases = 0.03, RangerStorageTraps = 0.04,

    ClosetSportsEquipment = 0.03, CrateSports = 0.02,
    CampingLockers = 0.03, CrateCamping = 0.03, SurvivalGear = 0.03,
}

-- Half PACK_LISTS on CRATE_LISTS' list-set, priced by PAYLOAD; carries the shaft pack too. loot.md

local MFD_PACK_BASE_LISTS = {
    Hunter = 0.45, HuntingLockers = 0.45,
    RangerStorageGuns = 0.22, RangerLockers = 0.22,
    GunStoreMagsAmmo = 0.32, GunStoreAmmunition = 0.22, GunStoreAccessories = 0.22,
    GunStoreGuns = 0.11, GunStoreRifles = 0.11,
    PawnShopGunsSpecial = 0.17,
    CampingStoreGear = 0.28, CampingStoreCases = 0.17, RangerStorageTraps = 0.22,
    ClosetSportsEquipment = 0.17, CrateSports = 0.11,
    CampingLockers = 0.17, CrateCamping = 0.17, SurvivalGear = 0.17,
}

-- A bigger pack is rarer, and Broadhead is the rarer tier -- CRATE_LISTS' own halving logic.

local MFD_PACK_SCALE = {
    RadBulletPointArrowheadPack5      = 1.0,
    RadBulletPointArrowheadPack10     = 0.5,
    RadBroadheadCarbonArrowheadPack5  = 0.7,
    RadBroadheadCarbonArrowheadPack10 = 0.35,
}

local function addMFDPacks()
    for itemType, scale in pairs(MFD_PACK_SCALE) do
        for listName, weight in pairs(MFD_PACK_BASE_LISTS) do
            addItem(listName, "Base." .. itemType, weight * scale, "arrows")
        end
    end
end

-- Loose + shaft pack must out-supply the heads by PAYLOAD, or shafts cap arrow output. loot.md

local CARBON_ARROW_SHAFT_LISTS = {
    Hunter = 4.0, HuntingLockers = 4.0,
    RangerStorageGuns = 2.0, RangerLockers = 2.0,
    GunStoreMagsAmmo = 2.5, GunStoreAmmunition = 2.0, GunStoreAccessories = 2.0,
    GunStoreGuns = 1.0, GunStoreRifles = 1.0,
    PawnShopGunsSpecial = 1.5,
    CampingStoreGear = 2.5, CampingStoreCases = 1.5, RangerStorageTraps = 2.0,
    ClosetSportsEquipment = 1.5, CrateSports = 1.0,
    CampingLockers = 1.5, CrateCamping = 1.5, SurvivalGear = 1.5,
}

-- Quivers -- deliberately narrower than the bows, and craftable anyway.

-- Colour variants, mechanically identical: each number is the WHOLE quiver's, split evenly.
local QUIVER_TYPES = { "LeatherQuiver", "LeatherQuiver_Gray", "LeatherQuiver_Green" }

local QUIVER_LISTS = {
    Hunter = 6.5, HuntingLockers = 6.5,
    RangerStorageGuns = 3.9, RangerLockers = 3.9,
    ClosetSportsEquipment = 3.9, CrateSports = 2.6,
    PawnShopGuns = 2.6, GunStoreAccessories = 2.6,
    CampingStoreGear = 4.0, CampingStoreCases = 3.25, SportStoreAccessories = 2.6,
    CampingLockers = 1.95, CrateCamping = 1.95, SurvivalGear = 1.95,
}

local function addQuivers(lists)
    for listName, weight in pairs(lists) do
        for _, itemType in ipairs(QUIVER_TYPES) do
            addItem(listName, "Base." .. itemType, weight / #QUIVER_TYPES, "quiver")
        end
    end
end

-- Vehicle loot, keyed by PART table -- by vehicle name would inject three times. loot.md

local VEHICLE_BOWS = {
    HunterTruckBed = 6, HunterGloveBox = 2,
    RangerTruckBed = 4, CamperTruckBed = 3, SurvivalistTruckBed = 3,
}

local VEHICLE_ARROWS = {
    HunterTruckBed = 5.0, HunterGloveBox = 3.0,
    RangerTruckBed = 3.2, CamperTruckBed = 2.4, SurvivalistTruckBed = 2.4,
}

local VEHICLE_PACKS = {
    HunterTruckBed = 0.7, HunterGloveBox = 0.42,
    RangerTruckBed = 0.45, CamperTruckBed = 0.34, SurvivalistTruckBed = 0.34,
}

local VEHICLE_CRATES = {
    HunterTruckBed = 0.06, RangerTruckBed = 0.04,
}

local VEHICLE_QUIVERS = {
    HunterTruckBed = 3.9, RangerTruckBed = 2.6, CamperTruckBed = 1.95,
}

local function addVehicleBows(parts)
    for partName, baseWeight in pairs(parts) do
        for tier, scale in pairs(TIER_SCALE) do
            local perColor = baseWeight * scale / #COLORS
            for _, color in ipairs(COLORS) do
                addVehicle(partName, "Base." .. TIER_PREFIX[tier] .. color, perColor, "bows")
            end
        end
    end
end

local function addVehicleFlat(itemType, parts, category)
    for partName, weight in pairs(parts) do
        addVehicle(partName, "Base." .. itemType, weight, category)
    end
end

local function addVehicleQuivers(parts)
    for partName, weight in pairs(parts) do
        for _, itemType in ipairs(QUIVER_TYPES) do
            addVehicle(partName, "Base." .. itemType, weight / #QUIVER_TYPES, "quiver")
        end
    end
end

-- Zombie-carried gear -- the only way out of a container. Rolls once, so weight ~= percent.

local OUTFIT_BOWS = {
    Outfit_Hunter = 2.25, Outfit_Ghillie = 1.5,
    Outfit_Ranger = 1.1, Outfit_Camper = 0.75, Outfit_Backpacker = 0.6,
    Outfit_Survivalist = 0.75, Outfit_Survivalist_Mid = 0.75, Outfit_Survivalist_Late = 0.75,
    Outfit_Survivalist02 = 0.75, Outfit_Survivalist02_Mid = 0.75, Outfit_Survivalist02_Late = 0.75,
    Outfit_Survivalist03 = 0.75, Outfit_Survivalist03_Mid = 0.75, Outfit_Survivalist03_Late = 0.75,
    Outfit_Survivalist04 = 0.75, Outfit_Survivalist04_Mid = 0.75, Outfit_Survivalist04_Late = 0.75,
    Outfit_Survivalist05 = 0.75, Outfit_Survivalist05_Mid = 0.75, Outfit_Survivalist05_Late = 0.75,
    Outfit_Redneck = 0.45, Outfit_Farmer = 0.45,
}

local OUTFIT_ARROWS = {
    Outfit_Hunter = 10.4, Outfit_Ghillie = 6.5,
    Outfit_Ranger = 5.2, Outfit_Camper = 2.6, Outfit_Backpacker = 1.95,
    Outfit_Survivalist = 2.6, Outfit_Survivalist_Mid = 2.6, Outfit_Survivalist_Late = 2.6,
    Outfit_Survivalist02 = 2.6, Outfit_Survivalist02_Mid = 2.6, Outfit_Survivalist02_Late = 2.6,
    Outfit_Survivalist03 = 2.6, Outfit_Survivalist03_Mid = 2.6, Outfit_Survivalist03_Late = 2.6,
    Outfit_Survivalist04 = 2.6, Outfit_Survivalist04_Mid = 2.6, Outfit_Survivalist04_Late = 2.6,
    Outfit_Survivalist05 = 2.6, Outfit_Survivalist05_Mid = 2.6, Outfit_Survivalist05_Late = 2.6,
    Outfit_Redneck = 1.3, Outfit_Farmer = 1.3,
}

local function addOutfitBows(outfits)
    for outfitName, baseWeight in pairs(outfits) do
        for tier, scale in pairs(TIER_SCALE) do
            local perColor = baseWeight * scale / #COLORS
            for _, color in ipairs(COLORS) do
                addOutfit(outfitName, "Base." .. TIER_PREFIX[tier] .. color, perColor, "bows")
            end
        end
    end
end

local function addOutfitFlat(itemType, outfits, category)
    for outfitName, weight in pairs(outfits) do
        addOutfit(outfitName, "Base." .. itemType, weight, category)
    end
end

-- Skill books, placed where an ARCHER looks, not where vanilla puts BookAiming. Tier 1 weights.

-- Fletching books share BOOK_LISTS/BOOK_TIER_SCALE rather than restating the curve. loot.md.

-- 0.40 not 0.5: RadArcheryLootAudit.lua:334 caps this at 0.42 via CampingStoreBooks. loot.md.
local FLETCHING_BOOK_SHARE = 0.40

local BOOK_FAMILIES = {
    { prefix = "BookArchery",   share = 1.0 },
    { prefix = "BookFletching", share = FLETCHING_BOOK_SHARE },
}

-- Vanilla's thinning curve, verbatim: every base list carrying a full set uses this shape.
local BOOK_TIER_SCALE = { 1, 0.8, 0.6, 0.4, 0.2 }

local BOOK_LISTS = {
    -- CAMPING STORES. CampingStoreBooks is the single best entry -- three rooms draw from it.
    CampingStoreBooks = 10,

    -- The rest of the camping floor, thinner: these are gear shelves, not book shelves.
    CampingStoreGear = 4, CampingStoreCases = 3,

    -- The outdoor-supply magazine rack -- the one shelf in that store that sells reading.
    OutdoorSupplyMagazines = 6,

    -- FISHING STORES. Gear shelf and the staff lockers behind the counter.
    FishingStoreGear = 4, FishingLockers = 2,

    -- HUNTING STORES. Also reached from `gunstore`, the one gun-store placement kept.
    GunStoreMagazineRack = 6,

    -- Hunting stockrooms and the cabin caches that share their theme.
    HuntingLockers = 3, Hunter = 4, Trapper = 3,

    -- LIBRARIES. LibraryOutdoors is the hunting/fishing/nature section; it gets full weight.
    LibraryOutdoors = 10, LibrarySports = 8, LibraryBooks = 4,

    -- The university has no outdoors section, so its sports shelf carries the weight.
    UniversityLibrarySports = 6, UniversityLibraryBooks = 3,
}

local function injectBooks()
    for _, family in ipairs(BOOK_FAMILIES) do
        for listName, baseWeight in pairs(BOOK_LISTS) do
            for tier = 1, 5 do
                addItem(listName, "Base." .. family.prefix .. tier,
                    baseWeight * family.share * BOOK_TIER_SCALE[tier], "books")
            end
        end
    end
end

-- The two Bowyer magazines: one item each, so no tier ladder. Same BOOK_LISTS, same rooms.

-- 0.03, not more: the skill books leave CampingStoreBooks near the 25% cap. bowyer-magazines.md.
local MAGAZINE_SHARE = 0.03

local MAGAZINES = {
    "MagazineBowyerNockFletch",
    "MagazineBowyerSkipShaft",
}

local function injectMagazines()
    for _, itemType in ipairs(MAGAZINES) do
        for listName, baseWeight in pairs(BOOK_LISTS) do
            addItem(listName, "Base." .. itemType, baseWeight * MAGAZINE_SHARE, "books")
        end
    end
end

-- ---------------------------------------------------------------------------

local function injectLoot()
    addBows(BOW_LISTS)
    addFlat("CarbonHuntingArrow", ARROW_LISTS, "arrows")
    addFlat("CarbonArrowPack", PACK_LISTS, "arrows")
    addFlat("CarbonArrowCrate", CRATE_LISTS, "arrows")
    addMFDPacks()
    addFlat("RadCarbonArrowShaft", CARBON_ARROW_SHAFT_LISTS, "arrows")
    addFlat("RadCarbonArrowShaftPack", MFD_PACK_BASE_LISTS, "arrows")
    addQuivers(QUIVER_LISTS)

    addVehicleBows(VEHICLE_BOWS)
    addVehicleFlat("CarbonHuntingArrow", VEHICLE_ARROWS, "arrows")
    addVehicleFlat("CarbonArrowPack", VEHICLE_PACKS, "arrows")
    addVehicleFlat("CarbonArrowCrate", VEHICLE_CRATES, "arrows")
    addVehicleQuivers(VEHICLE_QUIVERS)

    addOutfitBows(OUTFIT_BOWS)
    addOutfitFlat("CarbonHuntingArrow", OUTFIT_ARROWS, "arrows")

    injectBooks()
    injectMagazines()
end

Events.OnInitWorld.Add(injectLoot)
