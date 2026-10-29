-- The Archery Handbook's six "what exists" pages. Every number on them is generated at
-- page-build time from the registry or the SCRIPT item, never hand-typed, so a rebalance can
-- never leave a stat here stale. Systems pages live in RadArcheryHandbookPagesSystems.lua.

require "RadArcheryHandbookPagesSystems"
require "RadArcheryHandbookPanel"

local function tierText(word)
    return getText("IGUI_RadArcheryHandbook_Tier_" .. word)
end

local function fieldText(fieldKey)
    return getText("IGUI_RadArcheryHandbook_Field_" .. fieldKey)
end

-- A nil tier degrades to the raw number rather than asking getText for a "_Tier_nil" key.
local function statLine(fieldKey, tierWord, rawText)
    if tierWord == nil then
        return fieldText(fieldKey) .. " (" .. rawText .. ")"
    end
    return fieldText(fieldKey) .. " " .. tierText(tierWord) .. " (" .. rawText .. ")"
end

-- NEVER build a name from the id: asset stems and display names both diverge from it on purpose.
local function displayName(itemKey)
    local script = getScriptManager():getItem(itemKey)
    return script and script:getDisplayName() or itemKey
end

-- Banner art sits in its own folder so 12 files do not bury the 108 item icons.
local function banner(name)
    return "media/textures/Handbook/Handbook_" .. name .. ".png"
end

-- The SCRIPT's own Icon, passed as a BARE name -- both rules and why: models-and-icons.md.
local function iconTag(itemKey)
    local script = getScriptManager():getItem(itemKey)
    local icon = script and script:getIcon()
    if icon == nil or icon == "" then return "" end

    local name = "Item_" .. icon
    if getTexture(name) == nil then return "" end
    return "<IMAGE:" .. name .. ",32,32> "
end

-- A missing item is MARKED, never an error: the panel must survive a stale enumeration.
local function notInstalled(itemKey)
    return displayName(itemKey) .. " " .. getText("IGUI_RadArcheryHandbook_NotInstalled") .. "\n"
end

-- The bow roster in a FIXED order: carved line, the two craftable bows, then the loot bows.

-- Never sort by a computed score -- broadhead/hunting and Horn/light-Compound are DELIBERATE ties.
local BOW_ORDER = {
    "RadCrudeCarvedBow", "RadCarvedBow", "RadFineCarvedBow", "RadRecurveBow", "RadHornBow",
    "RadManufacturedRecurveBow", "RadCompoundBow", "RadHeavyCompoundBow",
}

-- Craft gates read off RadArcheryBowRecipes.txt; ANY bow absent from this table is loot only.
local BOW_SOURCE = {
    RadCrudeCarvedBow = "Crafted: Carving, no skill gate",
    RadCarvedBow      = "Crafted: Carving 3",
    RadFineCarvedBow  = "Crafted: Carving 5",
    RadRecurveBow  = "Crafted: Fletching 4",
    RadHornBow     = "Crafted: Fletching 7",
}

-- RadArchery.BowArrows is a hash, so the reading order is pinned here (bow-damage-model.md).
local ARROW_ORDER = {
    "carved", "fletched", "firecracker", "stoneTipped", "boneTipped", "metalTipped",
    "pinpointCarbon", "bodkin", "broadhead", "bulletPointCarbon", "broadheadCarbon",
}

-- ONE definition, shared by the Bows page and the Muscle strain page, so they cannot disagree.
local function strainRows(bowType)
    local strainBase = RadArchery.BowStrain[bowType]
    local family = RadArchery.strainBowFamily(bowType)
    local hasLetOff = family ~= nil and RadArchery.StrainLetOffFamilies[family] == true

    local rows = statLine("MuscleStrain",
        RadArchery.tierByMin(strainBase, RadArchery.HandbookBowStrainTiers),
        string.format("%.2f", strainBase or 0)) .. "\n"
    return rows .. fieldText("LetOff") .. " " .. tierText(hasLetOff and "Yes" or "No") .. "\n"
end

-- Called by the muscleStrain page in RadArcheryHandbookPagesSystems.lua.
function RadArchery.HandbookRosterBowStrainTable()
    local out = ""
    for _, bowType in ipairs(BOW_ORDER) do
        local itemKey = "Base." .. bowType
        if getScriptManager():getItem(itemKey) == nil then
            out = out .. notInstalled(itemKey)
        else
            out = out .. iconTag(itemKey) .. displayName(itemKey) .. "\n"
                .. strainRows(bowType) .. "\n"
        end
    end
    return out
