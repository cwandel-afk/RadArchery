require 'Items/ProceduralDistributions'
require 'Items/Distributions'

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
-- CROWDING is the constraint that actually bites. Mod weight accumulates across every item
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
    Hunter = 6, HuntingLockers = 6,

    -- Park ranger stations: vanilla stocks them with sporting long guns and field kit.
    RangerStorageGuns = 4, RangerLockers = 3, RangerDesk = 1.5,

    -- Retail. A real gun store does sell compound bows; a pawn shop takes anything.
    PawnShopGuns = 4, PawnShopGunsSpecial = 3, GunStoreGuns = 3, GunStoreRifles = 2.5,

    -- Sporting goods and the household sports closet — archery is a sport before it is
    -- a survival tool, and this is where a pre-outbreak hobbyist's bow was kept.
    ClosetSportsEquipment = 3, CrateSports = 2,

    -- Camping.
    CampingLockers = 2, CrateCamping = 2,

    -- People who armed themselves: survivalist caches and criminal stashes.
    SurvivalGear = 1.5, PlankStashGun = 1.5, DrugShackWeapons = 0.75,

    -- The generic firearm spread vanilla uses for guns found in ordinary buildings.
    FirearmWeapons = 1.25, FirearmWeapons_Mid = 1.5, FirearmWeapons_Late = 2,

    -- GARAGES. Deliberately the rarest placement in the mod: a bow forgotten on a garage
    -- shelf next to the paint tins. GarageFirearms is the one garage list vanilla already
    -- stocks with guns, so it gets a normal weight; the other four are tool and workbench
    -- lists and sit at 0.3, which after the tier and colour split is 0.043 per colour —
    -- about a 0.17% chance of any compound bow per garage container.
    GarageFirearms = 1.5,
    GarageCarpentry = 0.3, GarageMechanics = 0.3, GarageMetalwork = 0.3, GarageTools = 0.3,

    -- Ordinary household shelving, lockers and junk crates, so a bow can turn up leaning
    -- in a random room rather than only in themed buildings.
    ShelfGeneric = 0.3, OtherGeneric = 0.3, Locker = 0.3, CrateRandomJunk = 0.3,
}

-- ---------------------------------------------------------------------------
-- Arrows
--
-- The carbon hunting arrow is the loot-only arrow and the mod's ammunition, so it spreads
-- wider and heavier than the bows — a bow you cannot feed is scenery. Carved and tipped
-- carved arrows are craft-only (Carving 1) and spawn nowhere.
-- ---------------------------------------------------------------------------

local ARROW_LISTS = {
    Hunter = 8, HuntingLockers = 8,
    RangerStorageGuns = 4, RangerLockers = 4, RangerDesk = 2,

    -- The ammunition counters, where vanilla already stocks boxed rounds.
    GunStoreMagsAmmo = 6, GunStoreAmmunition = 4, GunStoreAccessories = 4,
    GunStoreGuns = 2, GunStoreRifles = 2,
    PawnShopGuns = 4, PawnShopGunsSpecial = 3,

    ClosetSportsEquipment = 3, CrateSports = 2,
    CampingLockers = 3, CrateCamping = 3, SurvivalGear = 3,

    PlankStashGun = 2, DrugShackWeapons = 1,
    FirearmWeapons = 1.5, FirearmWeapons_Mid = 1.5, FirearmWeapons_Late = 2,

    GarageFirearms = 1.5,
    GarageCarpentry = 0.5, GarageMechanics = 0.5, GarageMetalwork = 0.5, GarageTools = 0.5,

    ShelfGeneric = 0.5, OtherGeneric = 0.5, Locker = 0.5, CrateRandomJunk = 0.5,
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
    Hunter = 5, HuntingLockers = 5,
    RangerStorageGuns = 3, RangerLockers = 3,
    ClosetSportsEquipment = 3, CrateSports = 2,
    PawnShopGuns = 2, GunStoreAccessories = 2,
    CampingLockers = 1.5, CrateCamping = 1.5, SurvivalGear = 1.5,
}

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
    Outfit_Hunter = 1.5, Outfit_Ghillie = 1,
    Outfit_Ranger = 0.75, Outfit_Camper = 0.5, Outfit_Backpacker = 0.4,
    Outfit_Survivalist = 0.5, Outfit_Survivalist_Mid = 0.5, Outfit_Survivalist_Late = 0.5,
    Outfit_Survivalist02 = 0.5, Outfit_Survivalist02_Mid = 0.5, Outfit_Survivalist02_Late = 0.5,
    Outfit_Survivalist03 = 0.5, Outfit_Survivalist03_Mid = 0.5, Outfit_Survivalist03_Late = 0.5,
    Outfit_Survivalist04 = 0.5, Outfit_Survivalist04_Mid = 0.5, Outfit_Survivalist04_Late = 0.5,
    Outfit_Survivalist05 = 0.5, Outfit_Survivalist05_Mid = 0.5, Outfit_Survivalist05_Late = 0.5,
    Outfit_Redneck = 0.3, Outfit_Farmer = 0.3,
}

local OUTFIT_ARROWS = {
    Outfit_Hunter = 8, Outfit_Ghillie = 5,
    Outfit_Ranger = 4, Outfit_Camper = 2, Outfit_Backpacker = 1.5,
    Outfit_Survivalist = 2, Outfit_Survivalist_Mid = 2, Outfit_Survivalist_Late = 2,
    Outfit_Survivalist02 = 2, Outfit_Survivalist02_Mid = 2, Outfit_Survivalist02_Late = 2,
    Outfit_Survivalist03 = 2, Outfit_Survivalist03_Mid = 2, Outfit_Survivalist03_Late = 2,
    Outfit_Survivalist04 = 2, Outfit_Survivalist04_Mid = 2, Outfit_Survivalist04_Late = 2,
    Outfit_Survivalist05 = 2, Outfit_Survivalist05_Mid = 2, Outfit_Survivalist05_Late = 2,
    Outfit_Redneck = 1, Outfit_Farmer = 1,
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
    addFlat("LeatherQuiver", QUIVER_LISTS)

    addOutfitBows(OUTFIT_BOWS)
    addOutfitFlat("CarbonHuntingArrow", OUTFIT_ARROWS)
end

Events.OnInitWorld.Add(injectLoot)
