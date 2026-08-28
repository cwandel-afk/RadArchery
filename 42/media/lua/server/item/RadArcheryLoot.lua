require 'Items/ProceduralDistributions'
require 'Items/Distributions'
require 'Vehicles/VehicleDistributions'
require 'Items/Distribution_BagsAndContainers'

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

-- Bag loot: BagsAndContainers.<name>, a FLAT {name, weight, ...} array with no `items`
-- wrapper of its own -- a fourth root, and the only one this mod reaches that is not a
-- table of lists. BagsAndContainers.SurvivorItems is referenced BY three bag tables
-- (SurvivorBag, SurvivorBag_Mid and SurvivorBag_Late all set `items = ...SurvivorItems`),
-- so injecting into the array once covers all three -- exactly as injecting into a vehicle
-- PART table covers every vehicle that references it. Injecting per bag instead would enter
-- the same item three times into one array.
local function addBag(listName, itemName, weight)
    local list = BagsAndContainers and BagsAndContainers[listName]
    record("bag", listName, itemName, weight, (list and type(list) == "table") and true or false)
    if not (list and type(list) == "table") then return end
    table.insert(list, itemName)
    table.insert(list, weight)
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
-- Skill books
--
-- THESE WEIGHTS ARE NOT AUTHORED. Every other table in this file is a curated placement
-- decision; this one is a MIRROR. The brief was that the Archery books spawn exactly where
-- the Aiming and Reloading books do, and those two turn out to be byte-identical to each
-- other in all three roots they appear in -- 23 procedural lists, 8 vehicle part tables and
-- one bag array, the same tier weights in every one. So the right implementation is not to
-- transcribe 32 tables of numbers that would silently rot the first time the base game
-- retunes a list; it is to read vanilla's own placement at load and copy it.
--
-- BookAiming is the twin we read rather than BookReloading. They agree today; if a patch
-- ever splits them this file follows Aiming, and the count assertion below is what surfaces
-- the change -- not a wrong number nobody notices.
--
-- WHAT A MIRROR COSTS. It can find nothing and report success -- the exact failure class
-- this file's log exists to catch -- so the counts are asserted rather than trusted. A game
-- patch that renames the books, or a load-order change that runs this before the
-- distribution tables are populated, drops a count to zero and prints. Do NOT relax these
-- numbers to quiet a print: they are measurements of the shipped game, and
-- tools/loot-audit-offline.lua re-derives them from the same vanilla files.
--
-- TIERS ARE MIRRORED INDIVIDUALLY, never summed and redistributed. Vanilla thins the higher
-- tiers within a list (10/8/6/4/2 on a gun-store literature shelf) and several lists carry
-- only tiers 1-3 or only 4-5. That shape IS the placement: collapsing it to one number per
-- list would put Archery V on a living-room shelf where vanilla puts no book above tier 3.
-- ---------------------------------------------------------------------------

local BOOK_SOURCE_PREFIX = "BookAiming"
local BOOK_PREFIX        = "BookArchery"

-- Measured against the shipped game on 2026-08-28. Read the note above before changing one.
local BOOK_EXPECTED = { container = 23, vehicle = 8, bag = 1 }

-- Reads a flat {name, weight, ...} array and returns {tier = weight} for the twin's entries,
-- or nil if the array holds none.
--
-- The array length is snapshotted before the walk. Every caller appends to the SAME array
-- this reads, so scanning and injecting in one pass would walk over the entries it had just
-- added -- and because those are BookArchery rather than BookAiming it would not loop
-- forever, it would quietly read past the end of what it meant to examine.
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

-- Mirrors one root. `entries` is an iterator yielding (listName, itemsArray); `inject` is
-- the matching accessor above. Returns how many lists were copied, for the assertion.
--
-- DEDUPED BY TABLE IDENTITY, not by name. Vanilla aliases the same array under more than one
-- key -- three bag tables share SurvivorItems, and the vehicle tables are built from
-- references -- so a name-keyed walk can hand the same array over twice and double every
-- weight in it. That is invisible afterwards: the list simply spawns books at twice the
-- intended rate, with a log that looks correct because both injections really did land.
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

-- The three iterators. Each yields only the arrays that actually hold items, so the grouping
-- tables above them (VehicleDistributions.Hunter, whose fields are references to part tables)
-- are skipped rather than injected into.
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

-- Only the FLAT arrays at the top of BagsAndContainers, identified by a string in slot 1.
-- The bag tables themselves ({rolls =, items =, junk =}) are skipped deliberately: their
-- `items` is a reference to one of these arrays, so accepting both shapes here would enter
-- every book twice. Vanilla puts skill books in exactly one of these arrays, which is what
-- BOOK_EXPECTED.bag pins.
local function flatItems(v)
    if type(v) == "table" and type(v[1]) == "string" then return v end
    return nil
end