end

-- Read off the SCRIPT template: RadArcheryBow/RadArcheryAiming mutate a live bow every tick.
local function bowRows(bowType)
    local itemKey = "Base." .. bowType
    local scriptItem = getScriptManager():getItem(itemKey)
    if scriptItem == nil then return notInstalled(itemKey) end

    local scaling = RadArchery.BowArcheryScaling[bowType] or {}
    local nockMs = RadArchery.BowNockMs[bowType]
    local avgDamage = (scriptItem:getMinDamage() + scriptItem:getMaxDamage()) / 2

    local out = iconTag(itemKey) .. displayName(itemKey) .. "\n"
    out = out .. fieldText("Source") .. " " .. (BOW_SOURCE[bowType] or "Loot only") .. "\n"
    out = out .. statLine("Damage",
        RadArchery.tierByMin(avgDamage, RadArchery.HandbookBowDamageTiers),
        string.format("%.2f", avgDamage)) .. "\n"
    out = out .. statLine("HitChance",
        RadArchery.tierByMin(scaling.hitChance, RadArchery.HandbookBowHitChanceTiers),
        string.format("%d%%", scaling.hitChance or 0)) .. "\n"
    out = out .. statLine("CritChance",
        RadArchery.tierByMin(scaling.crit, RadArchery.HandbookBowCritTiers),
        string.format("%d%%", scaling.crit or 0)) .. "\n"
    out = out .. statLine("Range",
        RadArchery.tierByMin(scaling.maxRange, RadArchery.HandbookBowRangeTiers),
        string.format("%.0f tiles", scaling.maxRange or 0)) .. "\n"
    out = out .. statLine("NockSpeed",
        RadArchery.tierByMax(nockMs, RadArchery.HandbookBowNockSpeedTiers),
        string.format("%.2fs", (nockMs or 0) / 1000)) .. "\n"
    out = out .. strainRows(bowType)
    out = out .. statLine("Condition",
        RadArchery.tierByMin(scriptItem:getConditionMax(), RadArchery.HandbookBowConditionTiers),
        string.format("%d", scriptItem:getConditionMax())) .. "\n"
    return out .. fieldText("Weight") .. " "
        .. string.format("%.1f", scriptItem:getActualWeight()) .. "\n"
end

local function buildBows()
    local out = getText("IGUI_RadArcheryHandbook_Body_Bows") .. " <BR> "
    for _, bowType in ipairs(BOW_ORDER) do
        out = out .. bowRows(bowType) .. "\n"
    end
    return out
end

RadArchery.HandbookPanel.registerPage("bows", "IGUI_RadArcheryHandbook_Page_Bows", buildBows,
    banner("Bows"))

-- Recovery is the LIVE sandbox-aware percent, so a server's own slider is what the player reads.
local function arrowRows(arrowKey)
    local entry = RadArchery.BowArrows[arrowKey]
    if entry == nil then return "" end
    if getScriptManager():getItem(entry.item) == nil then return notInstalled(entry.item) end

    local recover = RadArchery.getRecoverChance(entry)
    local out = iconTag(entry.item) .. displayName(entry.item) .. "\n"
    out = out .. statLine("Damage",
        RadArchery.tierByMin(entry.damageMulti, RadArchery.HandbookArrowDamageTiers),
        string.format("x%.1f", entry.damageMulti)) .. "\n"
    out = out .. statLine("CritMulti",
        RadArchery.tierByMin(entry.critMulti, RadArchery.HandbookArrowCritTiers),
        string.format("x%.1f", entry.critMulti)) .. "\n"
    out = out .. statLine("RangeMulti",
        RadArchery.tierByMin(entry.rangeMulti, RadArchery.HandbookArrowRangeTiers),
        string.format("x%.1f", entry.rangeMulti)) .. "\n"
    -- A detonating arrow never rolls, so a 0% recovery line would read as a bug.
    if RadArchery.arrowDetonates(entry) then
        out = out .. fieldText("Detonates") .. " " .. tierText("Yes") .. "\n"
        out = out .. fieldText("Ignition") .. "\n"
    else
        out = out .. statLine("Recovery",
            RadArchery.tierByMin(recover, RadArchery.HandbookArrowRecoverTiers),
            string.format("%d%%", recover)) .. "\n"
    end
    out = out .. statLine("HitBonus",
        RadArchery.tierByMin(entry.hitBonus, RadArchery.HandbookArrowHitBonusTiers),
        string.format("+%d", entry.hitBonus)) .. "\n"
    return out .. fieldText("BreaksOnLoss") .. " "
        .. tierText(entry.broken and "Yes" or "No") .. "\n"
