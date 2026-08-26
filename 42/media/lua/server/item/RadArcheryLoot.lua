require 'Items/ProceduralDistributions'
require 'Items/Distributions'
require 'Vehicles/VehicleDistributions'

if _G.__RADARCHERY_LOOT_DONE then return end
_G.__RADARCHERY_LOOT_DONE = true

-- Every injection attempt is recorded here, including ones that failed because the target
-- list does not exist. RadArcheryLootAudit.lua replays this log against the live tables to
-- prove the injection actually landed. A misspelled list name is otherwise silent — addItem
-- just returns and the item never spawns anywhere, with no error and nothing to notice
-- in-game short of never finding it.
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

-- Zombie loot: Distributions[1].all.Outfit_<name>.items. Same flat {name, weight, ...}
-- shape and the same engine code path (ItemPickerJava reads both), but a different root
-- table, so it needs its own accessor and its own scope in the log.
local function addOutfit(outfitName, itemName, weight)
    local all = Distributions and Distributions[1] and Distributions[1].all
    local outfit = all and all[outfitName]
    record("outfit", outfitName, itemName, weight, (outfit and outfit.items) and true or false)
    if not (outfit and outfit.items) then return end
    table.insert(outfit.items, itemName)
    table.insert(outfit.items, weight)
end

-- Vehicle loot: VehicleDistributions.<name>.items. A third root with the same flat
-- {name, weight, ...} shape, read by the same ItemPickerJava code path, but reached by
-- opening a truck bed or glove box rather than a container in a room -- so it is invisible
-- to the room-reachability check below and needs its own scope in the log.
local function addVehicle(partName, itemName, weight)
    local vd = VehicleDistributions
    local part = vd and vd[partName]
    record("vehicle", partName, itemName, weight, (part and part.items) and true or false)
    if not (part and part.items) then return end
    table.insert(part.items, itemName)
    table.insert(part.items, weight)
end

-- ---------------------------------------------------------------------------
-- HOW A WEIGHT BEHAVES
--
-- A weight in an `items` list is an INDEPENDENT PERCENT CHANCE PER ROLL, and it may be
-- fractional. ItemPickerJava.java:398-418 parses the flat items list, reading each weight
-- as a Double into `ItemPickerItem.chance` (a float); getBaseChance (:2084) and
-- getActualSpawnChance (:2118) then evaluate `chance * 100` against `Rand.Next(10000)`.
-- There is no truncation and no floor. Vanilla relies on this freely — `Key1, 0.5`,
-- `Katana, 0.1`, `ShemaghScarf_Green, 0.01`, `ArmorMag6, 0.001` all appear in the very
-- lists this file targets.
--
-- Do not confuse this with `weightChance` on a room's `procList` entry
-- (Distributions.lua), which IS an integer: ItemPickerJava.java:437 reads it with
-- rawgetInt and :764 clamps anything <= 0 up to 1. That governs which LIST a container
-- draws from, not which item comes out of a list. An earlier version of this file cited
-- those two lines as proof that item weights could not be fractional, and built the whole
-- colour distribution around that mistake. They can.
--
-- Because weights are fractional, a tier's weight in a list is SPLIT EVENLY ACROSS ITS
-- COLOURS (see addBows). The tier keeps the rarity it was tuned for no matter how
-- many colours exist, and every colour is equally findable in every list — which is the
-- point of shipping colours at all. Adding a colour changes no number in this file; it
-- just divides each share by one more. Pink, the eighth, took every share from 1/7 to 1/8.
--
-- REACHABILITY is the constraint that bites BEFORE crowding, and it is the one that got
-- past every check this mod had. A list existing is not the same as a room drawing from
-- it: Distributions.lua maps each room type to the lists its containers roll, and a list
-- no room references -- or one referenced only by rooms the player never associates with
-- the item -- spawns nothing where they look for it. Two examples this file shipped with:
-- `CampingLockers` sounds like a camping store and resolves to `campworkerdorm` lockers,
-- and `GunStoreGuns` sounds like a gun store's racks and is referenced exactly twice, both
-- in `pawnshopoffice`. A player could search camping stores forever and find nothing.
-- RadArcheryLootAudit.lua now resolves every list here back to the rooms that reference
-- it, and fails on a room this mod claims to serve that no injected list reaches.
--
-- CROWDING is the constraint that bites next. Mod weight accumulates across every item
-- targeting a list, so what a player experiences is the SUM of mod weight in a list against
-- that list's vanilla total, not any single weight. Keep every list at or under a quarter
-- mod content. RadGunMod targets many of these same lists, so the audit reports the
-- combined share too when both mods are present. Run `luajit tools/loot-audit-offline.lua`
-- after touching any number here.
-- ---------------------------------------------------------------------------