-- ---------------------------------------------------------------------------
-- Skill books, part two: the archery-themed placement the mirror cannot give us.
--
-- The mirror above is faithful, and that is exactly its limit. Vanilla puts its firearm
-- books where FIREARM books belong -- gun stores, army surplus, bookshops, police laundry --
-- and touches NONE of the camping, hunting, ranger or sport lists this mod is otherwise
-- built around. Mirroring alone would ship an archery manual that a player could only find
-- by searching a gun store, while every bow, arrow and quiver in the mod is waiting in the
-- hunting lodge next door.
--
-- So this table is authored, in the same terms as BOW_LISTS and QUIVER_LISTS above: chosen
-- by what vanilla already stocks in each list, checked for room reachability by the audit,
-- and kept well under the crowding ceiling. It is the ONLY part of the book placement that
-- is a judgement call; everything the mirror covers stays vanilla's.
--
-- ONE NUMBER PER LIST, THINNED ACROSS TIERS BY VANILLA'S OWN RATIO. Every vanilla list that
-- carries a full set of skill books thins the higher tiers the same way -- GunStoreLiterature
-- is 10/8/6/4/2, BookstoreBooks 1/0.8/0.6/0.4/0.2, GarageFirearms and PoliceLaundry the same
-- shape -- so the entry below is the tier-1 weight and BOOK_TIER_SCALE reproduces the curve.
-- Writing five numbers per list instead would be five chances to drift from that shape.
--
-- A LIST MAY APPEAR HERE OR IN THE MIRROR, NEVER BOTH. Injecting into a list twice is the
-- one book defect the loot audit reports as a hard failure ("present 2 times"), and it is
-- reachable without anyone editing this file: a future patch that puts BookAiming into, say,
-- Hunter would make the mirror and this table collide. injectBooks resolves that in the
-- mirror's favour and prints, rather than trusting these two tables to stay disjoint.
-- ---------------------------------------------------------------------------

local BOOK_TIER_SCALE = { 1, 0.8, 0.6, 0.4, 0.2 }

-- WHAT IS DELIBERATELY ABSENT, because vanilla already covers it and a second entry would
-- be a double injection: HuntingLockers, SurvivalGear and Trapper all carry BookAiming
-- already, so the mirror reaches the hunting-locker shelf, the survivalist cache and the
-- trapper's kit without help. `Hunter` -- the hunting cabin list proper -- does not, which
-- is the gap this table's first entry closes. Do not "complete the set" by adding the other
-- three back: injectBooks would skip them and print on every world load.
--
-- These names were read out of the LOADED tables, not grepped:
--     RADARCHERY_BOOK_LISTS=1 luajit tools/loot-audit-offline.lua
-- A regex over ProceduralDistributions.lua gets this wrong -- the file mixes tab and
-- four-space indentation, and a name-matching pass attributed HuntingLockers' books to a
-- neighbouring list. That mistake is invisible here and shows up only as the collision
-- print above.
local BOOK_LISTS = {
    -- Hunting cabins and lodges. Vanilla stocks HuntingLockers at base 1 and leaves Hunter
    -- with nothing, so this is the one place the themed weight sits above vanilla's own --
    -- an archery manual belongs in a hunting cabin more than a rifle manual does.
    Hunter = 2,

    -- THE STOREFRONTS, and the reason this table exists at all. CampingStoreGear is the
    -- highest-leverage list in the mod -- eight room types reference it, and in camping and
    -- hunting stores it is on the counter, the shelves AND the generic containers at
    -- weightChance 100 (see the BOW_LISTS note). CampingStoreCases is the display case
    -- beside it. These two are what "found it in a camping store" actually means.
    CampingStoreGear = 3, CampingStoreCases = 2,

    -- The sportstore counter. Archery is a sport before it is a survival skill, and a sport
    -- store is where a beginner's manual would actually be sold.
    SportStoreAccessories = 2,

    -- Park ranger stations. RangerStorageTraps is the storage room's trap shelf -- snares and
    -- hunting kit and nothing else -- which is where a field manual belongs.
    RangerStorageGuns = 2, RangerLockers = 2, RangerDesk = 1.5, RangerStorageTraps = 2,

    -- HOUSE lists despite the names (closet, attic, storage unit, pawnshop), kept for the
    -- same reason BOW_LISTS keeps them: someone's old hobby, boxed up.
    ClosetSportsEquipment = 1.5, CrateSports = 1,

    -- Camping, non-retail: CampingLockers is campworkerdorm lockers and CrateCamping is
    -- sheds, closets, storage units and safehouse stashes. Neither is a camping store, and
    -- both are deliberately lighter than the storefront pair above.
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

    -- The themed supplement. `mirrored` is read back out of the log rather than recomputed,
    -- so the collision test asks the only question that matters -- did the mirror ALREADY put
    -- a book in this list -- instead of re-deriving an answer that could drift from it.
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

    -- Deliberately NOT behind RadArchery.Debug. A mirror that copied nothing is a feature
    -- that reports success while shipping books that spawn in no container in the world,
    -- which in game is indistinguishable from bad luck.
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