end

local function buildArrows()
    local out = getText("IGUI_RadArcheryHandbook_Body_Arrows") .. " <BR> "
    for _, arrowKey in ipairs(ARROW_ORDER) do
        out = out .. arrowRows(arrowKey) .. "\n"
    end
    return out
end

RadArchery.HandbookPanel.registerPage("arrows", "IGUI_RadArcheryHandbook_Page_Arrows", buildArrows,
    banner("Arrows"))

-- Stats only, no tier bands: the crossbow copies a vanilla rifle and stands outside the bow ladder.
local function crossbowRows(crossbowType)
    local itemKey = "Base." .. crossbowType
    local scriptItem = getScriptManager():getItem(itemKey)
    if scriptItem == nil then return notInstalled(itemKey) end

    local out = iconTag(itemKey) .. displayName(itemKey) .. "\n"
    out = out .. fieldText("Source") .. " Loot only\n"
    out = out .. statLine("Damage", nil, string.format("%.2f-%.2f",
        scriptItem:getMinDamage(), scriptItem:getMaxDamage())) .. "\n"
    -- Registry copies: the script Item has no crit/hit getter; bow-balance-test.lua compares.
    out = out .. statLine("HitChance", nil,
        string.format("%d%%", RadArchery.CrossbowHitChance[crossbowType] or 0)) .. "\n"
    out = out .. statLine("CritChance", nil,
        string.format("%d%%", RadArchery.CrossbowCritChance[crossbowType] or 0)) .. "\n"
    out = out .. statLine("Range", nil,
        string.format("%.0f tiles", scriptItem:getMaxRange())) .. "\n"
    out = out .. statLine("MuscleStrain", nil,
        string.format("%.2f", RadArchery.CrossbowCockStrain[crossbowType] or 0)) .. "\n"
    out = out .. fieldText("CockTime") .. " " .. getText("IGUI_RadArcheryHandbook_CockTimeValue",
        string.format("%.2f", RadArchery.CrossbowCockMagTimeFactor),
        displayName(RadArchery.CrossbowCockMagItem)) .. "\n"
    out = out .. statLine("Condition", nil,
        string.format("%d", scriptItem:getConditionMax())) .. "\n"
    return out .. fieldText("Weight") .. " "
        .. string.format("%.1f", scriptItem:getActualWeight()) .. "\n"
end

-- A bolt shares its arrow's recovery slider, so getRecoverChance reads the live server value.
local function boltRows(boltKey)
    local entry = RadArchery.CrossbowBolts[boltKey]
    if entry == nil then return "" end
    if getScriptManager():getItem(entry.item) == nil then return notInstalled(entry.item) end

    local out = iconTag(entry.item) .. displayName(entry.item) .. "\n"
    out = out .. statLine("Damage", nil, string.format("x%.2f", entry.damageMulti)) .. "\n"
    if RadArchery.arrowDetonates(entry) then
        out = out .. fieldText("Detonates") .. " " .. tierText("Yes") .. "\n"
        out = out .. fieldText("IgnitionBolt") .. "\n"
    else
        out = out .. statLine("Recovery", nil,
            string.format("%d%%", RadArchery.getRecoverChance(entry))) .. "\n"
    end
    return out .. fieldText("BreaksOnLoss") .. " "
        .. tierText(entry.broken and "Yes" or "No") .. "\n"
end

local function buildCrossbow()
    local out = getText("IGUI_RadArcheryHandbook_Body_Crossbow") .. " <BR> "
    for crossbowType in pairs(RadArchery.Crossbows) do
        out = out .. crossbowRows(crossbowType) .. "\n"
    end
    for _, boltKey in ipairs(ARROW_ORDER) do
        out = out .. boltRows(boltKey) .. "\n"
    end
    return out
