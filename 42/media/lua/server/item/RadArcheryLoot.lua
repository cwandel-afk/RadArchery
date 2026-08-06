require 'Items/ProceduralDistributions'

if _G.__RADARCHERY_LOOT_DONE then return end
_G.__RADARCHERY_LOOT_DONE = true

local function addItem(listName, itemName, weight)
    local pd = ProceduralDistributions and ProceduralDistributions.list
    if not (pd and pd[listName]) then return end
    table.insert(pd[listName].items, itemName)
    table.insert(pd[listName].items, weight)
end

local function injectLoot()
    -- The crossbow and its bolts were removed on 2026-08-03 and took their entries with
    -- them (PawnShopGuns / GunStoreCases / GunStoreMagsAmmo). Restore them with the item.

    -- Bows -- compound bows are the only lootable bows. The carved line is craft-only
    -- (Carving 1/4/9) and deliberately spawns nowhere.
    -- Weights are per TIER, not per item: when a second color is added to a tier, split these
    -- weights between the colors rather than giving each color the full weight, or the tier's
    -- overall spawn rate climbs with every color added.
    addItem("PawnShopGuns",  "Base.CompoundBowRed", 2)
    addItem("GunStoreCases", "Base.CompoundBowRed", 2)

    addItem("PawnShopGuns",  "Base.CompoundBowHeavyRed", 1)
    addItem("GunStoreCases", "Base.CompoundBowHeavyRed", 1)

    -- Arrows -- the carbon hunting arrow is loot-only. Carved arrows are craft-only
    -- (Carving 1) and deliberately spawn nowhere.
    addItem("PawnShopGuns",     "Base.CarbonHuntingArrow", 3)
    addItem("GunStoreMagsAmmo", "Base.CarbonHuntingArrow", 3)
    addItem("GunStoreCases",    "Base.CarbonHuntingArrow", 2)

    -- Quivers — the Hunting Quiver is loot-only; the Makeshift Quiver is craftable but also
    -- turns up occasionally.
    addItem("PawnShopGuns",  "Base.HuntingQuiver",   2)
    addItem("GunStoreCases", "Base.HuntingQuiver",   2)
    addItem("PawnShopGuns",  "Base.MakeshiftQuiver", 2)
end

Events.OnInitWorld.Add(injectLoot)