-- Colour variants of each compound tier. Mechanically identical; they exist for looks.
local COLORS = { "Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink" }

-- Heavy is the rarer find, at half the normal bow's weight everywhere. This is the 2:1
-- tier ratio the mod has always had, now expressed once instead of per line.
local TIER_SCALE = { normal = 1, heavy = 0.5 }
local TIER_PREFIX = { normal = "CompoundBow", heavy = "CompoundBowHeavy" }

-- A list entry's number is the weight for the WHOLE normal tier in that list. addBows
-- scales it by tier and divides by the colour count.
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

-- ---------------------------------------------------------------------------
-- Bows
--
-- Only the compound line is lootable. The carved line (CrudeCarvedBow, CarvedBow,
-- FineCarvedBow) is craft-only behind Carving 1/4/9 and deliberately spawns nowhere —
-- RadArcheryLootAudit.lua fails if one ever appears in a list.
--
-- Every list below was chosen by reading what VANILLA already puts there. Notably absent
-- is GunStoreCases, which sounds like a weapon rack and is not: its seven entries are all
-- Bag_RifleCase* / PistolCase1 / Bag_ProtectiveCaseSmall_Pistol1 and it contains no weapon
-- of any kind. Bows used to spawn there and no longer do.
-- ---------------------------------------------------------------------------

local BOW_LISTS = {
    -- Hunting cabins and lodges. A compound bow's natural home, and the reason
    -- RadArchery reaches further than a pure gun-store spread would.
    Hunter = 12, HuntingLockers = 12,

    -- Park ranger stations: vanilla stocks them with sporting long guns and field kit.
    RangerStorageGuns = 8, RangerLockers = 6, RangerDesk = 3,

    -- Retail. A real gun store does sell compound bows; a pawn shop takes anything.
    -- PawnShopGuns is the ONE list that does not get the full themed x2, and it is not a
    -- taste call: RadGunMod already holds 36.2 weight there against vanilla's 165.0, and
    -- tools/loot-audit-offline.lua:179-181 HARD FAILS a shared list over 25% combined mod
    -- content. That caps RadArchery's total in this list at 18.8. At x1.5 the list lands
    -- at 23.8% combined; at x2 it computes to 24.6% -- passing today and breaking the
    -- first time RadGunMod touches this list. Do not raise it without lowering a
    -- RadGunMod weight in the sibling repo first.
    -- GunStoreGuns is named for a gun store and is not one: its only two procList
    -- references are both in `pawnshopoffice`. It stays because a pawn shop's back office
    -- is a fine place for a traded-in bow, not because it reaches a storefront.
    PawnShopGuns = 6, PawnShopGunsSpecial = 6, GunStoreGuns = 6,

    -- THE STOREFRONT LISTS. These are what a player means by "I searched a gun store".
    -- GunStoreRifles is drawn by the gunstore, hunting, armysurplus and outdoorsupply
    -- display cases; Shotguns and Pistols by the gunstore and outdoorsupply cases. Before
    -- 2026-08-26 GunStoreRifles was the ONLY list in this table any storefront reached,
    -- which is why bows read as nonexistent to players who went looking in the obvious
    -- places.
    -- GunStorePistols is deliberately absent: it is the one gun-store case a long weapon
    -- has no business in, and RadGunMod already holds 37.6 weight there against vanilla's
    -- 126.5, so anything above ~4.5 total from this mod trips the 25% combined hard
    -- failure in tools/loot-audit-offline.lua. Arrows and packs still go there; the bows
    -- are covered by the Rifles and Shotguns cases in the same display case.
    GunStoreRifles = 6, GunStoreShotguns = 5,

    -- CampingStoreGear is the single highest-leverage list in the mod: seven room types
    -- reference it (camping, campingstorage, hunting, outdoorsupply, outdoorsupply_storage,
    -- fishingstorage, armysurplus, pawnshop), and in camping and hunting stores it is on
    -- the counter, the shelves and the generic containers at weightChance 100. It is a
    -- soft-goods list -- canteens, compasses, twine -- so the weight is moderate rather
    -- than what a weapons list would carry, but it is reached constantly.
    CampingStoreGear = 5, CampingStoreCases = 4,

    -- Sport stores. SportStoreAccessories is the sportstore counter; archery is a sport
    -- before it is a survival tool. ClosetSportsEquipment and CrateSports are HOUSE lists
    -- (closet, attic, storage unit, pawnshop) despite the names, and are kept for that.
    SportStoreAccessories = 3,
    ClosetSportsEquipment = 6, CrateSports = 4,

    -- Camping, non-retail: CampingLockers is campworkerdorm lockers and CrateCamping is
    -- sheds, closets, storage units and safehouse stashes. Neither is a camping store.
    CampingLockers = 4, CrateCamping = 4,

    -- People who armed themselves: survivalist caches and criminal stashes.
    SurvivalGear = 2.25, PlankStashGun = 2.25, DrugShackWeapons = 1.1,

    -- The generic firearm spread vanilla uses for guns found in ordinary buildings.
    FirearmWeapons = 1.9, FirearmWeapons_Mid = 2.25, FirearmWeapons_Late = 3,

    -- GARAGES. Deliberately the rarest placement in the mod: a bow forgotten on a garage
    -- shelf next to the paint tins. GarageFirearms is the one garage list vanilla already
    -- stocks with guns, so it gets a normal weight; the other four are tool and workbench
    -- lists and sit at 0.3, which after the tier and colour split is 0.043 per colour —
    -- about a 0.17% chance of any compound bow per garage container.
    GarageFirearms = 2.25,
    GarageCarpentry = 0.45, GarageMechanics = 0.45, GarageMetalwork = 0.45, GarageTools = 0.45,

    -- Ordinary household shelving, lockers and junk crates, so a bow can turn up leaning
    -- in a random room rather than only in themed buildings.
    ShelfGeneric = 0.45, OtherGeneric = 0.45, Locker = 0.45, CrateRandomJunk = 0.45,
}

