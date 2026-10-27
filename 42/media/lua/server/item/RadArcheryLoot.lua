require 'Items/ProceduralDistributions'
require 'Items/Distributions'
require 'Vehicles/VehicleDistributions'

RadArchery = RadArchery or {}
if RadArchery.lootDone then return end
RadArchery.lootDone = true

-- Without this a continued SP save reads every loot slider back as 100% -- loot.md has the chain.
local function refreshSandboxVarsForContinuedSave()
    if isServer() then return end
    getSandboxOptions():load()
end
Events.OnPreDistributionMerge.Add(refreshSandboxVarsForContinuedSave)

-- The log is what RadArcheryLootAudit.lua replays; a misspelled list is otherwise silent.
RadArchery.lootLog = {}

local function record(scope, listName, itemName, weight, listExists)
    table.insert(RadArchery.lootLog, {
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

-- Heavy is half the normal bow's weight everywhere -- the mod's 2:1 tier ratio.
local TIER_SCALE = { normal = 1, heavy = 0.5 }
local TIER_PREFIX = { normal = "RadCompoundBow", heavy = "RadHeavyCompoundBow" }

-- Each number is the WHOLE normal tier's weight; one entry per tier, colour rolls at spawn. loot.md
local function addBows(lists)
    for listName, baseWeight in pairs(lists) do
        for tier, scale in pairs(TIER_SCALE) do
            addItem(listName, "Base." .. TIER_PREFIX[tier], baseWeight * scale, "bows")
        end
    end
end

-- Factory recurve: ONE entry per list at this share of the light compound's weight. loot.md
local MANUFACTURED_ID = "Base.RadManufacturedRecurveBow"
local MANUFACTURED_SHARE = 0.75
-- RadGunMod crowds these two past 25% combined at the share; absolute weights. loot.md
local MANUFACTURED_CAPS = { PawnShopGuns = 3.0, GunStoreRifles = 3.75 }

local function addManufactured(adder, lists, caps)
    for listName, baseWeight in pairs(lists) do
        local weight = (caps and caps[listName]) or baseWeight * MANUFACTURED_SHARE
        adder(listName, MANUFACTURED_ID, weight, "bows")
    end
end

local function addFlat(itemType, lists, category)
    for listName, weight in pairs(lists) do
        addItem(listName, "Base." .. itemType, weight, category)
    end
end

-- Bows. Only the compounds and the factory recurve are lootable; the carved line never. loot.md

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
local QUIVER_TYPES = { "RadLeatherQuiver", "RadLeatherQuiverGray", "RadLeatherQuiverGreen" }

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
            addVehicle(partName, "Base." .. TIER_PREFIX[tier], baseWeight * scale, "bows")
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
            addOutfit(outfitName, "Base." .. TIER_PREFIX[tier], baseWeight * scale, "bows")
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
    { prefix = "RadBookArchery",   share = 1.0 },
    { prefix = "RadBookFletching", share = FLETCHING_BOOK_SHARE },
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

-- The three Bowyer magazines: one item each, so no tier ladder. Same BOOK_LISTS, same rooms.

-- Three at 0.02 = the old two at 0.03: CampingStoreBooks sits at the 25% cap. bowyer-magazines.md.
local MAGAZINE_SHARE = 0.02

local MAGAZINES = {
    "RadMagazineBowyerNockFletch",
    "RadMagazineBowyerSkipShaft",
    "RadMagazineBowyerSpecialArrows",
}

local function injectMagazines()
    for _, itemType in ipairs(MAGAZINES) do
        for listName, baseWeight in pairs(BOOK_LISTS) do
            addItem(listName, "Base." .. itemType, baseWeight * MAGAZINE_SHARE, "books")
        end
    end
end

-- The crossbow: loot-only and rare, a quarter of the light compound's weight per list.
local CROSSBOW_ID = "Base.RadCrossbow"
local CROSSBOW_SHARE = 0.25

-- Never household shelving, the workshop garages, or the two lists RadGunMod caps. loot.md
local CROSSBOW_EXCLUDED = {
    ShelfGeneric = true, OtherGeneric = true, Locker = true, CrateRandomJunk = true,
    GarageCarpentry = true, GarageMechanics = true, GarageMetalwork = true, GarageTools = true,
    PawnShopGuns = true, GunStoreRifles = true,
}

-- Bolts ride with the crossbow at a multiple of its weight; an item spawns singly.
local CROSSBOW_BOLTS = { RadFletchedBolt = 4, RadMetalTippedBolt = 2, RadPinpointCarbonBolt = 1 }

-- Derived from the bow tables, so a list retuned for the bows moves the crossbow with it.
local function crossbowLists(lists, excluded)
    local out = {}
    for listName, weight in pairs(lists) do
        if not (excluded and excluded[listName]) then
            out[listName] = weight * CROSSBOW_SHARE
        end
    end
    return out
end

local CROSSBOW_LISTS = crossbowLists(BOW_LISTS, CROSSBOW_EXCLUDED)
local VEHICLE_CROSSBOW = crossbowLists(VEHICLE_BOWS)
local OUTFIT_CROSSBOW = crossbowLists(OUTFIT_BOWS)

local function addCrossbow(adder, lists)
    for listName, weight in pairs(lists) do
        adder(listName, CROSSBOW_ID, weight, "bows")
        for boltType, factor in pairs(CROSSBOW_BOLTS) do
            adder(listName, "Base." .. boltType, weight * factor, "arrows")
        end
    end
end

-- Field guide: half the crossbow's weight plus two shops. Not MAGAZINES: CampingStoreBooks is full.
local UFO_SHARE_OF_CROSSBOW = 0.5
local UFO_SHOP_LISTS = { BookstoreOutdoors = 0.3, MagazineRackMixed = 0.1 }

local function injectCrossbowMagazine()
    for listName, weight in pairs(CROSSBOW_LISTS) do
        addItem(listName, RadArchery.CrossbowCockMagItem, weight * UFO_SHARE_OF_CROSSBOW, "books")
    end
    for listName, weight in pairs(UFO_SHOP_LISTS) do
        addItem(listName, RadArchery.CrossbowCockMagItem, weight, "books")
    end
end

-- The slingshot: toy and sport containers; loot-only; rarer than its ammo.
local SLINGSHOT_LISTS = { CrateToys = 1.2, GiftStoreToys = 1.0, GigamartToys = 1.0,
    BedroomSidetableChild = 0.6, ClosetSportsEquipment = 0.8, CrateSports = 0.6,
    SportStoreAccessories = 0.6 }
-- Marbles: toy and sport containers; loot-only; commoner than the slingshot that fires them.
local MARBLE_LISTS = { CrateToys = 6, GiftStoreToys = 5, GigamartToys = 5,
    BedroomSidetableChild = 4, ClosetSportsEquipment = 1.5, CrateSports = 1.0,
    SportStoreAccessories = 1.0 }
-- A pouch holds 20, so a tenth of a list's loose weight doubles that list's marble payload.
local MARBLE_POUCH_SHARE = 0.1

local function addMarblePouches()
    for listName, weight in pairs(MARBLE_LISTS) do
        addItem(listName, "Base.RadMarblePouch", weight * MARBLE_POUCH_SHARE, "arrows")
    end
end

-- Primers: gun and ammo lists only; not toys, nor the four gun lists RadGunMod crowds. loot.md
local PRIMER_LISTS = { GunStoreAmmunition = 3, GunStoreMagsAmmo = 2, GunStoreShotguns = 1.5,
    ArmyStorageAmmunition = 2, SWATStorageAmmunition = 1, FirearmWeapons = 0.6,
    FirearmWeapons_Mid = 0.8, FirearmWeapons_Late = 1, GarageFirearms = 0.8, Hunter = 1,
    HuntingLockers = 1 }
-- Its own share, not MARBLE_POUCH_SHARE, so retuning marbles never moves primers.
local PRIMER_PACK_SHARE = 0.1

local function addPrimers()
    addFlat("RadShotgunPrimer", PRIMER_LISTS, "arrows")
    for listName, weight in pairs(PRIMER_LISTS) do
        addItem(listName, "Base.RadShotgunPrimerPack", weight * PRIMER_PACK_SHARE, "arrows")
    end
end

-- Bearings: slingshot lists (rarer than marbles), mechanics, hunting; never GunStoreCases. loot.md
local BEARING_LISTS = { CrateToys = 1.5, GiftStoreToys = 1.2, GigamartToys = 1.2,
    BedroomSidetableChild = 1.0, ClosetSportsEquipment = 0.4, CrateSports = 0.25,
    SportStoreAccessories = 0.25, MechanicShelfTools = 1.5, ToolCabinetMechanics = 1.0,
    GarageMechanics = 0.8, Hunter = 0.5, HuntingLockers = 0.5 }
-- Its own share, not MARBLE_POUCH_SHARE, so retuning marbles never moves bearings.
local BEARING_PACK_SHARE = 0.1

local function addBearings()
    addFlat("RadBallBearing", BEARING_LISTS, "arrows")
    for listName, weight in pairs(BEARING_LISTS) do
        addItem(listName, "Base.RadBallBearingPack", weight * BEARING_PACK_SHARE, "arrows")
    end
end

-- ---------------------------------------------------------------------------

local function injectLoot()
    addBows(BOW_LISTS)
    addManufactured(addItem, BOW_LISTS, MANUFACTURED_CAPS)
    addCrossbow(addItem, CROSSBOW_LISTS)
    addFlat("RadSlingshot", SLINGSHOT_LISTS, "bows")
    addFlat("RadMarble", MARBLE_LISTS, "arrows")
    addMarblePouches()
    addPrimers()
    addBearings()
    addFlat("RadPinpointCarbonArrow", ARROW_LISTS, "arrows")
    addFlat("RadPinpointCarbonArrowPack", PACK_LISTS, "arrows")
    addFlat("RadPinpointCarbonArrowCrate", CRATE_LISTS, "arrows")
    addMFDPacks()
    addFlat("RadCarbonArrowShaft", CARBON_ARROW_SHAFT_LISTS, "arrows")
    addFlat("RadCarbonArrowShaftPack", MFD_PACK_BASE_LISTS, "arrows")
    addQuivers(QUIVER_LISTS)

    addVehicleBows(VEHICLE_BOWS)
    addManufactured(addVehicle, VEHICLE_BOWS)
    addCrossbow(addVehicle, VEHICLE_CROSSBOW)
    addVehicleFlat("RadPinpointCarbonArrow", VEHICLE_ARROWS, "arrows")
    addVehicleFlat("RadPinpointCarbonArrowPack", VEHICLE_PACKS, "arrows")
    addVehicleFlat("RadPinpointCarbonArrowCrate", VEHICLE_CRATES, "arrows")
    addVehicleQuivers(VEHICLE_QUIVERS)

    addOutfitBows(OUTFIT_BOWS)
    addManufactured(addOutfit, OUTFIT_BOWS)
    addCrossbow(addOutfit, OUTFIT_CROSSBOW)

    addOutfitFlat("RadPinpointCarbonArrow", OUTFIT_ARROWS, "arrows")

    injectBooks()
    injectMagazines()
    injectCrossbowMagazine()
end

Events.OnInitWorld.Add(injectLoot)
