require 'Items/ProceduralDistributions'
require 'Items/Distributions'
require 'Vehicles/VehicleDistributions'
require 'Items/Distribution_BagsAndContainers'

if _G.__RADARCHERY_LOOT_DONE then return end
_G.__RADARCHERY_LOOT_DONE = true

-- The log is what RadArcheryLootAudit.lua replays; a misspelled list is otherwise silent.
_G.__RADARCHERY_LOOT_LOG = {}

local function record(scope, listName, itemName, weight, listExists)
    table.insert(_G.__RADARCHERY_LOOT_LOG, {
        scope = scope, list = listName, item = itemName, weight = weight,
        listExists = listExists,
    })
end

-- Container loot: ProceduralDistributions.list[<name>].items
local function addItem(listName, itemName, weight)
    local pd = ProceduralDistributions and ProceduralDistributions.list
    local list = pd and pd[listName]
    record("container", listName, itemName, weight, list and true or false)
    if not list then return end
    table.insert(list.items, itemName)
    table.insert(list.items, weight)
end

-- Zombie loot -- a different root, so its own accessor and its own log scope. loot.md
local function addOutfit(outfitName, itemName, weight)
    local all = Distributions and Distributions[1] and Distributions[1].all
    local outfit = all and all[outfitName]
    record("outfit", outfitName, itemName, weight, (outfit and outfit.items) and true or false)
    if not (outfit and outfit.items) then return end
    table.insert(outfit.items, itemName)
    table.insert(outfit.items, weight)
end

-- Vehicle loot -- a third root, invisible to the room-reachability check. loot.md
local function addVehicle(partName, itemName, weight)
    local vd = VehicleDistributions
    local part = vd and vd[partName]
    record("vehicle", partName, itemName, weight, (part and part.items) and true or false)
    if not (part and part.items) then return end
    table.insert(part.items, itemName)
    table.insert(part.items, weight)
end

-- Bag loot -- the one root that is a flat array rather than a table of lists. loot.md
local function addBag(listName, itemName, weight)
    local list = BagsAndContainers and BagsAndContainers[listName]
    record("bag", listName, itemName, weight, (list and type(list) == "table") and true or false)
    if not (list and type(list) == "table") then return end
    table.insert(list, itemName)
    table.insert(list, weight)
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
                addItem(listName, "Base." .. TIER_PREFIX[tier] .. color, perColor)
            end
        end
    end
end

local function addFlat(itemType, lists)
    for listName, weight in pairs(lists) do
        addItem(listName, "Base." .. itemType, weight)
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

-- Quivers -- deliberately narrower than the bows, and craftable anyway.

local QUIVER_LISTS = {
    Hunter = 6.5, HuntingLockers = 6.5,
    RangerStorageGuns = 3.9, RangerLockers = 3.9,
    ClosetSportsEquipment = 3.9, CrateSports = 2.6,
    PawnShopGuns = 2.6, GunStoreAccessories = 2.6,
    CampingStoreGear = 4.0, CampingStoreCases = 3.25, SportStoreAccessories = 2.6,
    CampingLockers = 1.95, CrateCamping = 1.95, SurvivalGear = 1.95,
}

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
                addVehicle(partName, "Base." .. TIER_PREFIX[tier] .. color, perColor)
            end
        end
    end
end

local function addVehicleFlat(itemType, parts)
    for partName, weight in pairs(parts) do
        addVehicle(partName, "Base." .. itemType, weight)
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
                addOutfit(outfitName, "Base." .. TIER_PREFIX[tier] .. color, perColor)
            end
        end
    end
end

local function addOutfitFlat(itemType, outfits)
    for outfitName, weight in pairs(outfits) do
        addOutfit(outfitName, "Base." .. itemType, weight)
    end
end

-- Skill books. NOT authored -- they mirror vanilla's BookAiming placement. loot.md

local BOOK_SOURCE_PREFIX = "BookAiming"
local BOOK_PREFIX        = "BookArchery"

-- Measured against the shipped game on 2026-08-28. Read the note above before changing one.
local BOOK_EXPECTED = { container = 23, vehicle = 8, bag = 1 }

-- Snapshots the array length first: every caller appends to the array this reads.
local function collectBookWeights(items)
    local found = nil
    local n = #items
    for i = 1, n - 1, 2 do
        local name = items[i]
        if type(name) == "string" then
            local tier = name:match("^" .. BOOK_SOURCE_PREFIX .. "([1-5])$")
            if tier then
                found = found or {}
                found[tonumber(tier)] = items[i + 1]
            end
        end
    end
    return found
end

-- Deduped by TABLE IDENTITY, not by name -- vanilla aliases arrays under keys. loot.md
local function mirrorBooks(entries, inject)
    local seen, count = {}, 0
    for listName, items in entries do
        if type(items) == "table" and not seen[items] then
            seen[items] = true
            local weights = collectBookWeights(items)
            if weights then
                count = count + 1
                for tier = 1, 5 do
                    if weights[tier] then
                        inject(listName, "Base." .. BOOK_PREFIX .. tier, weights[tier])
                    end
                end
            end
        end
    end
    return count
