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
    -- Crossbow — a civilian/survivalist stealth arm, NOT military (no ArmyStorageGuns).
    addItem("PawnShopGuns",    "Base.Crossbow", 3)
    addItem("GunStoreCases",   "Base.Crossbow", 2)

    -- Crossbow bolts — weighted higher than the crossbow (players want a supply).
    addItem("PawnShopGuns",    "Base.CrossbowBolt", 5)
    addItem("GunStoreMagsAmmo","Base.CrossbowBolt", 5)
    addItem("GunStoreCases",   "Base.CrossbowBolt", 4)

    -- Bows — civilian/survivalist arms. Compound bows are rarer than the Makeshift Bow.
    addItem("PawnShopGuns",    "Base.MakeshiftBow",   3)
    addItem("GunStoreCases",   "Base.MakeshiftBow",   2)

    addItem("PawnShopGuns",    "Base.DiamondEdge320", 2)
    addItem("GunStoreCases",   "Base.DiamondEdge320", 2)

    addItem("PawnShopGuns",    "Base.HoytCarbonRX7",  1)
    addItem("GunStoreCases",   "Base.HoytCarbonRX7",  1)

    -- Arrows — weighted higher than the bows. Wooden arrows are also craftable; carbon
    -- hunting arrows are loot-only and slightly rarer.
    addItem("PawnShopGuns",     "Base.WoodenArrow",        4)
    addItem("GunStoreMagsAmmo", "Base.WoodenArrow",        4)
    addItem("GunStoreCases",    "Base.WoodenArrow",        3)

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