end

RadArchery.HandbookPanel.registerPage("crossbow", "IGUI_RadArcheryHandbook_Page_Crossbow",
    buildCrossbow, banner("Crossbow"))

-- The slingshot sits on the BOW ladder (Archery, nock, strain), so its rows use the bow bands.
local function slingshotRows(slingType)
    local itemKey = "Base." .. slingType
    local scriptItem = getScriptManager():getItem(itemKey)
    if scriptItem == nil then return notInstalled(itemKey) end

    local scaling = RadArchery.BowArcheryScaling[slingType] or {}
    local nockMs = RadArchery.BowNockMs[slingType]
    local minS, maxS = scriptItem:getMinDamage(), scriptItem:getMaxDamage()

    local out = iconTag(itemKey) .. displayName(itemKey) .. "\n"
    out = out .. fieldText("Source") .. " Loot only\n"
    out = out .. statLine("Damage", nil, string.format("%.2f-%.2f", minS, maxS)) .. "\n"
    out = out .. statLine("HitChance",
        RadArchery.tierByMin(scaling.hitChance, RadArchery.HandbookBowHitChanceTiers),
        string.format("%d%%", scaling.hitChance or 0)) .. "\n"
    out = out .. statLine("CritChance",
        RadArchery.tierByMin(scaling.crit, RadArchery.HandbookBowCritTiers),
        string.format("%d%%", scaling.crit or 0)) .. "\n"
    out = out .. statLine("Range",
        RadArchery.tierByMin(scaling.maxRange, RadArchery.HandbookBowRangeTiers),
        string.format("%.0f tiles", scaling.maxRange or 0)) .. "\n"
    out = out .. statLine("NockSpeed",
        RadArchery.tierByMax(nockMs, RadArchery.HandbookBowNockSpeedTiers),
        string.format("%.2fs", (nockMs or 0) / 1000)) .. "\n"
    out = out .. strainRows(slingType)
    out = out .. statLine("Condition",
        RadArchery.tierByMin(scriptItem:getConditionMax(), RadArchery.HandbookBowConditionTiers),
        string.format("%d", scriptItem:getConditionMax())) .. "\n"
    out = out .. fieldText("Weight") .. " "
        .. string.format("%.1f", scriptItem:getActualWeight()) .. "\n"

    -- Normal-toughness health and the marble row, grip included (bow-damage-model.md).
    local marble = RadArchery.SlingshotAmmo.marble
    local hp = RadArchery.ZombieHealthNormal.mean
    local aimingOn = RadArchery.getSlingshotUsesAiming()
    local function shots(level)
        local n = RadArchery.slingshotHeadShotsToKill(slingType, minS, maxS, level, aimingOn,
            marble.damageMulti, marble.critMulti, hp)
        return n and tostring(math.ceil(n)) or "?"
    end
    local key = aimingOn and "IGUI_RadArcheryHandbook_HeadShotsValueAiming"
        or "IGUI_RadArcheryHandbook_HeadShotsValue"
    return out .. fieldText("HeadShots") .. " " .. getText(key, shots(0), shots(10)) .. "\n"
end

-- No tier: the marble's multiplier is not on the arrow scale and would read as top tier.
local function marbleRows(ammoKey)
    local entry = RadArchery.SlingshotAmmo[ammoKey]
    if entry == nil then return "" end
    if getScriptManager():getItem(entry.item) == nil then return notInstalled(entry.item) end

    local out = iconTag(entry.item) .. displayName(entry.item) .. "\n"
    out = out .. statLine("Damage", nil, string.format("x%.2f", entry.damageMulti)) .. "\n"
    -- A bang round leaves nothing: no Recovery line, no Lands-on-the-ground line.
    if RadArchery.ammoBangs(entry) then
        out = out .. fieldText("Detonates") .. " " .. tierText("Yes") .. "\n"
        return out
    end
    out = out .. statLine("Recovery", nil,
        string.format("%d%%", RadArchery.getRecoverChance(entry))) .. "\n"
    return out .. fieldText("LandsOnGround") .. " " .. tierText("Yes") .. "\n"
end