end

-- Yields only arrays holding items, so grouping tables are skipped, not injected into.
local function itemsIterator(root, unwrap)
    local t = root or {}
    local k, v
    return function()
        repeat
            k, v = next(t, k)
            if k == nil then return nil end
            local items = unwrap(v)
            if items then return k, items end
        until false
    end
end

local function wrappedItems(v)
    if type(v) == "table" and type(v.items) == "table" then return v.items end
    return nil
end

-- Flat arrays only: a bag table's `items` references one, so both shapes would double.
local function flatItems(v)
    if type(v) == "table" and type(v[1]) == "string" then return v end
    return nil
end

-- The themed half the mirror cannot give; one number per list, thinned by tier. loot.md

local BOOK_TIER_SCALE = { 1, 0.8, 0.6, 0.4, 0.2 }

-- HuntingLockers, SurvivalGear and Trapper are absent: the mirror already reaches them.
local BOOK_LISTS = {
    -- Hunting cabins. The one place the themed weight sits above vanilla's own.
    Hunter = 2,

    -- The storefronts -- what finding one in a camping store actually means. loot.md
    CampingStoreGear = 3, CampingStoreCases = 2,

    -- The sportstore counter -- where a beginner's manual would actually be sold.
    SportStoreAccessories = 2,

    -- Park ranger stations -- the storage room's trap shelf.
    RangerStorageGuns = 2, RangerLockers = 2, RangerDesk = 1.5, RangerStorageTraps = 2,

    -- House lists despite the names, kept for the same reason BOW_LISTS keeps them.
    ClosetSportsEquipment = 1.5, CrateSports = 1,

    -- Camping, non-retail, and deliberately lighter than the storefront pair above.
    CampingLockers = 1, CrateCamping = 1,
}

local function injectBooks()
    local got = {
        container = mirrorBooks(
            itemsIterator(ProceduralDistributions and ProceduralDistributions.list, wrappedItems),
            addItem),
        vehicle   = mirrorBooks(itemsIterator(VehicleDistributions, wrappedItems), addVehicle),
        bag       = mirrorBooks(itemsIterator(BagsAndContainers, flatItems), addBag),
    }

    -- `mirrored` is read back out of the log, so the test asks what actually landed.
    local mirrored = {}
    for _, entry in ipairs(_G.__RADARCHERY_LOOT_LOG) do
        if entry.scope == "container" and entry.item:match("^Base%." .. BOOK_PREFIX .. "[1-5]$") then
            mirrored[entry.list] = true
        end
    end

    for listName, baseWeight in pairs(BOOK_LISTS) do
        if mirrored[listName] then
            print(("[RadArchery] Skill book list '%s' is in BOTH the vanilla mirror and "
                .. "BOOK_LISTS -- the themed entry was skipped to avoid a double injection. "
                .. "The base game has started stocking %s there; drop it from BOOK_LISTS.")
                :format(listName, BOOK_SOURCE_PREFIX))
        else
            for tier = 1, 5 do
                addItem(listName, "Base." .. BOOK_PREFIX .. tier,
                    baseWeight * BOOK_TIER_SCALE[tier])
            end
        end
    end

    -- Not behind RadArchery.Debug: books that spawn nowhere look exactly like bad luck.
    for scope, expected in pairs(BOOK_EXPECTED) do
        if got[scope] ~= expected then
            print(("[RadArchery] Skill book loot MIRROR MISMATCH in %s scope: copied %d "
                .. "vanilla %s list(s), expected %d. The base game has moved its skill "
                .. "books -- re-run tools/loot-audit-offline.lua and update BOOK_EXPECTED.")
                :format(scope, got[scope], BOOK_SOURCE_PREFIX, expected))
        end
    end
end

-- ---------------------------------------------------------------------------

local function injectLoot()
    addBows(BOW_LISTS)
    addFlat("CarbonHuntingArrow", ARROW_LISTS)
    addFlat("CarbonArrowPack", PACK_LISTS)
    addFlat("CarbonArrowCrate", CRATE_LISTS)
    addFlat("LeatherQuiver", QUIVER_LISTS)

    addVehicleBows(VEHICLE_BOWS)
    addVehicleFlat("CarbonHuntingArrow", VEHICLE_ARROWS)
    addVehicleFlat("CarbonArrowPack", VEHICLE_PACKS)
    addVehicleFlat("CarbonArrowCrate", VEHICLE_CRATES)
    addVehicleFlat("LeatherQuiver", VEHICLE_QUIVERS)

    addOutfitBows(OUTFIT_BOWS)
    addOutfitFlat("CarbonHuntingArrow", OUTFIT_ARROWS)

    injectBooks()
end

Events.OnInitWorld.Add(injectLoot)