-- ---------------------------------------------------------------------------
-- Arrows
--
-- The carbon hunting arrow is the loot-only arrow and the mod's ammunition, so it spreads
-- wider and heavier than the bows — a bow you cannot feed is scenery. Carved and tipped
-- carved arrows are craft-only (Carving 1) and spawn nowhere.
-- ---------------------------------------------------------------------------

local ARROW_LISTS = {
    Hunter = 6.4, HuntingLockers = 6.4,
    RangerStorageGuns = 3.2, RangerLockers = 3.2, RangerDesk = 1.6,

    -- The ammunition counters, where vanilla already stocks boxed rounds.
    GunStoreMagsAmmo = 4.8, GunStoreAmmunition = 3.2, GunStoreAccessories = 3.2,
    GunStoreGuns = 1.6, GunStoreRifles = 1.6,
    GunStoreShotguns = 1.6, GunStorePistols = 1.6,
    PawnShopGuns = 3.2, PawnShopGunsSpecial = 2.4,

    -- Retail floors -- see the BOW_LISTS note. RangerStorageTraps is the ranger storage
    -- room's trap shelf, which is snares and hunting kit and nothing else.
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

-- ---------------------------------------------------------------------------
-- Packaged arrows
--
-- WEIGHT IS NOT SUPPLY HERE. A pack is twelve arrows and a crate is sixty, so a pack's
-- weight buys twelve times the ammo the same weight of loose arrows buys. Every number
-- below is derived from a SUPPLY target, never from how often it feels right to find one:
-- 0.14 x the list's loose arrow weight is what lands total supply at ~2.7x the pre-2026-08-26
-- figure, with the crate at pack/12. Setting a pack to "half the arrow rate" would have
-- multiplied a list's ammo supply by about nine.
--
-- This mirrors vanilla, which ships NO loose rounds in any container at all --
-- "Bullets9mm", appears zero times in ProceduralDistributions.lua -- and weights a box of
-- 50 at 30 against a carton of 600 at 1 (:25918-25947), so the bulk container is 30x rarer
-- and delivers LESS total ammo than the boxes do.
--
-- RadArcheryLootAudit.lua enforces the ceiling: supply may not exceed 5x a list's loose
-- arrow weight, and packaging may never appear in a list with no loose arrows.
-- ---------------------------------------------------------------------------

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

-- A crate is shipping stock, not personal kit, so it is DELIBERATELY absent from the
-- garage and generic-household lists a pack reaches, from PawnShopGuns (no headroom left
-- under the combined ceiling -- see the BOW_LISTS note), and from every zombie outfit: a
-- corpse yields a trickle, never a carton.
local CRATE_LISTS = {
    Hunter = 0.08, HuntingLockers = 0.08,
    RangerStorageGuns = 0.04, RangerLockers = 0.04,

    GunStoreMagsAmmo = 0.05, GunStoreAmmunition = 0.04, GunStoreAccessories = 0.04,
    GunStoreGuns = 0.02, GunStoreRifles = 0.02,
    PawnShopGunsSpecial = 0.03,

    -- Retail stockroom shelving only. A crate in a glass display case is absurd, so
    -- GunStoreShotguns/Pistols and the sportstore counter are deliberately absent.
    CampingStoreGear = 0.05, CampingStoreCases = 0.03, RangerStorageTraps = 0.04,

    ClosetSportsEquipment = 0.03, CrateSports = 0.02,
    CampingLockers = 0.03, CrateCamping = 0.03, SurvivalGear = 0.03,
}

-- ---------------------------------------------------------------------------
-- Quivers
--
-- Deliberately NARROWER than the bows. The quiver is hobbyist gear, so it is absent from
-- the garage and generic-household lists a bow reaches: a bow leaning on a garage shelf
-- tells a story, a lone quiver in a junk crate does not.
--
-- Crafted at Tailoring 2 as well, so these weights are a convenience rather than the only
-- route to one.
-- ---------------------------------------------------------------------------

local QUIVER_LISTS = {
    Hunter = 6.5, HuntingLockers = 6.5,
    RangerStorageGuns = 3.9, RangerLockers = 3.9,
    ClosetSportsEquipment = 3.9, CrateSports = 2.6,
    PawnShopGuns = 2.6, GunStoreAccessories = 2.6,
    CampingStoreGear = 4.0, CampingStoreCases = 3.25, SportStoreAccessories = 2.6,
    CampingLockers = 1.95, CrateCamping = 1.95, SurvivalGear = 1.95,
}

-- ---------------------------------------------------------------------------
-- Vehicle loot
--
-- The third root, and the one this mod had nothing in until 2026-08-26. A hunter's pickup
-- parked at a trailhead is the most thematic place in the game to find a bow, and vanilla
-- already stocks HunterTruckBed with 30-30 boxes, ammo straps and rifle cases, so a bow
-- there is not a departure. Both Guns of Marz and Firearms reach these tables; RadArchery
-- did not.
--
-- These are keyed by PART table, not by vehicle: VehicleDistributions.Hunter is a set of
-- REFERENCES (TruckBed, TruckBedOpen and TrailerTrunk all point at HunterTruckBed), so
-- injecting into the part table once covers every vehicle that uses it. Injecting by
-- vehicle name instead would enter the same item three times into one table and trip the
-- audit's double-injection check.
--
-- A glove box is rolls = 1 and small, so it carries a lighter spread and no crate; a crate
-- of sixty arrows only makes sense in a truck bed.
-- ---------------------------------------------------------------------------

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

-- ---------------------------------------------------------------------------
-- Zombie-carried gear
--
-- Container distributions are the only thing the engine spawns procedurally; there is no
-- vanilla hook for placing an item loose on a floor tile or a table top. What vanilla does
-- have is Distributions[1].all.Outfit_<name>, the inventory a zombie wearing that outfit
-- carries, which drops with the corpse — so a compound bow found this way is one you walk
-- up to out in the world rather than one you open a cabinet for. Vanilla already puts hand
-- weapons in these lists (HuntingKnife, SwitchKnife, KnifeButterfly), so a bow is not a
-- departure.
--
-- These lists roll ONCE, so the weight is close to a literal percentage of zombies wearing
-- that outfit. The bow numbers are the tier total before the colour split and are kept
-- deliberately small: at 1.5, roughly one hunter zombie in seventy carries a compound bow.
-- ---------------------------------------------------------------------------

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
end

Events.OnInitWorld.Add(injectLoot)
