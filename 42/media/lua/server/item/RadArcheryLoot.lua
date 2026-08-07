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
    --
    -- COLOR VARIANTS ARE SPLIT ACROSS LISTS, NOT DUPLICATED INTO BOTH.
    -- A loot weight cannot be fractional and cannot be less than 1: ItemPickerJava.java:437
    -- reads weightChance with rawgetInt (so 0.29 truncates to 0) and :764 clamps anything
    -- <= 0 back up to 1. So "split the tier's weight between its colors" is unimplementable
    -- past one color -- every color costs a whole weight point. The only lever left is WHICH
    -- list a color appears in, so each color is in exactly one of the two lists:
    --
    --     PawnShopGuns  -> Red, Green, Tan, Black     (4 colors)
    --     GunStoreCases -> Blue, White, Yellow        (3 colors)
    --
    -- Adding a color to BOTH lists doubles that color's spawn rate against every other color
    -- and inflates the tier -- don't. Put a new color in one list and keep the split even.
    --
    -- Normal stays weight 2 and heavy weight 1, preserving the 2:1 tier ratio that makes the
    -- heavy bow the rarer find. Per-list totals: PawnShopGuns 8 normal + 4 heavy,
    -- GunStoreCases 6 normal + 3 heavy.
    addItem("PawnShopGuns",  "Base.CompoundBowRed",    2)
    addItem("PawnShopGuns",  "Base.CompoundBowGreen",  2)
    addItem("PawnShopGuns",  "Base.CompoundBowTan",    2)
    addItem("PawnShopGuns",  "Base.CompoundBowBlack",  2)
    addItem("GunStoreCases", "Base.CompoundBowBlue",   2)
    addItem("GunStoreCases", "Base.CompoundBowWhite",  2)
    addItem("GunStoreCases", "Base.CompoundBowYellow", 2)

    addItem("PawnShopGuns",  "Base.CompoundBowHeavyRed",    1)
    addItem("PawnShopGuns",  "Base.CompoundBowHeavyGreen",  1)
    addItem("PawnShopGuns",  "Base.CompoundBowHeavyTan",    1)
    addItem("PawnShopGuns",  "Base.CompoundBowHeavyBlack",  1)
    addItem("GunStoreCases", "Base.CompoundBowHeavyBlue",   1)
    addItem("GunStoreCases", "Base.CompoundBowHeavyWhite",  1)
    addItem("GunStoreCases", "Base.CompoundBowHeavyYellow", 1)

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