local function buildSlingshot()
    local body = RadArchery.getSlingshotUsesAiming()
        and "IGUI_RadArcheryHandbook_Body_SlingshotAiming"
        or "IGUI_RadArcheryHandbook_Body_Slingshot"
    local out = getText(body) .. " <BR> "
    for slingType in pairs(RadArchery.Slingshots) do
        out = out .. slingshotRows(slingType) .. "\n"
    end
    for _, ammoKey in ipairs(RadArchery.SlingshotAmmoPreference) do
        out = out .. marbleRows(ammoKey) .. "\n"
    end
    out = out .. " <BR> " .. fieldText("Packs") .. "\n\n"
    for _, row in ipairs(RadArchery.HandbookSlingshotPacks) do
        if getScriptManager():getItem(row.item) == nil then
            out = out .. notInstalled(row.item) .. "\n"
        else
            out = out .. iconTag(row.item) .. displayName(row.item) .. "\n" .. row.note .. "\n\n"
        end
    end
    return out
end

RadArchery.HandbookPanel.registerPage("slingshot", "IGUI_RadArcheryHandbook_Page_Slingshot",
    buildSlingshot, banner("Bows"))

local function buildArrowheadsShafts()
    local out = fieldText("Arrowheads") .. "\n\n"
    for _, row in ipairs(RadArchery.HandbookArrowheads) do
        if getScriptManager():getItem(row.item) == nil then
            out = out .. notInstalled(row.item) .. "\n"
        else
            local arrow = RadArchery.BowArrows[row.arrowKey]
            out = out .. iconTag(row.item) .. displayName(row.item) .. "\n"
            out = out .. fieldText("Gate") .. " " .. row.gateText .. "\n"
            out = out .. fieldText("HaftsFrom") .. " "
                .. (arrow and displayName(arrow.item) or row.arrowKey) .. "\n\n"
        end
    end

    out = out .. " <BR> " .. fieldText("Shafts") .. "\n\n"
    for _, row in ipairs(RadArchery.HandbookShafts) do
        if getScriptManager():getItem(row.item) == nil then
            out = out .. notInstalled(row.item) .. "\n"
        else
            out = out .. iconTag(row.item) .. displayName(row.item) .. "\n" .. row.note .. "\n\n"
        end
    end

    out = out .. " <BR> " .. fieldText("Packs") .. "\n\n"
    for _, row in ipairs(RadArchery.HandbookPacks) do
        if getScriptManager():getItem(row.item) == nil then
            out = out .. notInstalled(row.item) .. "\n"
        else
            out = out .. iconTag(row.item) .. displayName(row.item) .. "\n" .. row.note .. "\n\n"
        end
    end
    return out
end

RadArchery.HandbookPanel.registerPage("arrowheadsShafts",
    "IGUI_RadArcheryHandbook_Page_ArrowheadsShafts", buildArrowheadsShafts, banner("Tips"))

-- The SHAPE of the chain only: exact yields stay in arrow-crafting.md, so there is one ledger.
local function buildArrowCrafting()
    return getText("IGUI_RadArcheryHandbook_Body_ArrowCrafting")
end

RadArchery.HandbookPanel.registerPage("arrowCrafting",
    "IGUI_RadArcheryHandbook_Page_ArrowCrafting", buildArrowCrafting, banner("Crafting"))

-- NumLevelsTrained is 2 on every tier, so a book covers its own rung and the one above it.
local function buildSkillBooksMagazines()
    local out = getText("IGUI_RadArcheryHandbook_Body_SkillBooksMagazines") .. " <BR> "
    for _, row in ipairs(RadArchery.HandbookBooks) do
        if getScriptManager():getItem(row.item) == nil then
            out = out .. notInstalled(row.item)
        else
            out = out .. iconTag(row.item) .. displayName(row.item) .. " -- " .. row.skill .. " "
                .. row.trains .. "-" .. (row.trains + 1) .. "\n"
        end
    end

    out = out .. " <BR> "
    for _, row in ipairs(RadArchery.HandbookMagazines) do
        if getScriptManager():getItem(row.item) == nil then
            out = out .. notInstalled(row.item) .. "\n"
        else
            out = out .. iconTag(row.item) .. displayName(row.item) .. "\n" .. row.note .. "\n\n"
        end
    end
    return out
end

RadArchery.HandbookPanel.registerPage("skillBooksMagazines",
    "IGUI_RadArcheryHandbook_Page_SkillBooksMagazines", buildSkillBooksMagazines,
    banner("Books"))
