-- Pure data and pure functions for the Archery Handbook panel. No engine objects live here, so
-- the file runs under bare luajit and every tier band is testable offline by
-- tools/handbook-tier-test.lua.

require "RadArcheryRegistry"

RadArchery.HandbookKeyBindingValue = "Open Archery Handbook"
RadArchery.HandbookKeySectionValue = "[RadArchery]"

-- Six words reused by EVERY tiered stat, holding the translation surface at six however many.

-- A word describes the stat's own QUANTITY, never "good" -- more strain also reads High.
RadArchery.HandbookTierWords = { "Low", "Moderate", "High", "VeryHigh", "Yes", "No" }

-- Bigger value wins a later (descending-min) band. Same idiom as RadArchery.quiverProp.
function RadArchery.tierByMin(value, bands)
    if type(value) ~= "number" then return nil end
    for _, band in ipairs(bands) do
        if value >= band.min then return band.label end
    end
    return nil
end

-- Smaller wins an earlier (ascending-max) band -- for stats where SMALLER is the better outcome.
function RadArchery.tierByMax(value, bands)
    if type(value) ~= "number" then return nil end
    for _, band in ipairs(bands) do
        if value <= band.max then return band.label end
    end
    return bands[#bands] and bands[#bands].label or nil
end

-- BOW TIER BANDS: HAND-SET constants against the 2026-09-23 roster (bow-damage-model.md).

-- Headroom is left above the current maximum on purpose.

-- Never derive one from RadArchery.Bows at runtime: a new top bow would silently demote the rest.

-- Average of the bow's raw MinDamage/MaxDamage, read off the SCRIPT item, never an instance.
RadArchery.HandbookBowDamageTiers = {
    { min = 1.10, label = "VeryHigh" },
    { min = 0.80, label = "High" },
    { min = 0.55, label = "Moderate" },
    { min = 0.00, label = "Low" },
}

-- RadArchery.BowArcheryScaling[bow].hitChance, the base value at Archery 0.
RadArchery.HandbookBowHitChanceTiers = {
    { min = 62, label = "VeryHigh" },
    { min = 57, label = "High" },
    { min = 54, label = "Moderate" },
    { min = 0,  label = "Low" },
}

-- RadArchery.BowArcheryScaling[bow].crit.
RadArchery.HandbookBowCritTiers = {
    { min = 16, label = "VeryHigh" },
    { min = 12, label = "High" },
    { min = 8,  label = "Moderate" },
    { min = 0,  label = "Low" },
}

-- RadArchery.BowArcheryScaling[bow].maxRange, in tiles.
RadArchery.HandbookBowRangeTiers = {
    { min = 26, label = "VeryHigh" },
    { min = 20, label = "High" },
    { min = 16, label = "Moderate" },
    { min = 0,  label = "Low" },
}

-- ConditionMax, read off the script item.
RadArchery.HandbookBowConditionTiers = {
    { min = 9, label = "VeryHigh" },
    { min = 7, label = "High" },
    { min = 5, label = "Moderate" },
    { min = 0, label = "Low" },
}

-- RadArchery.BowStrain[bow] -- the DRAW coefficient, which never has a let-off (muscle-strain.md).

-- Horn and the light Compound share a band ON PURPOSE; the let-off flag separates them, not this.
RadArchery.HandbookBowStrainTiers = {
    { min = 1.60, label = "VeryHigh" },
    { min = 1.45, label = "High" },
    { min = 1.25, label = "Moderate" },
    { min = 0.00, label = "Low" },
}

-- RadArchery.BowNockMs[bow] in ms -- SMALLER is FASTER, hence tierByMax and a "speed" framing.
RadArchery.HandbookBowNockSpeedTiers = {
    { max = 1400,      label = "VeryHigh" },
    { max = 1450,      label = "High" },
    { max = 1520,      label = "Moderate" },
    { max = math.huge, label = "Low" },
}

-- ARROW TIER BANDS, against RadArchery.BowArrows' own multipliers.

RadArchery.HandbookArrowDamageTiers = {
    { min = 2.00, label = "VeryHigh" },
    { min = 1.50, label = "High" },
    { min = 0.80, label = "Moderate" },
    { min = 0.00, label = "Low" },
}

RadArchery.HandbookArrowCritTiers = {
    { min = 2.50, label = "VeryHigh" },
    { min = 2.30, label = "High" },
    { min = 2.10, label = "Moderate" },
    { min = 0.00, label = "Low" },
}

RadArchery.HandbookArrowRangeTiers = {
    { min = 1.05, label = "VeryHigh" },
    { min = 0.90, label = "High" },
    { min = 0.60, label = "Moderate" },
    { min = 0.00, label = "Low" },
}

-- Fed by getRecoverChance(entry), the LIVE sandbox-aware percent, never the registry default.
RadArchery.HandbookArrowRecoverTiers = {
    { min = 85, label = "VeryHigh" },
    { min = 65, label = "High" },
    { min = 45, label = "Moderate" },
    { min = 0,  label = "Low" },
}

RadArchery.HandbookArrowHitBonusTiers = {
    { min = 5, label = "VeryHigh" },
    { min = 4, label = "High" },
    { min = 1, label = "Moderate" },
    { min = 0, label = "Low" },
}

-- ROSTER HOLE: the next five kinds are enumerated NOWHERE else in Lua, which cannot glob scripts.

-- ADD A ROW BELOW for any new arrowhead, shaft, pack, book or magazine (mod-inventory.md).

-- arrowKey indexes RadArchery.BowArrows for the arrow this head hafts into (arrow-crafting.md).
RadArchery.HandbookArrowheads = {
    { item = "Base.RadStoneArrowhead", arrowKey = "stoneTipped",
      gateText = "Flint Knapping 1" },
    { item = "Base.RadBoneArrowhead", arrowKey = "boneTipped",
      gateText = "Carving 1" },
    { item = "Base.RadMetalArrowhead", arrowKey = "metalTipped",
      gateText = "No gate (scrap metal or an empty can), or Metal Welding 1 (sheet metal)" },
    { item = "Base.RadBodkinArrowhead", arrowKey = "bodkin",
      gateText = "Blacksmithing 2, at a forge" },
    { item = "Base.RadBroadheadArrowhead", arrowKey = "broadhead",
      gateText = "Blacksmithing 3, at a forge" },
    { item = "Base.RadBulletPointArrowhead", arrowKey = "bulletPointCarbon",
      gateText = "Not craftable -- loot only, from a sealed case" },
    { item = "Base.RadBroadheadCarbonArrowhead", arrowKey = "broadheadCarbon",
      gateText = "Not craftable -- loot only, from a sealed case" },
}

RadArchery.HandbookShafts = {
    { item = "Base.RadArrowShaft",
      note = "A plain wooden shaft. Needs fletching before any head can be attached." },
    { item = "Base.RadFletchedArrowShaft",
      note = "A plain shaft with feathers or vanes attached. Every craftable arrowhead "
          .. "recipe takes one of these." },
    { item = "Base.RadCarbonArrowShaft",
      note = "Loot only, and arrives already fletched. Found sealed inside a Carbon Arrow "
          .. "Shaft Pack." },
}

RadArchery.HandbookPacks = {
    { item = "Base.RadPinpointCarbonArrowPack", note = "A sealed pack of loose Carbon Hunting Arrows." },
    { item = "Base.RadPinpointCarbonArrowCrate",
      note = "A larger sealed crate of Carbon Hunting Arrows." },
    { item = "Base.RadCarbonArrowShaftPack",
      note = "12 Carbon Arrow Shafts, pre-fletched." },
    { item = "Base.RadBulletPointArrowheadPack5",
      note = "5 manufactured Bodkin (MFD) heads." },
    { item = "Base.RadBulletPointArrowheadPack10",
      note = "10 manufactured Bodkin (MFD) heads." },
    { item = "Base.RadBroadheadCarbonArrowheadPack5",
      note = "5 manufactured Broadhead (MFD) heads." },
    { item = "Base.RadBroadheadCarbonArrowheadPack10",
      note = "10 manufactured Broadhead (MFD) heads." },
}

-- Slingshot packaging; listed and opened on the Slingshot page, not the arrow Packs list.
RadArchery.HandbookSlingshotPacks = {
    { item = "Base.RadMarblePouch", note = "20 marbles in a drawstring pouch." },
    { item = "Base.RadShotgunPrimerPack", note = "20 shotgun primers in a paper pack." },
    { item = "Base.RadBallBearingPack", note = "20 steel ball bearings in a paper pack." },
}

-- TEN books, not five: RadBookArchery1-5 AND RadBookFletching1-5 both ship.

-- Fletching needs no custom-perk join, which is why skill-books.md covers only the Archery half.
RadArchery.HandbookBooks = {
    { item = "Base.RadBookArchery1",   skill = "Archery",   trains = 1 },
    { item = "Base.RadBookArchery2",   skill = "Archery",   trains = 3 },
    { item = "Base.RadBookArchery3",   skill = "Archery",   trains = 5 },
    { item = "Base.RadBookArchery4",   skill = "Archery",   trains = 7 },
    { item = "Base.RadBookArchery5",   skill = "Archery",   trains = 9 },
    { item = "Base.RadBookFletching1", skill = "Fletching", trains = 1 },
    { item = "Base.RadBookFletching2", skill = "Fletching", trains = 3 },
    { item = "Base.RadBookFletching3", skill = "Fletching", trains = 5 },
    { item = "Base.RadBookFletching4", skill = "Fletching", trains = 7 },
    { item = "Base.RadBookFletching5", skill = "Fletching", trains = 9 },
}

RadArchery.HandbookMagazines = {
    { item = "Base.RadMagazineBowyerNockFletch",
      note = "Teaches a Fast twin of every Fletching-chain recipe." },
    { item = "Base.RadMagazineBowyerSkipShaft",
      note = "Teaches four Shortcut recipes: wood plus fletching material plus binder straight "
          .. "to a Fletched Arrow Shaft." },
    { item = "Base.RadMagazineBowyerSpecialArrows",
      note = "Teaches the Firecracker Arrow recipe, and the special arrows that follow." },
    { item = "Base.RadMagazineUnidentifiedFlyingBolts",
      note = "Read once: cocking the crossbow takes much less time. Not a recipe magazine." },
}

-- Which page a right-clicked item opens, or nil -- this SCOPES the context option to our items.

-- Match by membership in OUR tables, never by a guessed pattern on the id string (item-tags.md).
function RadArchery.handbookPageForItem(fullType)
    if type(fullType) ~= "string" then return nil end

    local bareType = fullType:match("^Base%.(.+)$")
    if bareType and RadArchery.Bows[bareType] then return "bows" end
    if RadArchery.ArrowByItemKey[fullType] then return "arrows" end
    if bareType and RadArchery.Crossbows[bareType] then return "crossbow" end
    if RadArchery.BoltByItemKey[fullType] then return "crossbow" end
    if bareType and RadArchery.Slingshots[bareType] then return "slingshot" end
    if RadArchery.MarbleByItemKey[fullType] then return "slingshot" end
    for _, row in ipairs(RadArchery.HandbookSlingshotPacks) do
        if row.item == fullType then return "slingshot" end
    end
    if bareType and RadArchery.Quivers[bareType] then return "quiver" end

    for _, row in ipairs(RadArchery.HandbookArrowheads) do
        if row.item == fullType then return "arrowheadsShafts" end
    end
    for _, row in ipairs(RadArchery.HandbookShafts) do
        if row.item == fullType then return "arrowheadsShafts" end
    end
    for _, row in ipairs(RadArchery.HandbookPacks) do
        if row.item == fullType then return "arrowheadsShafts" end
    end
    for _, row in ipairs(RadArchery.HandbookBooks) do
        if row.item == fullType then return "skillBooksMagazines" end
    end
    for _, row in ipairs(RadArchery.HandbookMagazines) do
        if row.item == fullType then return "skillBooksMagazines" end
    end

    return nil
end
